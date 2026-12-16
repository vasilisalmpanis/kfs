const krn = @import("../../main.zig");
const uif = @import("../if.zig");
const in = @import("./main.zig");
const dev_ioctl = @import("../core/dev_ioctl.zig");
const std = @import("std");
const routing = @import("route.zig");
const raw = @import("raw.zig");
const udp = @import("udp.zig");
const tcp = @import("tcp.zig");

const devinet = @import("./dev.zig");
pub const IPv4Dev = devinet.IPv4Dev;

pub const IPv4Socket = struct {
    sock:           krn.socket.Socket,
    ttl:            u8 = 64,
    local_addr:     u32 = 0,
    local_port:     u16 = 0,
    remote_addr:    u32 = 0,
    remote_port:    u16 = 0,
    connected:      bool = false,

    // TCP internal
    tcp_state:      tcp.TCPState = .CLOSE,
    snd_nxt:        u32,
    snd_una:        u32,
    snd_wnd:        u32,
    iss:            u32,

    rcv_nxt:        u32,
    rcv_wnd:        u32,
    irs:            u32,

    pub fn setup(
        self: *IPv4Socket,
        family: u16,
        socket_type: u16,
        protocol: u8
    ) void {
        self.sock.setup(family, socket_type, protocol);
        self.ttl = 64;
        self.local_addr = 0;
        self.local_port = 0;
        self.remote_addr = 0;
        self.remote_port = 0;
        self.connected = false;
        self.tcp_state = .CLOSE;
        self.snd_nxt = 0;
        self.snd_una = 0;
        self.snd_wnd = 0;
        self.iss = 0;
        self.rcv_nxt = 0;
        self.rcv_wnd = 0;
        self.irs = 0;
    }
};

pub const inet_family = krn.socket.ProtocolFamily {
    .create = inet_create,
};


fn inet_create(socket_type: u16, protocol: u8) !*krn.socket.Socket {
    const socket = krn.mm.kmalloc(IPv4Socket) orelse
        return krn.errors.PosixError.ENOMEM;
    errdefer krn.mm.kfree(socket);
    socket.setup(krn.socket.AF_INET, socket_type, protocol);

    switch (socket.sock.socket_type) {
        krn.socket.SOCK_RAW => {
            socket.sock.ops = &raw.inet_raw_ops;
            krn.net.ipv4.raw.add(&socket.sock);
        },
        krn.socket.SOCK_DGRAM => {
            if (
                protocol != krn.net.ipv4.IPPROTO_UDP
                and protocol != krn.net.ipv4.IPPROTO_IP
            )
                return krn.errors.PosixError.EINVAL;
            socket.sock.protocol = krn.net.ipv4.IPPROTO_UDP;
            socket.sock.ops = &udp.inet_udp_ops;
        },
        krn.socket.SOCK_STREAM => {
            if (
                protocol != krn.net.ipv4.IPPROTO_TCP
                and protocol != krn.net.ipv4.IPPROTO_IP
            )
                return krn.errors.PosixError.EINVAL;
            socket.sock.protocol = krn.net.ipv4.IPPROTO_TCP;
            socket.sock.ops = &tcp.inet_tcp_ops;
        },
        else => {
            return krn.errors.PosixError.EAFNOSUPPORT;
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
