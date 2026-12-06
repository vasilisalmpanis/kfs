const std = @import("std");
const krn = @import("../../main.zig");
const routing = @import("route.zig");
const devinet = @import("./dev.zig");
const arp = @import("./arp.zig");
const raw = @import("./raw.zig");

const MIN_RANDOM_PORT: u16 = 32768;
const MAX_RANDOM_PORT: u16 = 60999;

const UDPHeader = extern struct {
    src_port:   u16,
    dst_port:   u16,
    length:     u16,
    chcksum:    u16,

    pub fn init(src_port: u16, dst_port: u16, payload_len: u16) UDPHeader {
        return .{
            .src_port = std.mem.nativeToBig(u16, src_port),
            .dst_port = std.mem.nativeToBig(u16, dst_port),
            .length = std.mem.nativeToBig(
                u16, payload_len + UDP_HDR_LEN
            ),
            .chcksum = 0,
        };
    }
};

const UDP_HDR_LEN = @sizeOf(UDPHeader);

var sockets: std.AutoHashMap(u16, *krn.socket.Socket) = undefined;
var lock = krn.Mutex.init();

fn add(ip_sock: *krn.net.ipv4.af_inet.IPv4Socket) !void {
    lock.lock();
    defer lock.unlock();

    try addLocked(ip_sock);
}

pub fn get(
    src_addr: u32,
    src_port: u16,
    dst_addr: u32,
    dst_port: u16,

) ?*krn.net.ipv4.af_inet.IPv4Socket {
    lock.lock();
    defer lock.unlock();

    return getLocked(
        src_addr,
        src_port,
        dst_addr,
        dst_port
    );
}

pub fn del(ip_sock: *krn.net.ipv4.af_inet.IPv4Socket) void {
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
) ?*krn.net.ipv4.af_inet.IPv4Socket {
    const head = sockets.get(dst_port) orelse
        return null;
    var it = head.list.iterator();
    while (it.next()) |node| {
        const base = node.curr.entry(krn.socket.Socket, "list");
        const sock: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr(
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

fn addLocked(ip_sock: *krn.net.ipv4.af_inet.IPv4Socket) !void {
    const addr = ip_sock.local_addr;
    const port = ip_sock.local_port;
    if (sockets.get(port)) |head| {
        var it = head.list.iterator();
        while (it.next()) |node| {
            const base = node.curr.entry(
                krn.socket.Socket, "list"
            );
            const curr: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr(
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
    ip_sock: *krn.net.ipv4.af_inet.IPv4Socket,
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
    return krn.errors.PosixError.EADDRINUSE;
}

pub fn receive(
    pkt: *krn.net.Netbuf,
    ip_header: *krn.net.ipv4.ip.IpHeader
) !bool {
    const total_len = std.mem.bigToNative(u16, ip_header.tot_len);
    const header_len = @as(usize, ip_header.ihl()) * 4;
    if (total_len < header_len)
        return false;
    const udp_len = total_len - header_len;
    if (
        udp_len < UDP_HDR_LEN
        or pkt.pos > pkt.data.len
        or udp_len > pkt.data.len - pkt.pos
    )
        return false;

    const udp_hdr = pkt.getPtr(UDPHeader);
    const data_len = std.mem.bigToNative(u16, udp_hdr.length);
    if (data_len < UDP_HDR_LEN or data_len > udp_len)
        return false;

    lock.lock();
    defer lock.unlock();
    const ip_sock = getLocked(
        ip_header.saddr,
        std.mem.bigToNative(u16, udp_hdr.src_port),
        ip_header.daddr,
        std.mem.bigToNative(u16, udp_hdr.dst_port),
    ) orelse
        return false;
    const new_pkt = pkt.clone() orelse
        return krn.errors.PosixError.ENOMEM;
    ip_sock.sock.enqueue(new_pkt);
    return false;
}

fn connect(
    base: *krn.socket.Socket,
    addr: *anyopaque,
    addrlen: u32
) !void {
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr(
        "sock", base
    );
    if (addrlen < @sizeOf(krn.socket.sockaddr_in))
        return krn.errors.PosixError.EFAULT;
    const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
    if (addr_in.family != krn.socket.AF_INET)
        return krn.errors.PosixError.EAFNOSUPPORT;

    const hop = routing.lookup(addr_in.addr) orelse
        return krn.errors.PosixError.ENETUNREACH;
    _ = devinet.selectAddr(hop.dev, addr_in.addr) orelse
        return krn.errors.PosixError.EADDRNOTAVAIL;

    lock.lock();
    defer lock.unlock();
    if (self.local_port == 0)
        try bindLocked(self, 0, 0);
    self.remote_addr = addr_in.addr;
    self.remote_port = std.mem.bigToNative(u16, addr_in.port);
    self.connected = true;
}

fn sendmsg(
    base: *krn.socket.Socket,
    msg: *krn.socket.MsgHdr,
    flags: u32
) !usize {
    _ = flags;
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr(
        "sock", base
    );

    const iovecs = try msg.iovecs();
    if (iovecs.len != 1)
        return krn.errors.PosixError.ENOSYS;
    const payload = iovecs[0].base orelse
        return krn.errors.PosixError.EFAULT;
    const payload_len = iovecs[0].len;
    if (payload_len > std.math.maxInt(u16) - krn.net.ipv4.IP_HEADER_LEN - UDP_HDR_LEN)
        return krn.errors.PosixError.EMSGSIZE;
    var dst_addr: u32 = undefined;
    var dst_port: u16 = undefined;
    var local_addr: u32 = undefined;
    var local_port: u16 = undefined;
    {
        lock.lock();
        defer lock.unlock();

        if (msg.name) |name| {
            if (msg.namelen < @sizeOf(krn.socket.sockaddr_in))
                return krn.errors.PosixError.EINVAL;
            const addr: *const krn.socket.sockaddr_in = @ptrCast(@alignCast(name));
            if (addr.family != krn.socket.AF_INET)
                return krn.errors.PosixError.EAFNOSUPPORT;
            dst_addr = addr.addr;
            dst_port = std.mem.bigToNative(u16, addr.port);
        } else if (self.connected) {
            dst_addr = self.remote_addr;
            dst_port = self.remote_port;
        } else {
            return krn.errors.PosixError.EDESTADDRREQ;
        }
        if (self.local_port == 0)
            try bindLocked(self, 0, 0);
        local_addr = self.local_addr;
        local_port = self.local_port;
    }

    const next_hop = routing.lookup(dst_addr) orelse
        return krn.errors.PosixError.EHOSTUNREACH;
    const saddr = if (local_addr != 0) local_addr else @as(u32, @bitCast(
        devinet.selectAddr(next_hop.dev, dst_addr) orelse
            return krn.errors.PosixError.EADDRNOTAVAIL,
    ));

    const data_len = krn.net.ipv4.IP_HEADER_LEN + UDP_HDR_LEN + payload_len;
    const packet_size = krn.net.ETH_HEADER_LEN + data_len;
    const netbuf = krn.net.Netbuf.new(
        next_hop.intf,
        packet_size
    ) orelse
        return krn.errors.PosixError.ENOMEM;
    errdefer netbuf.release();

    try netbuf.pull(packet_size - payload_len);
    try netbuf.writeData(payload[0..payload_len]);

    try netbuf.push(UDP_HDR_LEN);
    const udp_header = netbuf.getPtr(UDPHeader);
    udp_header.* = UDPHeader.init(
        local_port,
        dst_port,
        @intCast(payload_len)
    );

    // Write the IP packet content
    try netbuf.push(krn.net.ipv4.IP_HEADER_LEN);
    const ipheader = netbuf.getPtr(krn.net.ipv4.ip.IpHeader);
    ipheader.vers_ihl = 0x45;
    ipheader.ttl = self.ttl;
    ipheader.protocol = base.protocol;
    ipheader.frag_off = std.mem.nativeToBig(u16, krn.net.ipv4.ip.IP_DF);
    ipheader.tos = 0;
    ipheader.tot_len = std.mem.nativeToBig(u16, @intCast(data_len));
    ipheader.id = 0;
    ipheader.saddr = saddr;
    ipheader.daddr = dst_addr;
    ipheader.check = std.mem.nativeToBig(u16, ipheader.csum());

    const sent = arp.output(
        netbuf,
        @bitCast(next_hop.daddr)
    ) catch {
        return krn.errors.PosixError.EHOSTUNREACH;
    };
    if (sent)
        netbuf.release();
    return payload_len;
}

fn recvmsg(
    base: *krn.socket.Socket,
    msg: *krn.socket.MsgHdr,
    flags: u32
) !usize {
    _ = flags;
    const iovecs = try msg.iovecs();
    base.lock.lock();

    var new_pkt = base.dequeueNoLock();
    while (new_pkt == null) {
        if (base.file.flags & krn.fs.file.O_NONBLOCK != 0) {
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
        new_pkt = base.dequeueNoLock();
    }
    base.lock.unlock();

    const pkt = new_pkt.?;
    defer pkt.release();

    var ret_size: usize = 0;

    const ip_start: usize = krn.net.ETH_HEADER_LEN;
    if (pkt.data.len < ip_start + @sizeOf(krn.net.ipv4.ip.IpHeader))
        return krn.errors.PosixError.EINVAL;

    const ip_h: *align(1) const krn.net.ipv4.ip.IpHeader =
        @ptrCast(pkt.data[ip_start..].ptr);
    const ip_len: usize = std.mem.bigToNative(u16, ip_h.tot_len);

    if (ip_len < @sizeOf(krn.net.ipv4.ip.IpHeader) or
        ip_len > pkt.data.len - ip_start)
        return krn.errors.PosixError.EINVAL;

    const header_len = @as(usize, ip_h.vers_ihl & 0x0f) * 4;
    if (header_len < @sizeOf(krn.net.ipv4.ip.IpHeader) or
        header_len > ip_len or ip_len - header_len < UDP_HDR_LEN or
        pkt.pos != ip_start + header_len)
        return krn.errors.PosixError.EINVAL;

    const udp_hdr = pkt.getPtr(UDPHeader);
    const udp_len = std.mem.bigToNative(u16, udp_hdr.length);
    if (udp_len < UDP_HDR_LEN or udp_len > ip_len - header_len)
        return krn.errors.PosixError.EINVAL;
    try pkt.pull(UDP_HDR_LEN);

    const packet_data = pkt.data[
        pkt.pos .. pkt.pos + udp_len - UDP_HDR_LEN
    ];

    if (msg.name) |name| {
        const sin = krn.socket.sockaddr_in{
            .port = udp_hdr.src_port,
            .addr = ip_h.saddr
        };
        const len = @min(msg.namelen, @sizeOf(krn.socket.sockaddr_in));
        const src: [*]const u8 = @ptrCast(&sin);
        const dst: [*]u8 = @ptrCast(name);
        @memcpy(dst[0..len], src[0..len]);
        msg.namelen = @sizeOf(krn.socket.sockaddr_in);
    } else {
        msg.namelen = 0;
    }

    for (iovecs) |iov| {
        if (ret_size == packet_data.len)
            break;
        if (iov.len == 0)
            continue;
        const buf = iov.base orelse
            return if (ret_size > 0)
                ret_size
            else
                krn.errors.PosixError.EFAULT;
        const got = @min(iov.len, packet_data.len - ret_size);
        @memcpy(buf[0..got], packet_data[ret_size..][0..got]);
        ret_size += got;
        if (got < iov.len)
            break;
    }
    return ret_size;
}

fn bind(base: *krn.socket.Socket, addr: *anyopaque, addrlen: u32) !void {
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr(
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
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr(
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
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr(
        "sock", base
    );
    del(self);
    while (base.dequeue()) |pkt|
        pkt.release();
    krn.mm.kfree(self);
}

pub const inet_udp_ops = krn.socket.ProtocolOps{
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
