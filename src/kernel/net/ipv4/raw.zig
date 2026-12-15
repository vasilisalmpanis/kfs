const std = @import("std");
const krn = @import("../../main.zig");
const routing = @import("route.zig");
const devinet = @import("./dev.zig");
const arp = @import("../arp.zig");

pub var sockets: [256]?*krn.socket.Socket = @splat(null);
pub var lock = krn.Mutex.init();

pub fn add(sock: *krn.socket.Socket) void {
    lock.lock();
    defer lock.unlock();

    if (sockets[sock.protocol]) |head| {
        head.list.addTail(&sock.list);
    } else {
        sockets[sock.protocol] = sock;
    }
}

pub fn del(sock: *krn.socket.Socket) void {
    lock.lock();
    defer lock.unlock();

    if (sockets[sock.protocol] == sock) {
        sockets[sock.protocol] = if (sock.list.isEmpty())
            null
        else
            sock.list.next.?.entry(krn.socket.Socket, "list");
    }
    sock.list.del();
}

pub fn map(
    proto:  u8,
    func:   *const fn(*krn.socket.Socket,?*anyopaque) anyerror!void,
    arg:    ?*anyopaque
) !void {
    lock.lock();
    defer lock.unlock();

    if (sockets[proto]) |head| {
        var it = head.list.iterator();
        while (it.next()) |i| {
            const item = i.curr.entry(krn.socket.Socket, "list");
            try func(item, arg);
        }
    }
}

pub fn raw_input(socket: *krn.socket.Socket, _pkt: ?*krn.net.Netbuf) !void {
    const pkt = _pkt orelse
        return ;
    const ip_sock: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr("sock", socket);
    const iphdr = try pkt.getIpHeader();
    if (ip_sock.remote_addr != 0 and ip_sock.remote_addr != iphdr.saddr)
        return;
    if (ip_sock.local_addr != 0 and ip_sock.local_addr != iphdr.daddr)
        return ;
    const new_pkt = pkt.clone() orelse
        return krn.errors.PosixError.ENOMEM;
    socket.enqueue(new_pkt);
}

fn connect(
    base: *krn.socket.Socket,
    addr: *anyopaque,
    addrlen: u32
) !void {
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr("sock", base);
    if (addrlen < @sizeOf(krn.socket.sockaddr_in))
        return krn.errors.PosixError.EFAULT;
    const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
    const hop = routing.lookup(addr_in.addr) orelse
        return krn.errors.PosixError.ENETUNREACH;
    if (hop.broadcast and !base.broadcast)
        return krn.errors.PosixError.EACCES;
    base.lock.lock();
    defer base.lock.unlock();

    self.remote_addr = addr_in.addr;
}

fn sendmsg(
    base: *krn.socket.Socket,
    msg: *krn.socket.MsgHdr,
    flags: u32
) !usize {
    _ = flags;
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr("sock", base);
    const iovecs = try msg.iovecs();
    if (iovecs.len != 1)
        return krn.errors.PosixError.ENOSYS;
    const payload = iovecs[0].base orelse
        return krn.errors.PosixError.EFAULT;
    const payload_len = iovecs[0].len;
    const name = msg.name orelse
        return krn.errors.PosixError.EDESTADDRREQ;
    if (msg.namelen < @sizeOf(krn.socket.sockaddr_in))
        return krn.errors.PosixError.EINVAL;
    const daddr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(name));
    if (daddr_in.family != krn.socket.AF_INET)
        return krn.errors.PosixError.EAFNOSUPPORT;
    const next_hop = routing.lookup(daddr_in.addr) orelse
        return krn.errors.PosixError.EHOSTUNREACH;
    if (next_hop.broadcast and !base.broadcast)
        return krn.errors.PosixError.EACCES;
    const saddr = devinet.selectAddr(next_hop.dev, next_hop.daddr) orelse
        return krn.errors.PosixError.EADDRNOTAVAIL;
    const ip_len = krn.net.ipv4.IP_HEADER_LEN_IHL5 + payload_len;
    const packet_size = krn.net.ethernet.ETH_HEADER_LEN + ip_len;
    var dispatched: bool = false;
    const netbuf = krn.net.Netbuf.new(next_hop.intf, packet_size) orelse
        return krn.errors.PosixError.ENOMEM;
    errdefer if (!dispatched) netbuf.release();

    // Write packet content
    try netbuf.pull(packet_size - payload_len);
    try netbuf.writeData(payload[0..payload_len]);

    dispatched = true;
    // Pass the netbuf down the stack to L3
    try krn.net.ipv4.ip.output(
        netbuf,
        &next_hop,
        if (self.local_addr != 0) self.local_addr else @bitCast(saddr),
        if (self.remote_addr != 0) self.remote_addr else daddr_in.addr,
        base.protocol,
        self.ttl,
        false
    );
    return payload_len;
}

fn recvmsg(
    base: *krn.socket.Socket,
    msg: *krn.socket.MsgHdr,
    flags: u32
) !usize {
    _ = try msg.iovecs();
    const pkt = try base.recvPacket(flags);
    defer pkt.release();

    const ip_start: usize = krn.net.ethernet.ETH_HEADER_LEN;
    if (pkt.data.len < ip_start + @sizeOf(krn.net.ipv4.ip.IpHeader))
        return krn.errors.PosixError.EINVAL;

    const ip_h = try pkt.getIpHeader();
    const ip_len: usize = std.mem.bigToNative(u16, ip_h.tot_len);

    if (ip_len < @sizeOf(krn.net.ipv4.ip.IpHeader) or
        ip_len > pkt.data.len - ip_start)
        return krn.errors.PosixError.EINVAL;

    const packet_data = pkt.data[ip_start..][0..ip_len];

    const sin = krn.socket.sockaddr_in{ .port = 0, .addr = ip_h.saddr };
    msg.putName(std.mem.asBytes(&sin));
    return try msg.recvDatagram(packet_data, flags);
}

fn release(base: *krn.socket.Socket) !void {
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr("sock", base);
    del(&self.sock);
    if (base.pkt_list) |head| {
        base.pkt_list = null;
        head.freePackets();
    }
    krn.mm.kfree(self);
}

pub fn setopt(
    base: *krn.socket.Socket,
    level: u32,
    optname: i32,
    optval: ?*anyopaque,
    optlen: i32
) !void {
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr("sock", base);
    krn.logger.INFO("ipv4 setopt level: {d}, optname: {d}, optval: {any}", .{level, optname, optval});
    if (level != krn.socket.SOL_IP)
        return krn.errors.PosixError.EINVAL;
    switch (optname) {
        krn.net.ipv4.IP_PKTINFO => {},
        krn.net.ipv4.IP_TTL => {
            if (optlen < 1 or optlen > 4)
                return krn.errors.PosixError.EFAULT;
            const _val = optval orelse
                return krn.errors.PosixError.EFAULT;
            const tmp: *u32 = @ptrCast(@alignCast(_val));
            const ttl_to_set: u8 = @intCast(tmp.*);
            base.lock.lock();
            defer base.lock.unlock();

            self.ttl = ttl_to_set;
        },
        else => {
            krn.logger.WARN("ipv4 setopt optname {d} not impl!", .{optname});
            return krn.errors.PosixError.EINVAL;
        }
    }
}

fn bind(base: *krn.socket.Socket, addr: *anyopaque, addrlen: u32) !void {
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr("sock", base);
    if (addrlen < @sizeOf(krn.socket.sockaddr_in))
        return krn.errors.PosixError.EFAULT;
    const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
    base.lock.lock();
    defer base.lock.unlock();

    self.local_addr = addr_in.addr;
}

pub fn getName(base: *krn.socket.Socket, addr: *krn.socket.sockaddr, peer: bool) !usize {
    // TODO: implement getpeername
    if (peer)
        return krn.errors.PosixError.EINVAL;
    const self: *krn.net.ipv4.af_inet.IPv4Socket = @fieldParentPtr("sock", base);
    addr.sa_family = krn.socket.AF_INET;
    const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
    addr_in.addr = self.local_addr;
    addr_in.port = std.mem.nativeToBig(u16, self.local_port);
    return @sizeOf(krn.socket.sockaddr_in);
}

pub fn poll(
    base: *krn.socket.Socket,
    pollfd: *krn.poll.PollFd,
    poll_table: ?*krn.poll.PollTable
) !usize {
    var ready: u32 = 0;

    if (pollfd.events & krn.poll.POLLIN != 0) {
        base.lock.lock();
        const avail: u8 = if (base.pkt_list != null) 1 else 0;
        base.lock.unlock();
        if (avail > 0) {
            pollfd.revents |= krn.poll.POLLIN;
            ready = 1;
        }
    }
    if (pollfd.events & krn.poll.POLLOUT != 0) {
        pollfd.revents |= krn.poll.POLLOUT;
        ready = 1;
    }
    if (
        ready == 0
        and pollfd.events & (krn.poll.POLLIN | krn.poll.POLLOUT) != 0
    ) {
        if (poll_table) |pt|
            try pt.addNode(&base.rw_queue);
    }
    return ready;
}

pub const inet_raw_ops = krn.socket.ProtocolOps{
    .ioctl      = krn.net.ipv4.af_inet.inet_ioctl,
    .poll       = poll,
    .accept     = undefined,
    .connect    = connect,
    .bind       = bind,
    .recvmsg    = recvmsg,
    .sendmsg    = sendmsg,
    .listen     = undefined,
    .getName    = getName,
    .socketpair = undefined,
    .release    = release,
    .setopt     = setopt,
};
