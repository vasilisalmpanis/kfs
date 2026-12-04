const std = @import("std");
const krn = @import("../../main.zig");

const ARPHRD_ETHER      : u16 = 1; // Ethernet 10Mbps
const ARPHRD_IEEE802    : u16 = 6; // IEEE 802.2 Ethernet/TR/TB

const ArpPacket = extern struct {
    htype: u16, // Ethernet = 1
    ptype: u16, // IPv4 = 0x0800
    hlen: u8,     // MAC address length = 6
    plen: u8,     // IPv4 address length = 4
    oper: u16,  // Request = 1, reply = 2
};

const ArpExtension = extern struct {
    sha: [6]u8,   // Sender hardware address
    spa: [4]u8,   // Sender protocol address
    tha: [6]u8,   // Target hardware address
    tpa: [4]u8,   // Target protocol address
};

const ARP_REQUEST   : u16 = 1;
const ARP_REPLY     : u16 = 2;

fn sendRequest(
    dev: *krn.net.dev.NetDevice,
    sender_ip: [4]u8,
    target_ip: [4]u8,
) !void {
    const netbuf = krn.net.Netbuf.new(
        dev,
        krn.net.ETH_HEADER_LEN + @sizeOf(ArpPacket) + @sizeOf(ArpExtension)
    ) orelse
        return krn.errors.PosixError.ENOMEM;
    defer netbuf.release();

    const eth_h = netbuf.getPtr(krn.net.EthernetHeader);
    eth_h.dest_mac = dev.broadcast;
    eth_h.src_mac = dev.dev_addr;
    eth_h.eth_type = std.mem.nativeToBig(u16, krn.net.ETH_P_ARP);
    try netbuf.pull(krn.net.ETH_HEADER_LEN);

    const arp_pkt = netbuf.getPtr(ArpPacket);
    arp_pkt.htype = std.mem.nativeToBig(u16, ARPHRD_ETHER);
    arp_pkt.ptype = std.mem.nativeToBig(u16, krn.net.ETH_P_IP);
    arp_pkt.hlen = krn.net.ETH_ADDR_LEN;
    arp_pkt.plen = 4;
    arp_pkt.oper = std.mem.nativeToBig(u16, ARP_REQUEST);
    try netbuf.pull(@sizeOf(ArpPacket));

    const arp_ext = netbuf.getPtr(ArpExtension);
    arp_ext.sha = dev.dev_addr;
    arp_ext.spa = sender_ip;
    arp_ext.tha = @splat(0);
    arp_ext.tpa = target_ip;

    try dev.ops.xmit(netbuf);
}

fn setEthernetHeader(netbuf: *krn.net.Netbuf, mac_addr: [6]u8) !void {
    try netbuf.push(krn.net.ETH_HEADER_LEN);
    const eth_h = netbuf.getPtr(krn.net.EthernetHeader);
    eth_h.dest_mac = mac_addr;
    eth_h.src_mac = netbuf.dev.dev_addr;
    eth_h.eth_type = std.mem.nativeToBig(u16, krn.net.ETH_P_IP);
}

/// Sends the IP packet at netbuf.pos to target. If target is not
/// resolved yet an ARP request is sent and the packet is queued
/// on the neighbor to be sent when the reply arrives.
pub fn output(netbuf: *krn.net.Netbuf, target: [4]u8) !bool {
    const dev = netbuf.dev;
    var mac_addr: [6]u8 = @splat(0);
    if (netbuf.dev.flags & (krn.net.intf.IFF_LOOPBACK | krn.net.intf.IFF_NOARP) == 0) {
        const neigh = lookup(dev, target) orelse {
            const new_neigh = try put(netbuf.dev, target, @splat(0), .NEW);
            const ip_h = netbuf.getPtr(krn.net.ipv4.ip.IpHeader);
            new_neigh.enqueue(netbuf);
            try sendRequest(dev, @bitCast(ip_h.saddr), target);
            new_neigh.state = .PENDING;
            return false;
        };
        if (neigh.state != .VALID) {
            neigh.enqueue(netbuf);
            return false;
        }
        mac_addr = neigh.mac_addr;
    }
    try setEthernetHeader(netbuf, mac_addr);
    try dev.ops.xmit(netbuf);
    return true;
}

pub fn reply(
    req: *krn.net.Netbuf,
    arp_packet: *ArpPacket,
    arp_data: *ArpExtension
) !bool {
    const ip_to_check = arp_data.tpa;
    _ = req.dev.lookupIP(ip_to_check) orelse
        return false;

    arp_packet.oper = std.mem.nativeToBig(u16, ARP_REPLY);
    arp_data.tha = arp_data.sha;
    arp_data.sha = req.dev.dev_addr;
    arp_data.tpa = arp_data.spa;
    arp_data.spa = ip_to_check;
    return true;
}

pub fn arpReceive(netbuf: *krn.net.Netbuf) !bool {
    const arp_pkt: *ArpPacket = @ptrCast(
        @alignCast(&netbuf.data[netbuf.pos])
    );
    var arp_ext: *ArpExtension = undefined;
    var source_ip: [4]u8 = @splat(0);
    var target_ip: [4]u8 = @splat(0);
    var source_ha: [6]u8 = @splat(0);
    var target_ha: [6]u8 = @splat(0);
    try netbuf.pull(@sizeOf(ArpPacket));

    if (arp_pkt.hlen != netbuf.dev.addr_len or arp_pkt.plen != 4)
        return false;

    switch (
        std.mem.bigToNative(u16, arp_pkt.htype)
    ) {
        ARPHRD_ETHER => {},
        ARPHRD_IEEE802 => @panic("Not implemented, please handle"),
        else => return false
    }

    switch (
        std.mem.bigToNative(u16, arp_pkt.ptype)
    ) {
        krn.net.ETH_P_IP => {},
        else => {
            krn.logger.WARN("Received weird protocol type", .{});
            return false;
        }
    }

    arp_ext = @ptrCast(
        @alignCast(&netbuf.data[netbuf.pos])
    );
    try netbuf.pull(@sizeOf(ArpExtension));
    source_ip = arp_ext.spa;
    target_ip = arp_ext.tpa;
    source_ha = arp_ext.sha;
    target_ha = arp_ext.tha;

    if (source_ha[0] & 1 != 0 or std.mem.allEqual(u8, &source_ha, 0))
        return false;

    if (!update(netbuf.dev, source_ip, source_ha))
        _ = try put(netbuf.dev, source_ip, source_ha, .VALID);

    return switch (
        std.mem.bigToNative(u16, arp_pkt.oper)
    ) {
        ARP_REQUEST => try reply(netbuf, arp_pkt, arp_ext),
        ARP_REPLY   => false,
        else        => false
    };
}

var lock = krn.Spinlock.init();

const NeighState = enum(u8) {
    NEW,
    VALID,
    PENDING,
};

pub const Neighbor = struct {
    state: NeighState = .NEW,
    mac_addr: [6]u8 = @splat(0),
    queue: ?*krn.net.Netbuf = null,
    lock:  krn.Mutex = krn.Mutex.init(),

    pub fn enqueue(self: *Neighbor, packet: *krn.net.Netbuf) void {
        self.lock.lock();
        defer self.lock.unlock();

        if (self.queue) |head| {
            head.lst.addTail(&packet.lst);
        } else {
            self.queue = packet;
        }
    }

    pub fn dequeue(self: *Neighbor) ?*krn.net.Netbuf {
        self.lock.lock();
        defer self.lock.unlock();

        if (self.queue) |head| {
            if (head.lst.isEmpty()) {
                self.queue = null;
            } else {
                self.queue = head.lst.next.?.entry(
                    krn.net.Netbuf,
                    comptime "lst"
                );
            }
            head.lst.del();
            return head;
        }
        return null;
    }
};

const HashKey = struct {
    intf: *krn.net.dev.NetDevice,
    target_ip: [4]u8,
};
var arp_table: std.AutoHashMap(HashKey, *Neighbor) = undefined;

pub fn lookup(dev: *krn.net.dev.NetDevice, ip: [4]u8) ?*Neighbor {
    lock.lock();
    defer lock.unlock();
    return lookupLocked(dev, ip);
}

fn lookupLocked(dev: *krn.net.dev.NetDevice, ip: [4]u8) ?*Neighbor {
    const key = HashKey{
        .intf = dev,
        .target_ip = ip,
    };
    return arp_table.get(key);
}

pub fn update(
    dev: *krn.net.dev.NetDevice,
    ip: [4]u8,
    mac: [6]u8
) bool {
    lock.lock();
    const key = HashKey{
        .intf = dev,
        .target_ip = ip,
    };
    const neigh = arp_table.get(key) orelse {
        lock.unlock();
        return false;
    };
    neigh.mac_addr = mac;
    neigh.state = .VALID;
    lock.unlock();
    while (neigh.dequeue()) |netbuf| {
        setEthernetHeader(netbuf, neigh.mac_addr) catch {
            netbuf.release();
            continue;
        };
        netbuf.dev.ops.xmit(netbuf) catch {};
        netbuf.release();
    }
    return true;
}

pub fn put(
    dev: *krn.net.dev.NetDevice,
    ip: [4]u8,
    mac: [6]u8,
    state: NeighState,
) !*Neighbor {
    lock.lock();
    defer lock.unlock();

    if (lookupLocked(dev, ip)) |neigh| {
        neigh.mac_addr = mac;
        neigh.state = state;
        return neigh;
    }

    const neigh: *Neighbor = krn.mm.kmalloc(Neighbor) orelse return
        krn.errors.PosixError.ENOMEM;
    errdefer krn.mm.kfree(neigh);

    neigh.* = Neighbor{};
    neigh.mac_addr = mac;
    neigh.state = state;
    neigh.queue = null;

    const key = HashKey{
        .intf = dev,
        .target_ip = ip,
    };
    arp_table.put(key, neigh) catch {
        return krn.errors.PosixError.ENOMEM;
    };
    return neigh;
}

pub fn remove(dev: *krn.net.dev.NetDevice, ip: [4]u8) bool {
    lock.lock();
    defer lock.unlock();
    const key = HashKey{
        .intf = dev,
        .target_ip = ip,
    };
    const KV = arp_table.fetchRemove(key) orelse false;
    const neigh = KV.value;

    neigh.lock.lock();
    if (neigh.queue) |_head| {
        var head = &_head.lst;
        while (!head.isEmpty()) {
            const netbuf = head.entry(
                krn.net.Netbuf,
                "lst"
            );
            head = netbuf.lst.next.?;
            netbuf.lst.del();
            netbuf.release();
        }
        const netbuf = head.entry(
            krn.net.Netbuf,
            "lst"
        );
        netbuf.release();
    }
    neigh.lock.unlock();
    krn.mm.kfree(neigh);
}

pub fn init() void {
    arp_table = std.AutoHashMap(HashKey, *Neighbor).init(
        krn.mm.kernel_allocator.allocator()
    );
}
