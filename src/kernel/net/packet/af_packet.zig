// Documentation about how AF_PACKET works:
// https://man7.org/linux/man-pages/man7/packet.7.html
const std = @import("std");
const kernel = @import("../../main.zig");
const MsgHdr = kernel.socket.MsgHdr;

pub const PACKET_HOST: u8        = 0;
pub const PACKET_BROADCAST: u8   = 1;
pub const PACKET_OTHERHOST: u8   = 3;
pub const PACKET_OUTGOING: u8    = 4;

var sockets: ?*kernel.socket.Socket = null;
var lock = kernel.Mutex.init();

fn add(sock: *kernel.socket.Socket) void {
    if (sockets) |head| {
        head.list.addTail(&sock.list);
    } else {
        sockets = sock;
    }
}

fn isRegistered(sock: *kernel.socket.Socket) bool {
    return sockets == sock or !sock.list.isEmpty();
}

fn del(sock: *kernel.socket.Socket) void {
    if (sockets == sock) {
        sockets = if (sock.list.isEmpty())
            null
        else
            sock.list.next.?.entry(kernel.socket.Socket, "list");
    }
    sock.list.del();
}

fn packetRcv(self: *PacketSocket, pkt: *kernel.net.Netbuf, eth_type: u16) void {
    const eth_p_all = std.mem.nativeToBig(u16, kernel.net.ethernet.ETH_P_ALL);
    if (self.protocol == 0)
        return;
    if (self.protocol != eth_p_all and self.protocol != eth_type)
        return;
    if (self.ifindex != 0 and self.ifindex != pkt.dev.ifindex)
        return;
    const clone = pkt.clone() orelse
        return;
    self.sock.enqueue(clone);
}

pub fn deliver(pkt: *kernel.net.Netbuf, eth_type: u16) void {
    lock.lock();
    defer lock.unlock();

    const head = sockets orelse
        return;
    var it = head.list.iterator();
    while (it.next()) |node| {
        const sock = node.curr.entry(kernel.socket.Socket, "list");
        packetRcv(@fieldParentPtr("sock", sock), pkt, eth_type);
    }
}

const packet_family = kernel.socket.ProtocolFamily {
    .create = packet_create,
};

const packet_protocol_ops = kernel.socket.ProtocolOps{
    .ioctl          = PacketSocket.ioctl,
    .getName        = PacketSocket.getName,
    .bind           = PacketSocket.bind,
    .listen         = PacketSocket.listen,
    .accept         = PacketSocket.accept,
    .connect        = PacketSocket.connect,
    .recvmsg        = PacketSocket.recvmsg,
    .sendmsg        = PacketSocket.sendmsg,
    .poll           = PacketSocket.poll,
    .socketpair     = PacketSocket.socketpair,
    .release        = PacketSocket.release,
    .setopt         = PacketSocket.setopt,
};

pub const PacketSocket = struct {
    sock: kernel.socket.Socket,
    // 0 means any device
    ifindex: u32 = 0,
    // big endian ETH_P_*, 0 means none
    protocol: u16 = 0,

    fn ioctl(
        base: *kernel.socket.Socket,
        op: u32,
        data: usize
    ) !usize {
        _ = base;
        _ = op;
        _ = data;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn getName(
        base: *kernel.socket.Socket,
        addr: *kernel.socket.sockaddr,
        peer: bool
    ) !usize {
        _ = base;
        _ = addr;
        _ = peer;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn bind(
        base: *kernel.socket.Socket,
        addr: *anyopaque,
        addrlen: u32
    ) !void {
        const self: *PacketSocket = @fieldParentPtr("sock", base);
        if (addrlen < @sizeOf(kernel.socket.sockaddr_ll))
            return kernel.errors.PosixError.EINVAL;
        const sll: *align(1) const kernel.socket.sockaddr_ll = @ptrCast(addr);
        if (sll.family != kernel.socket.AF_PACKET)
            return kernel.errors.PosixError.EINVAL;

        var ifindex: u32 = 0;
        if (sll.ifindex != 0) {
            const dev = kernel.net.dev.getByIndex(@bitCast(sll.ifindex)) orelse
                return kernel.errors.PosixError.ENODEV;
            ifindex = dev.ifindex;
        }

        lock.lock();
        defer lock.unlock();
        self.ifindex = ifindex;
        if (sll.protocol != 0)
            self.protocol = sll.protocol;
        if (!isRegistered(base))
            add(base);
    }

    fn listen(
        base: *kernel.socket.Socket,
        backlog: u32
    ) !void {
        _ = base;
        _ = backlog;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn connect(
        base: *kernel.socket.Socket,
        addrbaseptr: *anyopaque,
        addrlen: u32
    ) !void {
        _ = base;
        _ = addrbaseptr;
        _ = addrlen;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn accept(base: *kernel.socket.Socket) !u32 {
        _ = base;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn recvmsg(
        base: *kernel.socket.Socket,
        msg: *MsgHdr,
        flags: u32
    ) !usize {
        _ = try msg.iovecs();
        const pkt = try base.recvPacket(flags);
        defer pkt.release();

        const hdr = try pkt.getEthernetHeader();
        const dev = pkt.dev;

        var sll = kernel.socket.sockaddr_ll{
            .protocol = hdr.eth_type,
            .ifindex = @bitCast(dev.ifindex),
            .hatype = kernel.net.intf.ARPHRD_ETHER,
            .pkttype = pktType(dev, &hdr.dest_mac),
            .halen = kernel.net.ethernet.ETH_ADDR_LEN,
            .addr = @splat(0),
        };
        @memcpy(sll.addr[0..kernel.net.ethernet.ETH_ADDR_LEN], &hdr.src_mac);
        msg.putName(std.mem.asBytes(&sll));

        return try msg.recvDatagram(
            pkt.data[kernel.net.ethernet.ETH_HEADER_LEN..], flags
        );
    }

    fn pktType(
        dev: *kernel.net.dev.NetDevice,
        dest: *const [kernel.net.ethernet.ETH_ADDR_LEN]u8
    ) u8 {
        if (std.mem.eql(u8, dest, &dev.broadcast))
            return PACKET_BROADCAST;
        if (std.mem.eql(u8, dest, &dev.dev_addr))
            return PACKET_HOST;
        return PACKET_OTHERHOST;
    }

    fn sendmsg(
        base: *kernel.socket.Socket,
        msg: *MsgHdr,
        flags: u32
    ) !usize {
        _ = flags;
        const self: *PacketSocket = @fieldParentPtr("sock", base);
        const eth = kernel.net.ethernet;

        const name = msg.name orelse
            return kernel.errors.PosixError.EDESTADDRREQ;
        if (msg.namelen < @offsetOf(kernel.socket.sockaddr_ll, "addr"))
            return kernel.errors.PosixError.EINVAL;
        const sll: *align(1) const kernel.socket.sockaddr_ll = @ptrCast(name);
        if (sll.family != kernel.socket.AF_PACKET)
            return kernel.errors.PosixError.EINVAL;
        if (sll.halen < eth.ETH_ADDR_LEN or
            msg.namelen < @offsetOf(kernel.socket.sockaddr_ll, "addr") + @as(u32, sll.halen))
            return kernel.errors.PosixError.EINVAL;

        lock.lock();
        var ifindex = self.ifindex;
        var protocol = self.protocol;
        lock.unlock();
        if (sll.ifindex != 0)
            ifindex = @bitCast(sll.ifindex);
        if (sll.protocol != 0)
            protocol = sll.protocol;

        const dev = kernel.net.dev.getByIndex(ifindex) orelse
            return kernel.errors.PosixError.ENXIO;
        if (dev.flags & kernel.net.intf.IFF_UP == 0)
            return kernel.errors.PosixError.ENETDOWN;

        const iovecs = try msg.iovecs();
        const len = kernel.socket.iovLen(iovecs);
        if (len > dev.mtu)
            return kernel.errors.PosixError.EMSGSIZE;

        const pkt = kernel.net.Netbuf.new(dev, eth.ETH_HEADER_LEN + len) orelse
            return kernel.errors.PosixError.ENOMEM;
        pkt.pull(eth.ETH_HEADER_LEN) catch |err| {
            pkt.release();
            return err;
        };
        pkt.writeIovecs(iovecs) catch |err| {
            pkt.release();
            return err;
        };
        try eth.output(
            pkt,
            sll.addr[0..eth.ETH_ADDR_LEN].*,
            std.mem.bigToNative(u16, protocol),
        );
        return len;
    }

    fn poll(
        base: *kernel.socket.Socket,
        pollfd: *kernel.poll.PollFd,
        pollbasetable: ?*kernel.poll.PollTable
    ) !usize {
        _ = base;
        _ = pollfd;
        _ = pollbasetable;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn socketpair(
        socket_a: *kernel.socket.Socket,
        socket_b: *kernel.socket.Socket
    ) !void {
        _ = socket_a;
        _ = socket_b;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn release(base: *kernel.socket.Socket) !void {
        const self: *PacketSocket = @fieldParentPtr("sock", base);
        lock.lock();
        if (isRegistered(base))
            del(base);
        lock.unlock();
        if (base.pkt_list) |head| {
            base.pkt_list = null;
            head.freePackets();
        }
        kernel.mm.kfree(self);
    }

    fn setopt(
        base: *kernel.socket.Socket,
        level: u32,
        optname: i32,
        optval: ?*anyopaque,
        optlen: i32
    ) !void {
        _ = base;
        _ = optval;
        _ = optlen;
        if (level != kernel.socket.SOL_PACKET)
            return kernel.errors.PosixError.ENOPROTOOPT;
        kernel.logger.WARN("packet setopt optname {d} not impl!", .{optname});
        return kernel.errors.PosixError.ENOPROTOOPT;
    }

};

fn packet_create(socket_type: u16, protocol: u8) !*kernel.socket.Socket {
    if (socket_type & kernel.socket.SOCK_TYPE_MASK != kernel.socket.SOCK_DGRAM)
        return kernel.errors.PosixError.ESOCKTNOSUPPORT;
    const socket = kernel.mm.kmalloc(PacketSocket) orelse
        return kernel.errors.PosixError.ENOMEM;
    socket.sock.setup(kernel.socket.AF_PACKET, socket_type, protocol);
    socket.ifindex = 0;
    socket.protocol = protocol;
    kernel.logger.INFO("af packet called with socket type {any}, protocol {any}\n", .{socket.sock.socket_type, socket.sock.protocol});
    socket.sock.ops = &packet_protocol_ops;
    return &socket.sock;
}

pub fn init() void {
    kernel.socket.net_families[kernel.socket.AF_PACKET] = &packet_family;
}
