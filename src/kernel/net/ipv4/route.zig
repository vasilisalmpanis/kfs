// IPv4 routing table
//
// Mask and prefix length
//
//   address  10.0.2.15        00001010.00000000.00000010.00001111
//   mask     255.255.255.0    11111111.11111111.11111111.00000000
//                             |<---- network /24 ----->| <-host->
//   dst      10.0.2.0         address & mask (host bits cleared)
//
//   prefix length = number of 1 bits in the mask = @popCount(mask)
//
//   255.255.255.255  /32  one host
//   255.255.255.0    /24  256 addresses
//   255.0.0.0        /8   16M addresses
//   0.0.0.0          /0   everything (default)
//
// Lookup: longest prefix match
//
//   table                        daddr 10.0.2.2   daddr 10.0.2.9   daddr 10.5.5.5
//   10.0.0.0/8    dev eth1       match            match            match  <- wins
//   10.0.2.0/24   dev eth0       match            match  <- wins   -
//   10.0.2.2/32   dev eth2       match  <- wins   -                -
//
//   A route matches when (daddr & mask) == dst. Of all matching
//   routes the one with the longest prefix wins.
//   On equal prefix length the route added first wins.

const std = @import("std");
const krn = @import("../../main.zig");
const socket = @import("../socket.zig");
const uif = @import("../if.zig");

pub const RTF_UP        : u32 = 0x0001;
pub const RTF_GATEWAY   : u32 = 0x0002;
pub const RTF_HOST      : u32 = 0x0004;
pub const RTF_REJECT    : u32 = 0x0200;
pub const RTF_BROADCAST : u32 = 0x4000_0000;
pub const RTF_LOCAL     : u32 = 0x8000_0000;

/// include/uapi/linux/route.h comes from userspace
pub const RtEntry = extern struct {
    pad1:       u32,
    dst:        socket.sockaddr,
    gateway:    socket.sockaddr,
    genmask:    socket.sockaddr,
    flags:      u16,
    pad2:       i16,
    pad3:       u32,
    pad4:       usize,
    metric:     i16,
    dev:        ?[*:0]const u8,
    mtu:        u32,
    window:     u32,
    irtt:       u16,
};

pub const Route = struct {
    list:       krn.list.ListHead,
    dst:        u32,
    mask:       u32,
    gateway:    u32,
    flags:      u32,
    dev:        *krn.net.dev.NetDevice,

    fn prefixLen(self: *const Route) u32 {
        return @popCount(self.mask);
    }
};

pub var routes: ?*Route = null;
pub var routes_lock = krn.Mutex.init();

fn bestMatch(
    daddr: u32,
    dev: ?*krn.net.dev.NetDevice,
    connected_only: bool,
) ?*Route {
    const head = routes orelse
        return null;
    var best: ?*Route = null;
    var it = head.list.iterator();
    while (it.next()) |node| {
        const curr = node.curr.entry(Route, "list");
        if (daddr & curr.mask != curr.dst)
            continue;
        if (dev != null and curr.dev != dev.?)
            continue;
        if (connected_only and curr.flags & RTF_GATEWAY != 0)
            continue;
        if (best) |b| {
            if (curr.prefixLen() <= b.prefixLen())
                continue;
        }
        best = curr;
    }
    return best;
}

pub fn add(
    dev: ?*krn.net.dev.NetDevice,
    dst: u32,
    mask: u32,
    gateway: u32,
    _flags: u32,
) !void {
    if (dst & ~mask != 0)
        return krn.errors.PosixError.EINVAL;
    if (gateway == 0 and dev == null)
        return krn.errors.PosixError.ENODEV;

    const rt = krn.mm.kmalloc(Route) orelse
        return krn.errors.PosixError.ENOMEM;
    errdefer krn.mm.kfree(rt);

    routes_lock.lock();
    defer routes_lock.unlock();

    var out_dev = dev;
    var flags: u32 = RTF_UP | _flags;
    if (gateway != 0) {
        const nh = bestMatch(gateway, dev, true) orelse
            return krn.errors.PosixError.ENETUNREACH;
        out_dev = nh.dev;
        flags |= RTF_GATEWAY;
    }
    if (mask == 0xFFFF_FFFF)
        flags |= RTF_HOST;

    rt.* = .{
        .list = krn.list.ListHead.init(),
        .dst = dst,
        .mask = mask,
        .gateway = gateway,
        .flags = flags,
        .dev = out_dev.?,
    };
    rt.list.setup();

    if (routes) |head| {
        var it = head.list.iterator();
        while (it.next()) |node| {
            const curr = node.curr.entry(Route, "list");
            if (
                curr.dst == dst and
                curr.mask == mask and
                curr.gateway == gateway and
                curr.dev == rt.dev
            )
                return krn.errors.PosixError.EEXIST;
        }
        head.list.addTail(&rt.list);
    } else {
        routes = rt;
    }
}

pub const Hop = struct {
    intf:       *krn.net.dev.NetDevice,
    dev:        *krn.net.dev.NetDevice,
    daddr:      u32,
    local:      bool,
    broadcast:  bool,
};

pub fn lookup(daddr: u32) ?Hop {
    routes_lock.lock();
    defer routes_lock.unlock();

    const rt = bestMatch(daddr, null, false) orelse
        return null;

    const broadcast = rt.flags & RTF_BROADCAST != 0 or daddr == 0xFFFF_FFFF;
    var hop = Hop{
        .intf = rt.dev,
        .dev = rt.dev,
        .daddr = if (rt.flags & RTF_GATEWAY != 0 and !broadcast) rt.gateway else daddr,
        .local = rt.flags & RTF_LOCAL != 0,
        .broadcast = broadcast,
    };
    if (hop.local)
        hop.intf = krn.net.dev.loopback_dev orelse
            return null;
    return hop;
}

pub fn del(
    dev: ?*krn.net.dev.NetDevice,
    dst: u32,
    mask: u32,
    gateway: ?u32,
) bool {
    routes_lock.lock();
    defer routes_lock.unlock();

    const head = routes orelse
        return false;
    var it = head.list.iterator();
    while (it.next()) |node| {
        const curr = node.curr.entry(Route, "list");
        if (curr.dst != dst or curr.mask != mask)
            continue;
        if (dev != null and curr.dev != dev.?)
            continue;
        if (gateway != null and curr.gateway != gateway.?)
            continue;
        if (routes == curr) {
            routes = if (curr.list.isEmpty())
                null
            else
                curr.list.next.?.entry(Route, "list");
        }
        curr.list.del();
        krn.mm.kfree(curr);
        return true;
    }
    return false;
}

fn toInAddr(sa: *const socket.sockaddr) !u32 {
    if (sa.sa_family != socket.AF_INET)
        return krn.errors.PosixError.EAFNOSUPPORT;
    const sin: *align(1) const socket.sockaddr_in = @ptrCast(sa);
    return sin.addr;
}

// https://stackoverflow.com/questions/17401067/c-code-for-valid-netmask
pub fn validMask(mask: u32) bool {
    const host = ~std.mem.bigToNative(u32, mask);
    if (host == 0xFFFF_FFFF)
        return true;
    return host & (host + 1) == 0;
}

fn devFromUser(name: ?[*:0]const u8) !?*krn.net.dev.NetDevice {
    const ptr = name orelse
        return null;
    var buf: [uif.IFNAMSIZ]u8 = @splat(0);
    var len: usize = 0;
    while (ptr[len] != 0) : (len += 1) {
        if (len == uif.IFNAMSIZ - 1)
            return krn.errors.PosixError.EINVAL;
        buf[len] = ptr[len];
    }
    return krn.net.dev.getByName(buf[0..len]) orelse
        krn.errors.PosixError.ENODEV;
}

pub fn ioctl(op: u32, data: usize) !u32 {
    if (data == 0)
        return krn.errors.PosixError.EFAULT;
    if (krn.task.current().uid != 0)
        return krn.errors.PosixError.EPERM;

    const rt: *const RtEntry = @ptrFromInt(data);
    const dst = try toInAddr(&rt.dst);
    const mask: u32 = if (rt.flags & RTF_HOST != 0)
        0xFFFF_FFFF
    else if (rt.genmask.sa_family == 0)
        0
    else
        try toInAddr(&rt.genmask);
    if (!validMask(mask) or dst & ~mask != 0)
        return krn.errors.PosixError.EINVAL;

    var gateway: ?u32 = null;
    if (rt.flags & RTF_GATEWAY != 0) {
        gateway = try toInAddr(&rt.gateway);
        if (gateway.? == 0)
            return krn.errors.PosixError.EINVAL;
    }
    const dev = try devFromUser(rt.dev);

    switch (op) {
        uif.SIOCADDRT => try add(dev, dst, mask, gateway orelse 0, 0),
        uif.SIOCDELRT => if (!del(dev, dst, mask, gateway))
            return krn.errors.PosixError.ESRCH,
        else => return krn.errors.PosixError.EINVAL,
    }
    return 0;
}
