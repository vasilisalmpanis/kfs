const kernel = @import("../../main.zig");
const MsgHdr = kernel.socket.MsgHdr;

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
    .setopt         = undefined,
};

pub const PacketSocket = struct {
    sock: kernel.socket.Socket,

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
        _ = base;
        _ = addr;
        _ = addrlen;
        return kernel.errors.PosixError.ENOSYS;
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
        _ = base;
        _ = msg;
        _ = flags;
        return kernel.errors.PosixError.ENOSYS;
    }

    fn sendmsg(
        base: *kernel.socket.Socket,
        msg: *MsgHdr,
        flags: u32
    ) !usize {
        _ = base;
        _ = msg;
        _ = flags;
        return kernel.errors.PosixError.ENOSYS;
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
        return kernel.mm.kfree(base);
    }

    fn setopt(
        base: *kernel.socket.Socket,
        level: u32,
        optname: i32,
        optval: ?*anyopaque,
        optlen: i32
    ) !void {
        _ = base;
        _ = level;
        _ = optname;
        _ = optval;
        _ = optlen;
        return kernel.errors.PosixError.ENOSYS;
    }

};

fn packet_create(socket_type: u16, protocol: u8) !*kernel.socket.Socket {
    if (socket_type & kernel.socket.SOCK_TYPE_MASK != kernel.socket.SOCK_DGRAM)
        return kernel.errors.PosixError.ESOCKTNOSUPPORT;
    const socket = kernel.mm.kmalloc(PacketSocket) orelse
        return kernel.errors.PosixError.ENOMEM;
    socket.sock.setup(kernel.socket.AF_PACKET, socket_type, protocol);
    kernel.logger.INFO("af packet called with socket type {any}, protocol {any}\n", .{socket.sock.socket_type, socket.sock.protocol});
    socket.sock.ops = &packet_protocol_ops;
    return &socket.sock;
}

pub fn init() void {
    kernel.socket.net_families[kernel.socket.AF_PACKET] = &packet_family;
}
