const kernel = @import("../../main.zig");
const std = @import("std");
const uif = @import("../if.zig");
const route = kernel.net.ipv4.route;

pub const IPv4Dev = struct {
    list:       kernel.list.ListHead,
    label:      [uif.IFNAMSIZ]u8,
    ip:         [4]u8,
    broadcast:  [4]u8,
    mask:       u32,

    pub fn new(
        label: []const u8,
        ip: [4]u8,
        mask: u32,
    ) ?*IPv4Dev {
        if (label.len >= uif.IFNAMSIZ)
            return null;
        const ipv4_dev = kernel.mm.kmalloc(IPv4Dev) orelse
            return null;
        ipv4_dev.list.setup();
        ipv4_dev.label = @splat(0);
        @memcpy(ipv4_dev.label[0..label.len], label);
        ipv4_dev.ip = ip;
        ipv4_dev.broadcast = @splat(0);
        ipv4_dev.mask = mask;
        return ipv4_dev;
    }

    pub fn getLabel(self: *const IPv4Dev) []const u8 {
        return std.mem.sliceTo(&self.label, 0);
    }
};

const DEFAULT_MASK: u32 = std.mem.nativeToBig(u32, 0xFFFFFF00);

fn calcBroadcast(ip: [4]u8, mask: u32) [4]u8 {
    return @bitCast(@as(u32, @bitCast(ip)) | ~mask);
}

fn subnet(ifa: *const IPv4Dev) u32 {
    return @as(u32, @bitCast(ifa.ip)) & ifa.mask;
}

pub fn selectAddr(net_dev: *kernel.net.dev.NetDevice, dst: u32) ?[4]u8 {
    net_dev.lock.lock();
    defer net_dev.lock.unlock();

    const head = net_dev.ip_list orelse return null;
    var it = head.list.iterator();
    while (it.next()) |node| {
        const ifa = node.curr.entry(IPv4Dev, "list");
        if (subnet(ifa) == (dst & ifa.mask))
            return ifa.ip;
    }
    return head.ip;
}

/// Adds the routes owned by an address, e.g. 10.0.2.15/24 on eth0:
///   local 10.0.2.15/32  dev eth0   deliver to this host
///         10.0.2.0/24   dev eth0   prefix route, skipped for a /32 address
/// On a loopback device the prefix route is local too, so the whole
/// 127.0.0.0/8 is accepted.
/// For eth0 based on device flags the route only gets RTF_UP and not RTF_LOCAL.
/// packets for ip addresses on routes that are not local are dropped on receive.
fn addIfaRoutes(net_dev: *kernel.net.dev.NetDevice, ifa: *const IPv4Dev) !void {
    if (ifa.mask != 0xFFFF_FFFF) {
        const flags: u32 = if (net_dev.flags & uif.IFF_LOOPBACK != 0)
            route.RTF_LOCAL
        else
            0;
        // Another address on the same subnet may have added it already
        route.add(net_dev, subnet(ifa), ifa.mask, 0, flags) catch |err| {
            if (err != kernel.errors.PosixError.EEXIST)
                return err;
        };
    }
    errdefer delIfaRoutes(net_dev, ifa);
    try route.add(net_dev, @bitCast(ifa.ip), 0xFFFF_FFFF, 0, route.RTF_LOCAL);
}

/// Removes the routes added by addIfaRoutes. The prefix route stays
/// while another address on the same subnet still uses it.
/// Expects ifa to be already removed from net_dev.ip_list
fn delIfaRoutes(net_dev: *kernel.net.dev.NetDevice, ifa: *const IPv4Dev) void {
    _ = route.del(net_dev, @bitCast(ifa.ip), 0xFFFF_FFFF, 0);
    if (ifa.mask == 0xFFFF_FFFF)
        return;
    if (net_dev.ip_list) |head| {
        var it = head.list.iterator();
        while (it.next()) |node| {
            const curr = node.curr.entry(IPv4Dev, "list");
            if (curr.mask == ifa.mask and subnet(curr) == subnet(ifa))
                return;
        }
    }
    _ = route.del(net_dev, subnet(ifa), ifa.mask, 0);
}

pub fn setAddr(
    net_dev: *kernel.net.dev.NetDevice,
    ifa: ?*IPv4Dev,
    label: []const u8,
    ip: [4]u8,
    mask: [4]u8,
) !void {
    if (!route.validMask(@bitCast(mask)))
        return kernel.errors.PosixError.EINVAL;

    const new_ifa = if (ifa) |old| blk: {
        if (std.mem.eql(u8, &old.ip, &ip))
            return;
        net_dev.delIP(old);
        delIfaRoutes(net_dev, old);
        break :blk old;
    } else IPv4Dev.new(label, ip, 0) orelse
        return kernel.errors.PosixError.ENOBUFS;
    errdefer kernel.mm.kfree(new_ifa);

    new_ifa.ip = ip;
    new_ifa.mask = @bitCast(mask);
    new_ifa.broadcast = @splat(0);
    if (net_dev.flags & uif.IFF_BROADCAST != 0)
        new_ifa.broadcast = calcBroadcast(ip, new_ifa.mask);

    try addIfaRoutes(net_dev, new_ifa);
    net_dev.addIP(new_ifa);
}

fn putAddr(sin: *kernel.socket.sockaddr_in, ip: [4]u8) void {
    sin.* = .{ .port = 0, .addr = @bitCast(ip) };
}

pub fn isDevinetIoctl(op: u32) bool {
    return switch (op) {
        uif.SIOCGIFADDR,
        uif.SIOCGIFBRDADDR,
        uif.SIOCGIFNETMASK,
        uif.SIOCSIFADDR,
        uif.SIOCSIFBRDADDR,
        uif.SIOCSIFNETMASK => true,
        else => false,
    };
}

pub fn devinetIoctl(op: u32, data: usize) !u32 {
    if (data == 0)
        return kernel.errors.PosixError.EFAULT;
    const ifr: *uif.Ifreq = @ptrFromInt(data);
    const sin: *kernel.socket.sockaddr_in = @ptrCast(@alignCast(&ifr.ifr_ifru.addr));
    const in_addr: [4]u8 = @bitCast(sin.addr);

    switch (op) {
        uif.SIOCSIFADDR,
        uif.SIOCSIFBRDADDR,
        uif.SIOCSIFNETMASK => if (sin.family != kernel.socket.AF_INET)
            return kernel.errors.PosixError.EINVAL,
        else => {},
    }

    const net_dev = kernel.net.dev.getByName(ifr.devName()) orelse
        return kernel.errors.PosixError.ENODEV;

    // Lets call all helpers with locks taken and avoid race conditions
    // all together.
    net_dev.lock.lock();
    defer net_dev.lock.unlock();

    const ifa = net_dev.lookupLabel(ifr.name());

    // SIOCSIFADDR creates the intf ip address. All
    // other ioctl cmds require it to exist. Decouple
    // its creation outside of switch to avoid duplicating
    // calls to lookupLabel in every case.
    if (op == uif.SIOCSIFADDR) {
        try setAddr(net_dev, ifa, ifr.name(), in_addr, @bitCast(DEFAULT_MASK));
        return 0;
    }
    const found = ifa orelse
        return kernel.errors.PosixError.EADDRNOTAVAIL;

    switch (op) {
        uif.SIOCGIFADDR => putAddr(sin, found.ip),
        uif.SIOCGIFBRDADDR => putAddr(sin, found.broadcast),
        uif.SIOCGIFNETMASK => putAddr(sin, @bitCast(found.mask)),
        uif.SIOCSIFBRDADDR => found.broadcast = in_addr,
        else => return kernel.errors.PosixError.ENOTTY,
    }
    return 0;
}
