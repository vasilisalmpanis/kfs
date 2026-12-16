const std = @import("std");
const in = @import("main.zig");
const krn = @import("../../main.zig");
const icmp = @import("icmp.zig");
const udp = @import("udp.zig");
const tcp = @import("tcp.zig");

pub const IP_DF: u16 = 0x4000; // Don't fragment
                               //
const DEFAULT_FRAG_TIMEOUT_SEC: i32 = 30;

pub const IPFlags = packed struct(u3) {
    MF: bool = false,
    DF: bool = false,
    reserved: bool = false,
};

pub const IpHeader = extern struct {
    vers_ihl:   u8 = 0,
    tos:        u8 = 0,
    tot_len:    u16 = 0,
    id:         u16 = 0,
    frag_off:   u16 = 0,
    ttl:        u8 = 0,
    protocol:   u8 = 0,
    check:      u16 = 0,
    saddr:      u32 = 0,
    daddr:      u32 = 0,

    pub fn csum(self: *IpHeader) u16 {
        var sum: u32 = 0;
        const header_len = self.headerLen();
        const data: [*]const u8 = @ptrCast(self);

        var i: usize = 0;
        while (i < header_len) {
            defer i += 2;
            if (i == @offsetOf(IpHeader, "check"))
                continue;
            sum += (@as(u32, data[i]) << 8) | @as(u32, data[i + 1]);
        }

        while ((sum >> 16) != 0) {
            sum = (sum & 0xFFFF) + (sum >> 16);
        }
        return @truncate(~sum);
    }

    pub fn getFlags(self: *IpHeader) IPFlags {
        const frag_off = std.mem.bigToNative(u16, self.frag_off);
        return @bitCast(@as(u3, @truncate(frag_off >> 13)));
    }

    pub fn getFragOffset(self: *IpHeader) u16 {
        return (std.mem.bigToNative(u16, self.frag_off) & 0x1fff) * 8;
    }

    pub fn verifyCsum(self: *IpHeader) bool {
        return self.csum() == std.mem.bigToNative(u16, self.check);
    }

    pub inline fn version(self: *IpHeader) u4 {
        return @truncate(self.vers_ihl >> 4);
    }

    pub inline fn ihl(self: *IpHeader) u4 {
        return @truncate(self.vers_ihl & 0x0f);
    }

    pub inline fn headerLen(self: *IpHeader) usize {
        return @as(usize, self.ihl()) * 4;
    }

    pub inline fn totalLen(self: *IpHeader) usize {
        return std.mem.bigToNative(u16, self.tot_len);
    }

    fn setIPHeader(
        self: *IpHeader,
        ttl: u8,
        protocol: u8,
        saddr: u32,
        daddr: u32,
        flags: IPFlags,
        fragment_offset: u16,
        payload_len: u16,
        id: u16,
    ) !void {
        const flags_promoted: u16 = @intCast(@as(u3, @bitCast(flags)));
        const frag_offset: u16 = flags_promoted << 13 | fragment_offset;
        self.vers_ihl = 0x45;
        self.ttl = ttl;
        self.protocol = protocol;
        self.frag_off = std.mem.nativeToBig(u16, frag_offset);
        self.tos = 0;
        self.tot_len = std.mem.nativeToBig(
            u16,
            @intCast(krn.net.ipv4.IP_HEADER_LEN_IHL5 + payload_len)
        );
        self.id = std.mem.nativeToBig(u16, id);
        self.saddr = saddr;
        self.daddr = daddr;
        self.check = std.mem.nativeToBig(u16, self.csum());
    }
};

// Plumbing for IP id field
var ip_id = std.atomic.Value(u16).init(0);

fn nextId() u16 {
    return ip_id.fetchAdd(1, .monotonic);
}

const FragmentMetadata = struct {
    target_mtu: u32 = 0,
    fragment_count: u32 = 0,
};

// Aligns the devices MTU down to a number divisible by
// 8 which also fits more than the IP header length and
// calculates the number of fragments needed.
fn calculateFragments(pkt: *krn.net.Netbuf) !FragmentMetadata {
    var m = FragmentMetadata{};

    if (pkt.dev.mtu >= pkt.IpTotalLen()) {
        m.fragment_count = 1;
        return m;
    }

    m.target_mtu = pkt.dev.mtu - krn.net.ipv4.IP_HEADER_LEN_IHL5;

    if (m.target_mtu % 8 != 0)
        m.target_mtu = m.target_mtu & 0xFFFFFF8;

    m.target_mtu += krn.net.ipv4.IP_HEADER_LEN_IHL5;

    if (m.target_mtu <= krn.net.ipv4.IP_HEADER_LEN_IHL5)
        return krn.errors.PosixError.EINVAL; // Maybe change

    m.fragment_count = std.math.divCeil(
        u32,
        pkt.IpTotalLen() - krn.net.ipv4.IP_HEADER_LEN_IHL5,
        m.target_mtu - krn.net.ipv4.IP_HEADER_LEN_IHL5
    ) catch
        return krn.errors.PosixError.EOVERFLOW;

    return m;
}

fn loopBroadcast(pkt: *krn.net.Netbuf) void {
    const copy = pkt.clone() orelse
        return;
    krn.net.ethernet.loopback(copy, krn.net.ethernet.ETH_P_IP);
}

fn outputFragmented(
    fragment_metadata: FragmentMetadata,
    l4_len: u16,
    pkt: *krn.net.Netbuf,
    next_hop: *const krn.net.ipv4.route.Hop,
    saddr: u32,
    daddr: u32,
    protocol: u8,
    ttl: u8,
) !void {
    defer pkt.release();
    var fragment_offset: u32 = 0;
    const id = nextId();
    for (0..fragment_metadata.fragment_count) |index| {
        const last_frag: bool = index == fragment_metadata.fragment_count - 1;
        const new_l4_len: u16 = @intCast(if (!last_frag)
            fragment_metadata.target_mtu - krn.net.ipv4.IP_HEADER_LEN_IHL5
            else
            l4_len - fragment_offset);
        const pkt_len = new_l4_len + krn.net.ipv4.IP_HEADER_LEN_IHL5;

        var dispatched = false;
        const new_pkt = krn.net.Netbuf.new(
            pkt.dev,
            pkt_len + krn.net.ethernet.ETH_HEADER_LEN
        ) orelse
            return krn.errors.PosixError.ENOMEM;
        errdefer if (!dispatched) new_pkt.release();

        new_pkt.pos = krn.net.ethernet.ETH_HEADER_LEN + krn.net.ipv4.IP_HEADER_LEN_IHL5;
        try new_pkt.writeData(
            pkt.data[pkt.pos + fragment_offset..pkt.pos + fragment_offset + new_l4_len]
        );

        try new_pkt.push(krn.net.ipv4.IP_HEADER_LEN_IHL5);
        const ip_header = try new_pkt.getPtr(IpHeader);

        const ip_flags = IPFlags{
            .MF = !last_frag,
        };
        try ip_header.setIPHeader(
            ttl,
            protocol,
            saddr,
            daddr,
            ip_flags,
            @intCast(fragment_offset / 8),
            @intCast(new_l4_len),
            id
        );
        fragment_offset += new_l4_len;

        dispatched = true;
        if (next_hop.broadcast)
            loopBroadcast(new_pkt);
        krn.net.arp.output(new_pkt, next_hop) catch {
            return krn.errors.PosixError.EHOSTUNREACH;
        };
    }
}

pub fn output(
    pkt: *krn.net.Netbuf,
    next_hop: *const krn.net.ipv4.route.Hop,
    saddr: u32,
    daddr: u32,
    protocol: u8,
    ttl: u8,
    df: bool,
) !void {
    // 1. Calcalute len of payload
    const l4_len: u16 = @intCast(pkt.data.len - pkt.pos);

    // 2. Check if fragmentation is needed
    const fragment_metadata = calculateFragments(pkt) catch |err| {
        pkt.release();
        return err;
    };
    if (df and fragment_metadata.fragment_count > 1) {
        pkt.release();
        return krn.errors.PosixError.EMSGSIZE;
    }

    if (fragment_metadata.fragment_count == 1) {
        // Output Singled Packet
        pkt.push(krn.net.ipv4.IP_HEADER_LEN_IHL5) catch |err| {
            pkt.release();
            return err;
        };
        const ipheader = pkt.getPtr(IpHeader) catch |err| {
            pkt.release();
            return err;
        };

        try ipheader.setIPHeader(
            ttl,
            protocol,
            saddr,
            daddr,
            .{ .DF = df },
            0,
            l4_len,
            nextId()
        );
        if (next_hop.broadcast)
            loopBroadcast(pkt);
        krn.net.arp.output(pkt, next_hop) catch {
            return krn.errors.PosixError.EHOSTUNREACH;
        };
    } else {
        // Fragmentation
        try outputFragmented(
            fragment_metadata,
            l4_len,
            pkt,
            next_hop,
            saddr,
            daddr,
            protocol,
            ttl
        );
    }

}

// Hashmap (source address + destination address + protocol + id
const FragmentKey = struct {
    saddr: u32,
    daddr: u32,
    protocol: u8,
    id: u16,

    fn init(
        saddr: u32,
        daddr: u32,
        protocol: u8,
        id: u16,
    ) FragmentKey {
        return FragmentKey{
            .saddr = saddr,
            .daddr = daddr,
            .protocol = protocol,
            .id = id,
        };
    }
};

const FragmentValue = struct {
    fragments: ?*krn.net.Netbuf = null,
    zero_frag: bool = false,
    last_frag: bool = false,
    total_len: u32 = 0,
    timer: krn.timer.Timer = undefined,
    key: FragmentKey = undefined,

    fn new(key: FragmentKey) ?*FragmentValue {
        const value = krn.mm.kmalloc(FragmentValue) orelse
            return null;
        value.fragments = null;
        value.zero_frag = false;
        value.last_frag = false;
        value.total_len = 0;
        value.key = key;

        value.timer = krn.timer.Timer.init(fragmentTimer);
        value.timer.setup();
        var spec = krn.time.kernel_timespec{
            .tv_sec = DEFAULT_FRAG_TIMEOUT_SEC,
            .tv_nsec = 0
        };
        krn.timer.addTimespec(
            &value.timer,
            &spec,
        );
        return value;
    }

    fn destroy(self: *FragmentValue) void {
        const curr_fragments = self.fragments;
        self.fragments = null;
        if (curr_fragments) |head|
            head.freePackets();
        krn.mm.kfree(self);
    }

    pub fn release(self: *FragmentValue) void {
        _ = krn.timer.del(&self.timer);
        self.destroy();
    }

    fn checkPacketComplete(self: *FragmentValue) bool {
        const _fragments = self.fragments orelse
            @panic("Full fragment but missing list?");

        self.total_len = 0;
        var it = _fragments.lst.iterator();
        while (it.next()) |node| {
            const cur_pkt = node.curr.entry(krn.net.Netbuf, "lst");
            const cur_ip_hdr = cur_pkt.getIpHeader() catch {
                return false;
            };
            const cur_offset = cur_ip_hdr.getFragOffset();

            if (cur_offset != self.total_len) {
                self.total_len = 0;
                return false;
            }

            self.total_len += (cur_ip_hdr.totalLen() - cur_ip_hdr.headerLen());
        }
        return true;
    }

    fn assembleFragments(self: *FragmentValue) !*krn.net.Netbuf {
        const head = self.fragments orelse
            return krn.errors.PosixError.EFAULT;
        if (head.lst.isEmpty()) {
            self.fragments = null;
            return head;
        }
        const ip_h = try head.getIpHeader();
        const new_data_len = self.total_len + ip_h.headerLen();
        const full_pkt_len = new_data_len + krn.net.ethernet.ETH_HEADER_LEN;
        const new_head = krn.net.Netbuf.allocHead(full_pkt_len) orelse
            return krn.errors.PosixError.ENOMEM;
        errdefer krn.mm.kfreeSlice(new_head);
        const new_data = new_head[krn.net.Netbuf.PAD..];
        const head_total_len = ip_h.totalLen() + krn.net.ethernet.ETH_HEADER_LEN;
        ip_h.frag_off = 0;
        ip_h.tot_len = std.mem.nativeToBig(u16, @intCast(new_data_len));
        @memcpy(
            new_data[0..head_total_len],
            head.data[0..head_total_len]
        );
        var off: usize = head_total_len;
        while (!head.lst.isEmpty()) {
            const curr = head.lst.next.?.entry(krn.net.Netbuf, "lst");
            const curr_ip_h = try curr.getIpHeader();
            const curr_ip_h_len = curr_ip_h.headerLen() + krn.net.ethernet.ETH_HEADER_LEN;
            const curr_ip_h_totlen = curr_ip_h.totalLen() + krn.net.ethernet.ETH_HEADER_LEN;
            const curr_data_len = curr_ip_h_totlen - curr_ip_h_len;
            @memcpy(
                new_data[off..off + curr_data_len],
                curr.data[curr_ip_h_len..curr_ip_h_totlen]
            );
            off += curr_data_len;
            curr.lst.del();
            curr.release();
        }
        head.pos = ip_h.headerLen() + krn.net.ethernet.ETH_HEADER_LEN;
        head.setHead(new_head);
        const new_ip_h = try head.getIpHeader();
        new_ip_h.check = std.mem.nativeToBig(u16, new_ip_h.csum());
        self.fragments = null;
        return head;
    }

    fn addFragment(
        self: *FragmentValue,
        pkt: *krn.net.Netbuf,
    ) !void {
        const new_ip_hdr = try pkt.getIpHeader();
        const new_frag_offset = new_ip_hdr.getFragOffset();
        const new_flags = new_ip_hdr.getFlags();
        const new_len = new_ip_hdr.totalLen() - new_ip_hdr.headerLen();
        const new_end = new_frag_offset + new_len;

        if (new_len == 0 or new_end + new_ip_hdr.headerLen() > 0xFFFF)
            return krn.errors.PosixError.EINVAL;

        if (self.fragments) |head| {
            var next: ?*krn.net.Netbuf = null;
            var it = head.lst.iterator();
            while (it.next()) |node| {
                const cur_pkt = node.curr.entry(krn.net.Netbuf, "lst");
                const cur_ip_hdr = try cur_pkt.getIpHeader();
                const cur_offset = cur_ip_hdr.getFragOffset();
                const cur_end = cur_offset + cur_ip_hdr.totalLen() - cur_ip_hdr.headerLen();
                const is_before = new_frag_offset < cur_offset;
                if (new_frag_offset < cur_end and cur_offset < new_end)
                    return krn.errors.PosixError.EINVAL;
                const before_flags = if (is_before)
                    new_flags else cur_ip_hdr.getFlags();
                if (!(before_flags.MF))
                    return krn.errors.PosixError.EINVAL;
                if (is_before) {
                    next = cur_pkt;
                    break;
                }
            }
            (next orelse head).lst.addTail(&pkt.lst);
            if (next == head)
                self.fragments = pkt;
        } else {
            self.fragments = pkt;
        }

        if (!new_flags.MF) {
            self.last_frag = true;
        }
        if (new_frag_offset == 0) {
            self.zero_frag = true;
        }
    }
};

// The RX kthread runs always on the same CPU (tasks don't migrate)
// which means that the fragment timer also runs on the same CPU
// with the task that adds the fragment. Since insert locks with
// timers disabled the timer can't run together with insert in parallel.
// This means that here we just free the packets and the value and in
// other places under the lock we can just del() the timer and destroy
// the FragmentValue.
fn fragmentTimer(timer: *krn.timer.Timer) void {
    const value: *FragmentValue = @fieldParentPtr("timer", timer);

    fragment_lock.lock();
    const key = value.key;
    _ = fragments.remove(key);
    fragment_lock.unlock();

    value.destroy();
}

// packet comes (fragmented)
// insert to list sorted way based on offset
// iterate through fragments and check if packet complete
// if completet remove from cache and enqueue to socket
// if not complete rearm timer
// if timer fires, drop the whole chain.
pub var fragment_lock = krn.Spinlock.init();
pub var fragments: std.AutoHashMap(FragmentKey, *FragmentValue) = undefined;

pub fn insertFragment(pkt: *krn.net.Netbuf) !?*krn.net.Netbuf {
    const ip_header = try pkt.getIpHeader();
    if (ip_header.getFragOffset() == 0 and !ip_header.getFlags().MF)
        return pkt;
    const proto: u8 = std.mem.bigToNative(u8, ip_header.protocol);
    const saddr: u32 = ip_header.saddr;
    const daddr: u32 = ip_header.daddr;
    const id: u16 = std.mem.bigToNative(u16, ip_header.id);
    const key = FragmentKey.init(saddr, daddr, proto, id);

    fragment_lock.lock_timers_disable();
    defer fragment_lock.unlock_timers_enable();

    fragments.ensureUnusedCapacity(1) catch
        return krn.errors.PosixError.ENOMEM;

    const existing = fragments.get(key);
    const value = existing orelse FragmentValue.new(key) orelse
        return krn.errors.PosixError.ENOMEM;
    errdefer if (existing == null) value.release();

    try value.addFragment(pkt);
    if (value.last_frag and value.zero_frag and value.checkPacketComplete()) {
        const full_pkt = value.assembleFragments() catch {
            _ = fragments.remove(key);
            value.release();
            return null;
        };
        _ = fragments.remove(key);
        value.release();
        return full_pkt;
    }
    if (existing == null)
        fragments.putAssumeCapacityNoClobber(key, value);
    return null;
}

pub fn receive(pkt: *krn.net.Netbuf) !void {
    const ip_start = pkt.pos;
    const ip_h = pkt.getPtr(IpHeader) catch {
        pkt.release();
        return;
    };
    const ihl: u4 = ip_h.ihl();

    if (ihl != 5 or ip_h.version() != 4) {
        krn.logger.INFO("ip.receive(): header is not valid!", .{});
        pkt.release();
        return;
    }

    const header_len = ip_h.headerLen();
    const total_len = ip_h.totalLen();
    if (total_len < header_len or total_len > pkt.data.len - ip_start) {
        pkt.release();
        return;
    }

    // As we already said the NIC can possibly pad the packet
    // with whatever it wants and this will change our calculcations
    // about fragments etc. Lets set the length of the packet to be
    // sizeof(EthernetHeader) + ip_h.total_len which is the actual
    // length and forget about the possible padding.
    pkt.data.len = ip_start + total_len;
    pkt.pull(header_len) catch |err| {
        pkt.release();
        return err;
    };

    if (!ip_h.verifyCsum()) {
        krn.logger.INFO("ip.receive(): CSUM is not valid!", .{});
        pkt.release();
        return;
    }
    if (ip_h.ttl == 0) {
        pkt.release();
        return;
    }

    // https://www.rfc-editor.org/info/rfc919/#section-7
    // 255.255.255.255 means all hosts on this network compared
    // to direct broadcast like 192.168.1.255 for subnet 192.168.1.0
    // with mask 255.255.255.0
    var bcast = ip_h.daddr == 0xFFFF_FFFF;
    if (!bcast) {
        const rt = krn.net.ipv4.route.lookup(ip_h.daddr) orelse {
            pkt.release();
            return;
        };
        if (!rt.local and !(rt.broadcast and rt.dev == pkt.dev)) {
            pkt.release();
            return;
        }
        bcast = rt.broadcast;
    }

    const source: [4]u8 = @bitCast(ip_h.saddr);

    const from_lo: bool = pkt.dev.flags & krn.net.intf.IFF_LOOPBACK != 0;
    if (
        source[0] == 0
        or (source[0] == 127 and !from_lo)
        or source[0] >= 224
        or ip_h.saddr == 0xFFFF_FFFF
        or (if (krn.net.ipv4.route.lookup(ip_h.saddr)) |h| h.broadcast else false)
    ) {
        krn.logger.INFO(
            "ip.receive(): not correct or local ip: {any}",
            .{source}
        );
        pkt.release();
        return;
    }

    const _full_pkt = insertFragment(pkt) catch |err| {
        pkt.release();
        return err;
    };
    const full_pkt = _full_pkt orelse {
        return;
    };
    const full_ip_h: *IpHeader = @ptrCast(@alignCast(
        &full_pkt.data[krn.net.ethernet.ETH_HEADER_LEN]
    ));

    switch (full_ip_h.protocol) {
        in.IPPROTO_ICMP    => {
            try icmp.receive(
                full_pkt,
                full_ip_h,
                bcast
            );
        },
        in.IPPROTO_UDP     => try udp.receive(full_pkt, full_ip_h),
        in.IPPROTO_TCP     => try tcp.receive(full_pkt, full_ip_h),
        else               => {
            krn.logger.INFO(
                "ip.receive(): TODO: implement ip protocol {d}",
                .{full_ip_h.protocol}
            );
            full_pkt.release();
        }
    }
}

pub fn init() void {
    fragments = std.AutoHashMap(FragmentKey, *FragmentValue).init(krn.mm.kernel_allocator.allocator());
}
