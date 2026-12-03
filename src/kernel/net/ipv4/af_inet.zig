const krn = @import("../../main.zig");
const uif = @import("../if.zig");
const in = @import("./main.zig");
const dev_ioctl = @import("../core/dev_ioctl.zig");
const std = @import("std");
const routing = @import("route.zig");
const arp = @import("./arp.zig");

const devinet = @import("./dev.zig");
pub const IPv4Dev = devinet.IPv4Dev;

pub const IPv4Socket = struct {
    sock:           krn.socket.Socket,
    ttl:            u8 = 64,
    local_addr:     u32 = 0,
    remote_addr:    u32 = 0,

    fn connect(
        base: *krn.socket.Socket,
        addr: *anyopaque,
        addrlen: u32
    ) !void {
        const self: *IPv4Socket = @fieldParentPtr("sock", base);
        if (addrlen < @sizeOf(krn.socket.sockaddr_in))
            return krn.errors.PosixError.EFAULT;
        const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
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
        const self: *IPv4Socket = @fieldParentPtr("sock", base);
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
        const saddr = devinet.selectAddr(next_hop.intf, next_hop.daddr) orelse
            return krn.errors.PosixError.EADDRNOTAVAIL;
        const ip_len = krn.net.ipv4.IP_HEADER_LEN + payload_len;
        const packet_size = krn.net.ETH_HEADER_LEN + ip_len;
        const netbuf = krn.net.Netbuf.new(next_hop.intf, packet_size) orelse
            return krn.errors.PosixError.ENOMEM;
        errdefer netbuf.release();

        // Write ICMP packet content
        try netbuf.pull(packet_size - payload_len);
        try netbuf.writeData(payload[0..payload_len]);

        // Write the IP packet content
        try netbuf.push(krn.net.ipv4.IP_HEADER_LEN);
        const ipheader = netbuf.getPtr(krn.net.ipv4.ip.IpHeader);
        ipheader.vers_ihl = 0x45;
        ipheader.ttl = self.ttl;
        ipheader.protocol = base.protocol;
        ipheader.frag_off = std.mem.nativeToBig(u16, krn.net.ipv4.ip.IP_DF);
        ipheader.tos = 0;
        ipheader.tot_len = std.mem.nativeToBig(u16, @intCast(ip_len));
        ipheader.id = 0;
        ipheader.saddr = if (self.local_addr != 0) self.local_addr else @bitCast(saddr);
        ipheader.daddr = if (self.remote_addr != 0) self.remote_addr else daddr_in.addr;
        ipheader.check = std.mem.nativeToBig(u16, ipheader.csum());

        // No queueing for now, if the neighbor is not known drop
        // packet, next ping will find neighbor (they responded)
        // and icmp can go out.
        const sent = arp.output(netbuf, @bitCast(next_hop.daddr)) catch {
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

        const packet_data = pkt.data[ip_start..][0..ip_len];

        if (msg.name) |name| {
            const sin = krn.socket.sockaddr_in{ .port = 0, .addr = ip_h.saddr };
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

    fn release(base: *krn.socket.Socket) !void {
        const self: *IPv4Socket = @fieldParentPtr("sock", base);
        switch (self.sock.socket_type) {
            krn.socket.SOCK_RAW => krn.net.ipv4.raw.del(&self.sock),
            else => {
                // TODO: other types;
            },
        }
        krn.mm.kfree(self);
    }

    fn setopt(
        base: *krn.socket.Socket,
        level: u32,
        optname: i32,
        optval: ?*anyopaque,
        optlen: i32
    ) !void {
        const self: *IPv4Socket = @fieldParentPtr("sock", base);
        krn.logger.INFO("ipv4 setopt level: {d}, optname: {d}, optval: {any}", .{level, optname, optval});
        if (level != krn.socket.SOL_IP)
            return krn.errors.PosixError.EINVAL;
        switch (optname) {
            in.IP_PKTINFO => {},
            in.IP_TTL => {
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
        const self: *IPv4Socket = @fieldParentPtr("sock", base);
        if (addrlen < @sizeOf(krn.socket.sockaddr_in))
            return krn.errors.PosixError.EFAULT;
        const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
        base.lock.lock();
        defer base.lock.unlock();

        self.local_addr = addr_in.addr;
    }

    fn getName(base: *krn.socket.Socket, addr: *krn.socket.sockaddr, peer: bool) !usize {
        // TODO: implement getpeername
        if (peer)
            return krn.errors.PosixError.EINVAL;
        const self: *IPv4Socket = @fieldParentPtr("sock", base);
        addr.sa_family = krn.socket.AF_INET;
        const addr_in: *krn.socket.sockaddr_in = @ptrCast(@alignCast(addr));
        addr_in.addr = self.local_addr;
        addr_in.port = 0;
        return @sizeOf(krn.socket.sockaddr_in);
    }

    fn poll(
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

    socket.sock.ops = &inet_raw_ops;
    switch (socket.sock.socket_type) {
        krn.socket.SOCK_RAW => krn.net.ipv4.raw.add(&socket.sock),
        else => {
            // TODO: other types
        },
    }
    return &socket.sock;
}

const inet_raw_ops = krn.socket.ProtocolOps{
    .ioctl      = inet_ioctl,
    .poll       = IPv4Socket.poll,
    .accept     = undefined,
    .connect    = IPv4Socket.connect,
    .bind       = IPv4Socket.bind,
    .recvmsg    = IPv4Socket.recvmsg,
    .sendmsg    = IPv4Socket.sendmsg,
    .listen     = undefined,
    .getName    = IPv4Socket.getName,
    .socketpair = undefined,
    .release    = IPv4Socket.release,
    .setopt     = IPv4Socket.setopt,
};

fn inet_ioctl(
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
