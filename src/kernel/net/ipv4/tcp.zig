// TCP state machine
//
// switch (state):
//   SYN_SENT:
//     if !ACK:                 drop
//     if seg.ack != snd_nxt:
//       if RST:                drop
//       send RST(seq = seg.ack), -> CLOSE
//     if RST:                  -> CLOSE
//     if !SYN:                 drop
//     rcv_nxt = seg.seq + 1
//     send ACK, -> ESTABLISHED
//
//   ESTABLISHED:
//     if data:                 rcv_nxt += len, queue data, send ACK
//     TODO

const std = @import("std");
const krn = @import("../../main.zig");
const routing = @import("route.zig");
const devinet = @import("./dev.zig");
const arp = @import("../arp.zig");
const raw = @import("./raw.zig");
const IPv4Socket = @import("./af_inet.zig").IPv4Socket;

const MIN_RANDOM_PORT: u16 = 32768;
const MAX_RANDOM_PORT: u16 = 60999;

var NEXT_RANDOM_PORT: u16 = MIN_RANDOM_PORT;

pub fn assignRandomPort(sock: *IPv4Socket) !void {
    errdefer sock.local_port = 0;
    for (NEXT_RANDOM_PORT..MAX_RANDOM_PORT) |local_port| {
        sock.local_port = @intCast(local_port);
        addLocked(sock) catch |err| switch (err) {
            error.EADDRINUSE => continue,
            else => return err,
        };
        NEXT_RANDOM_PORT = @intCast(local_port + 1);
        return ;
    }
    for (MIN_RANDOM_PORT..NEXT_RANDOM_PORT) |local_port| {
        sock.local_port = @intCast(local_port);
        addLocked(sock) catch |err| switch (err) {
            error.EADDRINUSE => continue,
            else => return err,
        };
        NEXT_RANDOM_PORT = @intCast(local_port + 1);
        return ;
    }
    return krn.errors.PosixError.EADDRNOTAVAIL;
}

pub const TCPSocket = struct {
    inet:           IPv4Socket,

    con_wq:         krn.wq.WaitQueueHead = krn.wq.WaitQueueHead.init(),
    tcp_state:      TCPState = .CLOSE,
    snd_nxt:        u32 = 0,
    snd_una:        u32 = 0,
    snd_wnd:        u16 = 0,
    iss:            u32 = 0,
    mss:            u32 = 536,

    unacked_pkts:   ?*krn.net.Netbuf = null,
    timer:          krn.timer.Timer = krn.timer.Timer.init(retransmitTimer),
    // TODO: Add counter for SO_SNDBUF

    rcv_nxt:        u32 = 0,
    rcv_wnd:        u16 = 0,
    irs:            u32 = 0,

    pub fn fromBase(base: *krn.socket.Socket) *TCPSocket {
        return fromInet(@fieldParentPtr("sock", base));
    }

    pub fn fromInet(inet: *IPv4Socket) *TCPSocket {
        return @fieldParentPtr("inet", inet);
    }

    fn recvPacket(self: *TCPSocket, flags: u32) !*krn.net.Netbuf {
        const base = &self.inet.sock;
        base.lock.lock();
        while (true) {
            if (base.pkt_list) |head| {
                defer base.lock.unlock();
                if (flags & krn.socket.MSG_PEEK != 0)
                    return head.clone() orelse
                        return krn.errors.PosixError.ENOMEM;
                return base.dequeueNoLock().?;
            }
            switch (self.tcp_state) {
                .SYN_SENT, .ESTABLISHED => {},
                .CLOSE => {
                    base.lock.unlock();
                    return krn.errors.PosixError.ECONNRESET;
                },
                else => {
                    base.lock.unlock();
                    // TODO handle this
                    krn.logger.ERROR("UNHANDLED STATE IN TCP RECVFROM", .{});
                    return krn.errors.PosixError.ECONNRESET;
                },
            }
            if (
                flags & krn.socket.MSG_DONTWAIT != 0
                or base.file.flags & krn.fs.file.O_NONBLOCK != 0
            ) {
                base.lock.unlock();
                return krn.errors.PosixError.EAGAIN;
            }

            var wq_node = krn.wq.WaitQueueNode.init(krn.task.current());
            wq_node.setup();

            base.rw_queue.addToQueue(&wq_node);
            base.lock.unlock();
            base.rw_queue.waitIfInQueue(&wq_node, true, 0);

            if (krn.task.current().hasPendingSignal())
                return krn.errors.PosixError.ERESTARTSYS;
            base.lock.lock();
        }
    }

    pub fn waitConnected(self: *TCPSocket) !void {
        const base = &self.inet.sock;
        base.lock.lock();
        const init_time = krn.currentMs();
        const timeout_ms: u32 = 127_000;
        var remaining_ms: u32 = timeout_ms;
        while (self.tcp_state == .SYN_SENT) {
            var wq_node = krn.wq.WaitQueueNode.init(krn.task.current());
            wq_node.setup();
            self.con_wq.addToQueue(&wq_node);
            base.lock.unlock();
            self.con_wq.waitIfInQueue(&wq_node, true, remaining_ms);
            if (krn.task.current().hasPendingSignal())
                return krn.errors.PosixError.ERESTARTSYS;
            if (self.tcp_state == .ESTABLISHED)
                return ;
            if (self.tcp_state == .CLOSE)
                return krn.errors.PosixError.ECONNREFUSED;
            const curr_time = krn.currentMs();
            const slept_ms = curr_time - init_time;
            if (slept_ms >= timeout_ms)
                return krn.errors.PosixError.ETIMEDOUT;
            remaining_ms = timeout_ms - slept_ms;
            base.lock.lock();
        }
        const state = self.tcp_state;
        base.lock.unlock();
        if (state == .CLOSE)
            return krn.errors.PosixError.ECONNREFUSED;
    }

    fn setClosed(self: *TCPSocket) void {
        self.inet.sock.lock.lock();
        self.tcp_state = .CLOSE;
        self.con_wq.wakeUpAll();
        self.inet.sock.rw_queue.wakeUpAll();
        self.inet.sock.lock.unlock();
    }
};

pub fn create() !*krn.socket.Socket {
    const self = krn.mm.kmalloc(TCPSocket) orelse
        return krn.errors.PosixError.ENOMEM;
    self.* = TCPSocket{ .inet = undefined };
    self.inet.setup(
        krn.socket.AF_INET,
        krn.socket.SOCK_STREAM,
        krn.net.ipv4.IPPROTO_TCP
    );
    self.inet.sock.ops = &inet_tcp_ops;
    self.con_wq.setup();
    self.timer.setup();
    return &self.inet.sock;
}

pub const TCPState = enum(u16) {
    ESTABLISHED,
    SYN_SENT,
    SYN_RECV,
    FIN_WAIT1,
    FIN_WAIT2,
    TIME_WAIT,
    CLOSE,
    CLOSE_WAIT,
    LAST_ACK,
    LISTEN,
    CLOSING,        // Now a valid state
    NEW_SYN_RECV,
    BOUND_INACTIVE, // Pseudo-state for inet_diag
    MAX_STATES
};

const TCPFlags = packed struct(u8) {
    FIN: bool = false,
    SYN: bool = false,
    RST: bool = false,
    PSH: bool = false,
    ACK: bool = false,
    URG: bool = false,
    ECE: bool = false,
    CWR: bool = false,
};

const TCPHeader = extern struct {
    src_port:   u16 = 0,
    dst_port:   u16 = 0,
    seq_num:    u32 = 0,
    ack_num:    u32 = 0,
    data_off:   u8 = 0,
    flags:      u8 = 0,
    window:     u16 = 0,
    checksum:   u16 = 0,
    urg_ptr:    u16 = 0,

    pub fn getDataOffset(self: *TCPHeader) u4 {
        return @truncate(self.data_off >> 4);
    }

    pub fn setDataOffset(self: *TCPHeader, data_off: u4) void {
        const off_u8: u8 = @intCast(data_off);
        self.data_off = off_u8 << 4;
    }

    pub fn getData(self: *TCPHeader, tcp_total_len: usize) []u8 {
        const header_len = self.getHeaderLen();
        const bytes: [*]u8 = @ptrCast(self);
        return bytes[header_len..tcp_total_len];
    }

    pub fn getFlags(self: *TCPHeader) TCPFlags {
        return @bitCast(self.flags);
    }

    pub fn setFlags(self: *TCPHeader, flags: TCPFlags) void {
        self.flags = @bitCast(flags);
    }

    pub fn getSeq(self: *TCPHeader) u32 {
        return std.mem.bigToNative(u32, self.seq_num);
    }

    pub fn getWindow(self: *TCPHeader) u16 {
        return std.mem.bigToNative(u16, self.window);
    }

    pub fn setSeq(self: *TCPHeader, seq_num: u32) void {
        self.seq_num = std.mem.bigToNative(u32, seq_num);
    }

    pub fn getAck(self: *TCPHeader) u32 {
        return std.mem.bigToNative(u32, self.ack_num);
    }

    pub fn setAck(self: *TCPHeader, ack_num: u32) void {
        self.ack_num = std.mem.bigToNative(u32, ack_num);
    }

    pub fn getHeaderLen(self: *TCPHeader) usize {
        return @as(usize, self.getDataOffset()) * 4;
    }

    pub fn validateCSUM(
        self: *TCPHeader,
        saddr: u32,
        daddr: u32,
        tcp_len: u16
    ) !void{
        const old_csum = std.mem.bigToNative(u16, self.checksum);
        self.checksum = 0;
        const pkt_csum = self.csum(saddr, daddr, tcp_len);
        self.checksum = std.mem.nativeToBig(u16, old_csum);
        if (pkt_csum != old_csum)
            return krn.errors.PosixError.EINVAL;
    }

    pub fn init(src_port: u16, dst_port: u16) TCPHeader {
        return .{
            .src_port = std.mem.nativeToBig(u16, src_port),
            .dst_port = std.mem.nativeToBig(u16, dst_port),
        };
    }

    pub fn csum(
        self: *TCPHeader,
        saddr: u32,
        daddr: u32,
        tcp_len: u16,
    ) u16 {
        var sum: u32 = 0;

        const src = std.mem.bigToNative(u32, saddr);
        const dst = std.mem.bigToNative(u32, daddr);

        sum += src >> 16;
        sum += src & 0xFFFF;

        sum += dst >> 16;
        sum += dst & 0xFFFF;

        sum += krn.net.ipv4.IPPROTO_TCP;
        sum += tcp_len;

        const data: [*]const u8 = @ptrCast(self);

        var i: usize = 0;
        while (i + 1 < tcp_len) : (i += 2) {
            sum += (@as(u32, data[i]) << 8)
                | @as(u32, data[i + 1]);
        }

        if (i < tcp_len) {
            sum += @as(u32, data[i]) << 8;
        }

        while ((sum >> 16) != 0) {
            sum = (sum & 0xFFFF) + (sum >> 16);
        }
        return @truncate(~sum);
    }

    pub fn writeCsum(
        self: *TCPHeader,
        saddr: u32,
        daddr: u32,
        tcp_len: u16,
    ) void {
        self.checksum = 0;
        self.checksum = std.mem.nativeToBig(
            u16,
            self.csum(saddr, daddr, tcp_len)
        );
    }
};

pub fn retransmitTimer(timer: *krn.timer.Timer) void {
    _ = timer;
}

const TCP_HDR_LEN = @sizeOf(TCPHeader);

var sockets: std.AutoHashMap(u16, *krn.socket.Socket) = undefined;
var lock = krn.Mutex.init();

fn add(ip_sock: *IPv4Socket) !void {
    lock.lock();
    defer lock.unlock();

    try addLocked(ip_sock);
}

pub fn get(
    src_addr: u32,
    src_port: u16,
    dst_addr: u32,
    dst_port: u16,

) ?*IPv4Socket {
    lock.lock();
    defer lock.unlock();

    return getLocked(
        src_addr,
        src_port,
        dst_addr,
        dst_port
    );
}

pub fn del(ip_sock: *IPv4Socket) void {
    lock.lock();
    defer lock.unlock();

    const head = sockets.getPtr(ip_sock.local_port) orelse
        return;
    const base = &ip_sock.sock;
    if (base.list.isEmpty()) {
        _ = sockets.remove(ip_sock.local_port);
    } else if (head.* == base) {
        head.* = base.list.next.?.entry(krn.socket.Socket, "list");
    }
    base.list.del();
}

fn getLocked(
    src_addr: u32,
    src_port: u16,
    dst_addr: u32,
    dst_port: u16,
) ?*IPv4Socket {
    const head = sockets.get(dst_port) orelse
        return null;
    var it = head.list.iterator();
    while (it.next()) |node| {
        const base = node.curr.entry(krn.socket.Socket, "list");
        const sock: *IPv4Socket = @fieldParentPtr(
            "sock", base
        );
        if (sock.local_addr != 0 and sock.local_addr != dst_addr)
            continue;
        if (
            sock.connected and
            (sock.remote_addr != src_addr or sock.remote_port != src_port)
        )
            continue;
        return sock;
    }
    return null;
}

fn addLocked(ip_sock: *IPv4Socket) !void {
    const addr = ip_sock.local_addr;
    const port = ip_sock.local_port;
    if (sockets.get(port)) |head| {
        var it = head.list.iterator();
        while (it.next()) |node| {
            const base = node.curr.entry(
                krn.socket.Socket, "list"
            );
            const curr: *IPv4Socket = @fieldParentPtr(
                "sock", base
            );
            if (addr == 0 or curr.local_addr == 0 or addr == curr.local_addr)
                return krn.errors.PosixError.EADDRINUSE;
        }
        head.list.addTail(&ip_sock.sock.list);
    } else {
        sockets.put(port, &ip_sock.sock) catch
            return krn.errors.PosixError.ENOMEM;
    }
}

fn bindLocked(
    ip_sock: *IPv4Socket,
    addr: u32,
    port: u16
) !void {
    if (ip_sock.local_port != 0)
        return krn.errors.PosixError.EINVAL;

    const old_addr = ip_sock.local_addr;
    const old_port = ip_sock.local_port;
    errdefer {
        ip_sock.local_addr = old_addr;
        ip_sock.local_port = old_port;
    }
    ip_sock.local_addr = addr;
    ip_sock.local_port = port;
    if (port != 0)
        return addLocked(ip_sock);

    for (MIN_RANDOM_PORT..MAX_RANDOM_PORT) |local_port| {
        ip_sock.local_port = @intCast(local_port);
        addLocked(ip_sock) catch |err| switch (err) {
            error.EADDRINUSE => continue,
            else => return err,
        };
        return;
    }
    return ;
    // return try assignRandomPort(ip_sock);
}

fn sendSegment(
    sock: *IPv4Socket,
    flags: TCPFlags,
    rst_seq: u32,
    payload: []u8,
) !void {
    const tcp = TCPSocket.fromInet(sock);
    const hop = routing.lookup(sock.remote_addr) orelse
        return krn.errors.PosixError.EHOSTUNREACH;

    const pkt_len = krn.net.ethernet.ETH_HEADER_LEN
        + krn.net.ipv4.IP_HEADER_LEN_IHL5 + TCP_HDR_LEN + payload.len;
    const pkt = krn.net.Netbuf.new(
        hop.intf,
        pkt_len
    ) orelse
        return krn.errors.PosixError.ENOMEM;
    try pkt.pull(pkt_len - payload.len);
    try pkt.writeData(payload);
    try pkt.push(TCP_HDR_LEN);
    const tcp_hdr = pkt.getPtr(TCPHeader) catch |err| {
        pkt.release();
        return err;
    };
    tcp_hdr.* = TCPHeader.init(
        sock.local_port,
        sock.remote_port
    );
    tcp_hdr.setDataOffset(TCP_HDR_LEN / 4);
    tcp_hdr.setFlags(flags);
    if (flags.SYN) {
        tcp_hdr.setSeq(tcp.iss);
    } else if (flags.RST) {
        tcp_hdr.setSeq(rst_seq);
    } else {
        tcp_hdr.setSeq(tcp.snd_nxt);
    }
    if (flags.ACK)
        tcp_hdr.setAck(tcp.rcv_nxt); // TODO: handle RST+ACK
    tcp_hdr.window = std.mem.nativeToBig(u16, tcp.rcv_wnd);
    tcp_hdr.writeCsum(
        sock.local_addr,
        sock.remote_addr,
        @intCast(TCP_HDR_LEN + payload.len)
    );

    tcp.snd_nxt +%= payload.len;
    if (flags.SYN)
        tcp.snd_nxt = tcp.iss +% 1;
    try krn.net.ipv4.ip.output(
        pkt,
        &hop,
        sock.local_addr,
        sock.remote_addr,
        sock.sock.protocol,
        sock.ttl,
        true
    );
}

fn checkSeg(tcp: *TCPSocket, tcp_hdr: *TCPHeader, seg_len: u32) bool {
    const rcv_wnd = tcp.rcv_wnd;
    const rcv_nxt = tcp.rcv_nxt;
    const upper_limit = rcv_nxt +% rcv_wnd;
    var valid: bool = false;
    const seg_seq = tcp_hdr.getSeq();
    if (seg_len == 0 and rcv_wnd == 0) {
        if (seg_seq == tcp.rcv_nxt)
            valid = true;
    } else if (seg_len == 0 and rcv_wnd > 0) {
        if (tcp.rcv_nxt >= seg_seq and seg_seq < upper_limit)
            valid = true;
    } else if (seg_len > 0 and rcv_wnd == 0) {
    } else {
        const seg_limit = seg_seq + seg_len - 1;
        if ((tcp.rcv_nxt <= seg_seq   and seg_seq < upper_limit) or
            (tcp.rcv_nxt <= seg_limit and seg_limit < upper_limit))
            valid = true;
    }
    return valid;
}

pub fn receive(
    pkt: *krn.net.Netbuf,
    ip_header: *krn.net.ipv4.ip.IpHeader
) !void {
    const tcp_len = ip_header.totalLen() - ip_header.headerLen();
    var dispatched: bool = false;
    defer if (!dispatched) pkt.release();

    if (tcp_len > 0xFFFF)
        return;

    const tcp_hdr = try pkt.getPtr(TCPHeader);
    const seg_len = tcp_len - tcp_hdr.getHeaderLen();

    lock.lock();
    const ip_sock = getLocked(
        ip_header.saddr,
        std.mem.bigToNative(u16, tcp_hdr.src_port),
        ip_header.daddr,
        std.mem.bigToNative(u16, tcp_hdr.dst_port),
    ) orelse {
        lock.unlock();
        return ;
    };
    lock.unlock();

    try tcp_hdr.validateCSUM(
        ip_header.saddr,
        ip_header.daddr,
        @truncate(tcp_len)
    );

    const flags = tcp_hdr.getFlags();
    const tcp = TCPSocket.fromInet(ip_sock);
    if (flags.ACK) {
        tcp.snd_una = tcp_hdr.getAck();
        tcp.snd_wnd = tcp_hdr.getWindow();
    }
    switch (tcp.tcp_state) {
        .SYN_SENT => {
            // TODO: allow packets without ack
            // and if only SYN is set, make the state
            // SYN_RECV and send SYN-ACK.
            if (!flags.ACK)
                return;
            if (tcp_hdr.getAck() != tcp.snd_nxt) {
                if (flags.RST)
                    return;
                try sendSegment(
                    ip_sock,
                    .{ .RST = true },
                    tcp_hdr.getAck(),
                    ""
                );
                // TODO: stay in SYN_SENT once we retransmit the SYN
                tcp.setClosed();
                return;
            }
            if (flags.RST) {
                tcp.setClosed();
                return;
            }
            if (!flags.SYN)
                return;
            tcp.irs = tcp_hdr.getSeq();
            tcp.rcv_nxt = tcp.irs +% 1;
            try sendSegment(
                ip_sock,
                .{ .ACK = true },
                0,
                ""
            );
            tcp.tcp_state = .ESTABLISHED;
            ip_sock.sock.lock.lock();
            tcp.con_wq.wakeUpAll();
            ip_sock.sock.lock.unlock();
        },
        .ESTABLISHED => {
            const hdr_len = tcp_hdr.getHeaderLen();
            if (hdr_len < TCP_HDR_LEN or hdr_len > tcp_len)
                return;
            const payload_len = tcp_len - hdr_len;
            if (payload_len == 0 and !flags.FIN)
                return;

            const valid_seg = checkSeg(tcp, tcp_hdr, seg_len);
            if (!valid_seg) {
                // We drop packets that are not the next
                // sequence we can accept so the peer can
                // retransmit them. A possible improvement
                // would be to do SACK and only wake up
                // the reader if the range is filled.
                if (flags.RST)
                    return;
                try sendSegment(
                    ip_sock,
                    .{ .ACK = true },
                    0,
                    ""
                );
                return;
            }

            if (flags.RST) {
                if (tcp_hdr.getSeq() == tcp.rcv_nxt) {
                    tcp.setClosed();
                } else {
                    // TODO: Challenge ACK
                }
            }
            tcp.rcv_nxt +%= @intCast(payload_len);

            if (payload_len != 0) {
                pkt.pos += hdr_len;
                pkt.data = pkt.data[0 .. pkt.pos + payload_len];
                dispatched = true;
                ip_sock.sock.enqueue(pkt);
            }
            if (flags.FIN) {
                tcp.rcv_nxt +%= 1;
                ip_sock.sock.lock.lock();
                tcp.tcp_state = .CLOSE_WAIT;
                ip_sock.sock.rw_queue.wakeUpAll();
                ip_sock.sock.lock.unlock();
            }
            try sendSegment(
                ip_sock,
                .{ .ACK = true },
                0,
                ""
            );
        },
        else => {},
    }
}

fn connect(
    base: *krn.socket.Socket,
    addr: *anyopaque,
    addrlen: u32
) !void {
    const self: *IPv4Socket = @fieldParentPtr(
        "sock", base
    );
    const tcp = TCPSocket.fromInet(self);
    if (self.connected)
        return krn.errors.PosixError.EISCONN;
    if (tcp.tcp_state != .CLOSE)
        return krn.errors.PosixError.EINPROGRESS;
    if (addrlen < @sizeOf(krn.socket.sockaddr_in))
        return krn.errors.PosixError.EFAULT;
    const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
    if (addr_in.family != krn.socket.AF_INET)
        return krn.errors.PosixError.EAFNOSUPPORT;

    const hop = routing.lookup(addr_in.addr) orelse
        return krn.errors.PosixError.ENETUNREACH;
    const dev_addr = devinet.selectAddr(hop.dev, addr_in.addr) orelse
        return krn.errors.PosixError.EADDRNOTAVAIL;

    const autofind = self.local_addr == 0;
    var saddr = self.local_addr;
    if (autofind) {
        saddr = @bitCast(dev_addr);
    }

    lock.lock();
    if (self.local_port == 0) {
        errdefer lock.unlock();
        try bindLocked(self, saddr, 0);
    } else {
        self.local_addr = saddr;
    }
    lock.unlock();

    self.remote_addr = addr_in.addr;
    self.remote_port = std.mem.bigToNative(u16, addr_in.port);

    tcp.tcp_state = .SYN_SENT;
    tcp.snd_una = tcp.iss;
    tcp.rcv_wnd = 65000;
    errdefer tcp.tcp_state = .CLOSE;

    try sendSegment(self,
        .{ .SYN = true },
        0,
        ""
    );
    if (base.file.flags & krn.fs.file.O_NONBLOCK != 0)
        return krn.errors.PosixError.EINPROGRESS;
    try tcp.waitConnected();
}

fn sendmsg(
    base: *krn.socket.Socket,
    msg: *krn.socket.MsgHdr,
    flags: u32
) !usize {
    const self: *IPv4Socket = @fieldParentPtr(
        "sock", base
    );
    const tcp = TCPSocket.fromInet(self);
    if (tcp.tcp_state == .SYN_RECV or tcp.tcp_state == .SYN_SENT) {
        if (
            base.file.flags & krn.fs.file.O_NONBLOCK != 0
            or flags & krn.socket.MSG_DONTWAIT != 0
        )
            return krn.errors.PosixError.EINPROGRESS;
        try tcp.waitConnected();
    }
    if (tcp.tcp_state != .ESTABLISHED and tcp.tcp_state != .CLOSE_WAIT) {
        return krn.errors.PosixError.EPIPE;
    }

    const iovecs = try msg.iovecs();
    if (iovecs.len != 1)
        return krn.errors.PosixError.ENOSYS;
    const payload = iovecs[0].base orelse
        return krn.errors.PosixError.EFAULT;
    const payload_len = iovecs[0].len;
    if (payload_len > std.math.maxInt(u16) - krn.net.ipv4.IP_HEADER_LEN_IHL5 - TCP_HDR_LEN)
        return krn.errors.PosixError.EMSGSIZE;

    const next_hop = routing.lookup(self.remote_addr) orelse
        return krn.errors.PosixError.EHOSTUNREACH;

    const headers_len = krn.net.ipv4.IP_HEADER_LEN_IHL5 + TCP_HDR_LEN;
    const pkt_payload_len = @min(
        next_hop.intf.mtu - headers_len,
        tcp.mss,
        payload_len
    );


    // TODO, add SO_ERROR and handle sleeping in send/recv
    try sendSegment(
        self,
        .{ .ACK = true },
        0,
        payload[0..pkt_payload_len]
    );

    return pkt_payload_len;
}

fn recvmsg(
    base: *krn.socket.Socket,
    msg: *krn.socket.MsgHdr,
    flags: u32
) !usize {
    const tcp = TCPSocket.fromBase(base);
    _ = try msg.iovecs();
    const peek = flags & krn.socket.MSG_PEEK != 0;
    const pkt = try tcp.recvPacket(flags);

    const data = pkt.data[pkt.pos..];
    const copied = msg.copyToIov(data) catch |err| {
        if (peek)
            pkt.release()
        else
            base.requeueHead(pkt);
        return err;
    };
    msg.putName(&.{});
    msg.controllen = 0;
    msg.flags = 0;

    if (!peek and copied < data.len) {
        // User buffer too small - keep the rest for the next recvmsg call.
        pkt.pos += copied;
        base.requeueHead(pkt);
    } else {
        pkt.release();
    }
    return copied;
}

fn bind(base: *krn.socket.Socket, addr: *anyopaque, addrlen: u32) !void {
    const self: *IPv4Socket = @fieldParentPtr(
        "sock", base
    );
    if (addrlen < @sizeOf(krn.socket.sockaddr_in))
        return krn.errors.PosixError.EFAULT;
    const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
    if (addr_in.family != krn.socket.AF_INET)
        return krn.errors.PosixError.EAFNOSUPPORT;
    if (addr_in.addr != 0) {
        const hop = routing.lookup(addr_in.addr) orelse
            return krn.errors.PosixError.EADDRNOTAVAIL;
        if (!hop.local)
            return krn.errors.PosixError.EADDRNOTAVAIL;
    }

    lock.lock();
    defer lock.unlock();
    try bindLocked(
        self,
        addr_in.addr,
        std.mem.bigToNative(u16, addr_in.port)
    );
}

fn getName(
    base: *krn.socket.Socket,
    addr: *krn.socket.sockaddr,
    peer: bool
) !usize {
    const self: *IPv4Socket = @fieldParentPtr(
        "sock", base
    );
    const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));

    lock.lock();
    defer lock.unlock();
    if (peer and !self.connected)
        return krn.errors.PosixError.ENOTCONN;
    addr_in.* = .{
        .addr = if (peer) self.remote_addr else self.local_addr,
        .port = std.mem.nativeToBig(
            u16,
            if (peer) self.remote_port else self.local_port
        ),
    };
    return @sizeOf(krn.socket.sockaddr_in);
}

fn release(base: *krn.socket.Socket) !void {
    const self: *IPv4Socket = @fieldParentPtr(
        "sock", base
    );
    del(self);
    if (base.pkt_list) |head| {
        base.pkt_list = null;
        head.freePackets();
    }
    const tcp = TCPSocket.fromInet(self);
    _ = krn.timer.delSync(&tcp.timer);
    if (tcp.unacked_pkts) |head| {
        tcp.unacked_pkts = null;
        head.freePackets();
    }
    krn.mm.kfree(tcp);
}

pub const inet_tcp_ops = krn.socket.ProtocolOps{
    .ioctl      = krn.net.ipv4.af_inet.inet_ioctl,
    .poll       = raw.poll,
    .accept     = undefined,
    .connect    = connect,
    .bind       = bind,
    .recvmsg    = recvmsg,
    .sendmsg    = sendmsg,
    .listen     = undefined,
    .getName    = getName,
    .socketpair = undefined,
    .release    = release,
    .setopt     = raw.setopt,
};

pub fn init() void {
    sockets = std.AutoHashMap(u16, *krn.socket.Socket).init(
        krn.mm.kernel_allocator.allocator()
    );
}
