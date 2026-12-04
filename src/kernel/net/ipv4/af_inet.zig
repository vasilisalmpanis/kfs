const krn = @import("../../main.zig");
const uif = @import("../if.zig");
const in = @import("./main.zig");
const dev_ioctl = @import("../core/dev_ioctl.zig");
const std = @import("std");
const routing = @import("route.zig");
const raw = @import("raw.zig");

const devinet = @import("./dev.zig");
pub const IPv4Dev = devinet.IPv4Dev;

pub const IPv4Socket = struct {
    sock:           krn.socket.Socket,
    ttl:            u8 = 64,
    local_addr:     u32 = 0,
    remote_addr:    u32 = 0,
};

pub const inet_family = krn.socket.ProtocolFamily {
    .create = inet_create,
};


fn inet_create(socket_type: u16, protocol: u8) !*krn.socket.Socket {
    const socket = krn.mm.kmalloc(IPv4Socket) orelse
        return krn.errors.PosixError.ENOMEM;
    socket.sock.setup(krn.socket.AF_INET, socket_type, protocol);
    socket.ttl = 64;
    socket.local_addr = 0;
    socket.remote_addr = 0;

    socket.sock.ops = &raw.inet_raw_ops;
    switch (socket.sock.socket_type) {
        krn.socket.SOCK_RAW => krn.net.ipv4.raw.add(&socket.sock),
        else => {
            // TODO: other types
        },
    }
    return &socket.sock;
}

pub fn inet_ioctl(
    socket: *krn.socket.Socket,
    op: u32,
    data: usize
) !u32 {
    _ = socket;
    switch (op) {
        uif.SIOCGIFDSTADDR => return krn.errors.PosixError.EADDRNOTAVAIL,
        uif.SIOCADDRT,
        uif.SIOCDELRT => return routing.ioctl(op, data),
        else => {},
    }
    if (devinet.isDevinetIoctl(op))
        return devinet.devinetIoctl(op, data);
    if (dev_ioctl.isDevIoctl(op))
        return dev_ioctl.devIoctl(op, data);
    return krn.errors.PosixError.ENOTTY;
}
