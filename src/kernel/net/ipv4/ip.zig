const std = @import("std");
const in = @import("main.zig");
const krn = @import("../../main.zig");
const icmp = @import("icmp.zig");
const udp = @import("udp.zig");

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

    pub fn csum(self: *align(1) IpHeader) u16 {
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

    pub fn getFlags(self: *align(1) IpHeader) IPFlags {
        const frag_off = std.mem.bigToNative(u16, self.frag_off);
        return @bitCast(@as(u3, @truncate(frag_off >> 13)));
    }

    pub fn getFragOffset(self: *align(1) IpHeader) u16 {
        return (std.mem.bigToNative(u16, self.frag_off) & 0x1fff) * 8;
    }

    pub fn verifyCsum(self: *IpHeader) bool {
        return self.csum() == std.mem.bigToNative(u16, self.check);
    }

    pub inline fn version(self: *IpHeader) u4 {
        return @truncate(self.vers_ihl >> 4);
    }

    pub inline fn ihl(self: *align(1) IpHeader) u4 {
        return @truncate(self.vers_ihl & 0x0f);
    }

    pub inline fn headerLen(self: * align(1) IpHeader) usize {
        return @as(usize, self.ihl()) * 4;
    }

    pub inline fn totalLen(self: *align(1) IpHeader) usize {
        return std.mem.bigToNative(u16, self.tot_len);
    }

    pub fn makeReply(self: *IpHeader) void {
        const source = self.saddr;
        self.saddr = self.daddr;
        self.daddr = source;
        self.ttl = 64;
        self.check = std.mem.nativeToBig(u16, self.csum());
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
    var fragment_offset: u32 = 0;
    const id = nextId();
    for (0..fragment_metadata.fragment_count) |index| {
        const last_frag: bool = index == fragment_metadata.fragment_count - 1;
        const pkt_len = if (!last_frag)
            fragment_metadata.target_mtu
        else
            (l4_len % (fragment_metadata.target_mtu - krn.net.ipv4.IP_HEADER_LEN_IHL5)) + krn.net.ipv4.IP_HEADER_LEN_IHL5;
        const new_l4_len: u16 = @intCast(pkt_len - krn.net.ipv4.IP_HEADER_LEN_IHL5);

        const new_pkt = krn.net.Netbuf.new(
                pkt.dev,
                pkt_len + krn.net.ETH_HEADER_LEN
        ) orelse
            return krn.errors.PosixError.ENOMEM;
        errdefer new_pkt.release();

        new_pkt.pos = krn.net.ETH_HEADER_LEN + krn.net.ipv4.IP_HEADER_LEN_IHL5;
        try new_pkt.writeData(
            pkt.data[pkt.pos + fragment_offset..pkt.pos + fragment_offset + new_l4_len]
        );

        try new_pkt.push(krn.net.ipv4.IP_HEADER_LEN_IHL5);
        const ip_header = new_pkt.getPtr(IpHeader);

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

        const sent = krn.net.arp.output(new_pkt, @bitCast(next_hop.daddr)) catch {
            return krn.errors.PosixError.EHOSTUNREACH;
        };

        if (sent)
            new_pkt.release();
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
    const fragment_metadata = try calculateFragments(pkt);
    if (df and fragment_metadata.fragment_count > 1)
        return krn.errors.PosixError.EMSGSIZE;

    if (fragment_metadata.fragment_count == 1) {
        // Output Singled Packet
        try pkt.push(krn.net.ipv4.IP_HEADER_LEN_IHL5);
        const ipheader = pkt.getPtr(IpHeader);

        try ipheader.setIPHeader(
            ttl,
            protocol,
            saddr,
            daddr,
            .{},
            0,
            l4_len,
            nextId()
        );
        const sent = krn.net.arp.output(pkt, @bitCast(next_hop.daddr)) catch {
            return krn.errors.PosixError.EHOSTUNREACH;
        };
        if (sent)
            pkt.release();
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
        pkt.release();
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

    fn new() ?*FragmentValue {
        const value = krn.mm.kmalloc(FragmentValue) orelse
            return null;
        value.fragments = null;
        value.zero_frag = false;
        value.last_frag = false;
        value.total_len = 0;
        // TODO:
        // value.timer = krn.timer.Timer.init(fragmentTimer);
        // value.timer.setup();
        // krn.timer.addTimespec(
        //     &value.timer,
        //     .{ .tv_sec = DEFAULT_FRAG_TIMEOUT_SEC, .tv_nsec = 0 },
        // );
        return value;
    }

    pub fn release(self: *FragmentValue) void {
        self.fragments = null;
        // TODO:
        // krn.timer.del(&self.timer);
        krn.mm.kfree(self);
    }

    fn checkPacketComplete(self: *FragmentValue) bool {
        const _fragments = self.fragments orelse
            @panic("Full fragment but missing list?");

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
        if (head.lst.isEmpty())
            return head;
        const ip_h = try head.getIpHeader();
        const new_data_len = self.total_len + ip_h.headerLen();
        const full_pkt_len = new_data_len + krn.net.ETH_HEADER_LEN;
        const new_data = krn.mm.kmallocSlice(u8, full_pkt_len) orelse
            return krn.errors.PosixError.ENOMEM;
        const head_total_len = ip_h.totalLen() + krn.net.ETH_HEADER_LEN;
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
            const curr_ip_h_len = curr_ip_h.headerLen() + krn.net.ETH_HEADER_LEN;
            const curr_ip_h_totlen = curr_ip_h.totalLen() + krn.net.ETH_HEADER_LEN;
            const curr_data_len = curr_ip_h_totlen - curr_ip_h_len;
            @memcpy(
                new_data[off..off + curr_data_len],
                curr.data[curr_ip_h_len..curr_ip_h_totlen]
            );
            off += curr_data_len;
            curr.lst.del();
            curr.release();
        }
        head.pos = ip_h.headerLen() + krn.net.ETH_HEADER_LEN;
        krn.mm.kfreeSlice(head.data);
        head.data = new_data;
        const new_ip_h = try head.getIpHeader();
        new_ip_h.check = std.mem.nativeToBig(u16, new_ip_h.csum());
        return head;
    }

    // TODO: fix sorting - now broken
    fn addFragment(
        self: *FragmentValue,
        pkt: *krn.net.Netbuf,
    ) !void {
        const new_ip_hdr = try pkt.getIpHeader();
        const new_frag_offset = new_ip_hdr.getFragOffset();
        const new_flags = new_ip_hdr.getFlags();

        if (!new_flags.MF) {
            self.last_frag = true;
        }
        if (new_frag_offset == 0) {
            self.zero_frag = true;
        }

        if (self.fragments) |head| {
            var cur_ip_hdr = try head.getIpHeader();
            var cur_frag_offset = cur_ip_hdr.getFragOffset();
            if (new_frag_offset < cur_frag_offset) {
                head.lst.addTail(&pkt.lst);
                self.fragments = pkt;
            } else {
                var it = head.lst.iterator();
                while (it.next()) |node| {
                    const cur_pkt = node.curr.entry(krn.net.Netbuf, "lst");
                    cur_ip_hdr = try cur_pkt.getIpHeader();
                    cur_frag_offset = cur_ip_hdr.getFragOffset();
                    if (new_frag_offset < cur_frag_offset) {
                        cur_pkt.lst.addTail(&pkt.lst);
                        return;
                    }
                }
                head.lst.addTail(&pkt.lst);
            }
        } else {
            self.fragments = pkt;
            return;
        }
    }
};

fn fragmentTimer(timer: *krn.timer.Timer) void {
    _ = timer;
}

// packet comes (fragmented)
// insert to list sorted way based on offset
// iterate through fragments and check if packet complete
// if completet remove from cache and enqueue to socket
// if not complete rearm timer
// if timer fires, drop the whole chain.
pub var fragment_lock = krn.Mutex.init();
pub var fragments: std.AutoHashMap(FragmentKey, *FragmentValue) = undefined;

pub fn insertFragment(pkt: *krn.net.Netbuf) !?*krn.net.Netbuf {
    const ip_header = try pkt.getIpHeader();
    const proto: u8 = std.mem.bigToNative(u8, ip_header.protocol);
    const saddr: u32 = ip_header.saddr;
    const daddr: u32 = ip_header.daddr;
    const id: u16 = std.mem.bigToNative(u16, ip_header.id);
    const key = FragmentKey.init(saddr, daddr, proto, id);

    fragment_lock.lock();
    defer fragment_lock.unlock();

    const value = if (fragments.get(key)) |value|
        value
    else FragmentValue.new() orelse
        return krn.errors.PosixError.ENOMEM;

    try value.addFragment(pkt);
    if (value.last_frag and value.zero_frag and value.checkPacketComplete()) {
        const full_pkt = try value.assembleFragments();
        _ = fragments.remove(key);
        value.release();
        return full_pkt;
    }
    const res = fragments.getOrPut(key) catch
        return krn.errors.PosixError.ENOMEM;
    if (!res.found_existing)
        res.value_ptr.* = value;
    return null;
}

pub fn receive(pkt: *krn.net.Netbuf) !bool {
    if (pkt.pos > pkt.data.len or pkt.data.len - pkt.pos < @sizeOf(IpHeader))
        return krn.errors.PosixError.E2BIG;
    const ip_h: *IpHeader = @ptrCast(@alignCast(&pkt.data[pkt.pos]));
    const ihl: u4 = ip_h.ihl();

    if (ihl < 5 or ip_h.version() != 4) {
        krn.logger.INFO("ip.receive(): header is not valid!", .{});
        return false;
    }

    const header_len = ip_h.headerLen();
    const total_len = std.mem.bigToNative(u16, ip_h.tot_len);
    if (total_len < header_len)
        return false;
    try pkt.pull(header_len);

    if (!ip_h.verifyCsum()) {
        krn.logger.INFO("ip.receive(): CSUM is not valid!", .{});
        return false;
    }
    if (ip_h.ttl == 0)
        return false;

    const rt = krn.net.ipv4.route.lookup(ip_h.daddr) orelse
        return false;
    if (!rt.local)
        return false;
    const source: [4]u8 = @bitCast(ip_h.saddr);

    const from_lo: bool = pkt.dev.flags & krn.net.intf.IFF_LOOPBACK != 0;
    if (
        source[0] == 0
        or (source[0] == 127 and !from_lo)
        or source[0] >= 224
        // TODO: check for martians from broadcast addresses
        // or std.mem.eql(u8, &source, &our_ip.broadcast)
    ) {
        krn.logger.INFO(
            "ip.receive(): not correct or local ip: {any}",
            .{source}
        );
        return false;
    }

    const cloned_pkt = pkt.clone() orelse
        return false;
    const full_pkt = try insertFragment(cloned_pkt) orelse
        return false;
    const full_ip_h: *IpHeader = @ptrCast(@alignCast(
        &full_pkt.data[krn.net.ETH_HEADER_LEN]
    ));

    if (switch (full_ip_h.protocol) {
        in.IPPROTO_ICMP    => try icmp.receive(full_pkt, full_ip_h),
        in.IPPROTO_UDP     => try udp.receive(full_pkt, full_ip_h),
        else               => blk: {
            krn.logger.INFO(
                "ip.receive(): TODO: implement ip protocol {d}",
                .{ip_h.protocol}
            );
            break :blk false;
        }
    }) {
        full_ip_h.makeReply();
        const eth_header = try full_pkt.getEthernetHeader();
        eth_header.makeReply(full_pkt.dev);
        full_pkt.dev.ops.xmit(full_pkt) catch |err| {
            krn.logger.WARN(
                "Failed to xmit on {s}: {t}",
                .{
                    std.mem.sliceTo(&full_pkt.dev.name, 0),
                    err
                }
            );
        };
        return false;
    }
    return false;
}

pub fn init() void {
    fragments = std.AutoHashMap(FragmentKey, *FragmentValue).init(krn.mm.kernel_allocator.allocator());
}
