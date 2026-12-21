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

// Point to Point and Host routes don't have
// broadcast addresses.
fn hasBroadcast(ifa: *const IPv4Dev) bool {
    if (@as(u32, @bitCast(ifa.broadcast)) == 0)
        return false;
    return ifa.mask != 0xFFFF_FFFF and ifa.mask != std.mem.nativeToBig(u32, 0xFFFF_FFFE);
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
///   brd   10.0.2.255/32 dev eth0   directed broadcast, needs IFF_BROADCAST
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
    try addBrdRoute(net_dev, ifa);
}

/// Removes the routes added by addIfaRoutes. The prefix and broadcast
/// routes stay until the last address on the device stops using them
/// Expects ifa to be already removed from net_dev.ip_list
fn delIfaRoutes(net_dev: *kernel.net.dev.NetDevice, ifa: *const IPv4Dev) void {
    _ = route.del(net_dev, @bitCast(ifa.ip), 0xFFFF_FFFF, 0);
    delBrdRoute(net_dev, ifa);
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

fn addBrdRoute(net_dev: *kernel.net.dev.NetDevice, ifa: *const IPv4Dev) !void {
    if (!hasBroadcast(ifa))
        return;
    route.add(
        net_dev, @bitCast(ifa.broadcast), 0xFFFF_FFFF, 0, route.RTF_BROADCAST
    ) catch |err| {
        if (err != kernel.errors.PosixError.EEXIST)
            return err;
    };
}

fn delBrdRoute(net_dev: *kernel.net.dev.NetDevice, ifa: *const IPv4Dev) void {
    if (!hasBroadcast(ifa))
        return;
    if (net_dev.ip_list) |head| {
        var it = head.list.iterator();
        while (it.next()) |node| {
            const curr = node.curr.entry(IPv4Dev, "list");
            if (curr != ifa and hasBroadcast(curr) and
                std.mem.eql(u8, &curr.broadcast, &ifa.broadcast))
                return;
        }
    }
    _ = route.del(net_dev, @bitCast(ifa.broadcast), 0xFFFF_FFFF, 0);
}

fn setBroadcast(net_dev: *kernel.net.dev.NetDevice, ifa: *IPv4Dev, brd: [4]u8) !void {
    const old = ifa.broadcast;
    delBrdRoute(net_dev, ifa);
    ifa.broadcast = brd;
    addBrdRoute(net_dev, ifa) catch |err| {
        ifa.broadcast = old;
        addBrdRoute(net_dev, ifa) catch {};
        return err;
    };
}

fn setNetMask(net_dev: *kernel.net.dev.NetDevice, ifa: *IPv4Dev, mask: u32) !void {
    if (!route.validMask(mask))
        return kernel.errors.PosixError.EINVAL;
    if (ifa.mask == mask)
        return;

    const old_mask = ifa.mask;
    const old_brd = ifa.broadcast;
    net_dev.delIP(ifa);
    delIfaRoutes(net_dev, ifa);

    ifa.mask = mask;

    if (net_dev.flags & uif.IFF_BROADCAST != 0 and
        std.mem.eql(u8, &old_brd, &calcBroadcast(ifa.ip, old_mask)))
        ifa.broadcast = calcBroadcast(ifa.ip, mask);

    addIfaRoutes(net_dev, ifa) catch |err| {
        ifa.mask = old_mask;
        ifa.broadcast = old_brd;
        addIfaRoutes(net_dev, ifa) catch {};
        net_dev.addIP(ifa);
        return err;
    };
    net_dev.addIP(ifa);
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
        uif.SIOCSIFBRDADDR => try setBroadcast(net_dev, found, in_addr),
        uif.SIOCSIFNETMASK => try setNetMask(net_dev, found, @bitCast(in_addr)),
        else => return kernel.errors.PosixError.ENOTTY,
    }
    return 0;
}
