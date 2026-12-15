const std = @import("std");
const krn = @import("../main.zig");

pub const ARP_PACKET_LEN = 28;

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
        krn.net.ethernet.ETH_HEADER_LEN + @sizeOf(ArpPacket) + @sizeOf(ArpExtension)
    ) orelse
        return krn.errors.PosixError.ENOMEM;
    
    netbuf.pull(krn.net.ethernet.ETH_HEADER_LEN) catch |err| {
        netbuf.release();
        return err;
    };

    const arp_pkt = netbuf.getPtr(ArpPacket) catch |err| {
        netbuf.release();
        return err;
    };
    arp_pkt.htype = std.mem.nativeToBig(u16, ARPHRD_ETHER);
    arp_pkt.ptype = std.mem.nativeToBig(u16, krn.net.ethernet.ETH_P_IP);
    arp_pkt.hlen = krn.net.ethernet.ETH_ADDR_LEN;
    arp_pkt.plen = 4;
    arp_pkt.oper = std.mem.nativeToBig(u16, ARP_REQUEST);
    netbuf.pull(@sizeOf(ArpPacket)) catch |err| {
        netbuf.release();
        return err;
    };

    const arp_ext = netbuf.getPtr(ArpExtension) catch |err| {
        netbuf.release();
        return err;
    };
    arp_ext.sha = dev.dev_addr;
    arp_ext.spa = sender_ip;
    arp_ext.tha = @splat(0);
    arp_ext.tpa = target_ip;

    netbuf.push(@sizeOf(ArpPacket)) catch |err| {
        netbuf.release();
        return err;
    };
    try krn.net.ethernet.output(
        netbuf,
        dev.broadcast,
        krn.net.ethernet.ETH_P_ARP
    );
}

/// Sends the IP packet at netbuf.pos to hop.daddr. If it is not
/// resolved yet an ARP request is sent and the packet is queued
/// on the neighbor to be sent when the reply arrives.
/// Broadcasts go to the device broadcast address without ARP.
pub fn output(netbuf: *krn.net.Netbuf, hop: *const krn.net.ipv4.route.Hop) !void {
    const dev = netbuf.dev;
    const target: [4]u8 = @bitCast(hop.daddr);
    var mac_addr: [6]u8 = @splat(0);
    if (hop.broadcast) {
        mac_addr = dev.broadcast;
    } else if (dev.flags & (krn.net.intf.IFF_LOOPBACK | krn.net.intf.IFF_NOARP) == 0) {
        const neigh = lookup(dev, target) orelse {
            const new_neigh = put(
                netbuf.dev,
                target,
                @splat(0),
                .NEW
            ) catch |err| {
                netbuf.release();
                return err;
            };
            const ip_h = netbuf.getPtr(krn.net.ipv4.ip.IpHeader) catch |err| {
                netbuf.release();
                return err;
            };
            // netbuf may be sent and freed as soon as it is queued
            const saddr = ip_h.saddr;
            new_neigh.enqueue(netbuf);
            try sendRequest(dev, @bitCast(saddr), target);
            new_neigh.state = .PENDING;
            return;
        };
        if (neigh.state != .VALID) {
            neigh.enqueue(netbuf);
            return;
        }
        mac_addr = neigh.mac_addr;
    }
    try krn.net.ethernet.output(
        netbuf,
        mac_addr,
        krn.net.ethernet.ETH_P_IP
    );
}

pub fn reply(
    req: *krn.net.Netbuf,
    arp_packet: *ArpPacket,
    arp_data: *ArpExtension
) !void {
    const ip_to_check = arp_data.tpa;
    _ = req.dev.lookupIP(ip_to_check) orelse {
        req.release();
        return;
    };

    arp_packet.oper = std.mem.nativeToBig(u16, ARP_REPLY);
    arp_data.tha = arp_data.sha;
    arp_data.sha = req.dev.dev_addr;
    arp_data.tpa = arp_data.spa;
    arp_data.spa = ip_to_check;
    req.push(ARP_PACKET_LEN) catch |err| {
        req.release();
        return err;
    };
    try krn.net.ethernet.output(
        req,
        arp_data.tha,
        krn.net.ethernet.ETH_P_ARP
    );
}

pub fn receive(netbuf: *krn.net.Netbuf) !void {
    const arp_pkt: *ArpPacket = @ptrCast(
        @alignCast(&netbuf.data[netbuf.pos])
    );
    var arp_ext: *ArpExtension = undefined;
    var source_ip: [4]u8 = @splat(0);
    var target_ip: [4]u8 = @splat(0);
    var source_ha: [6]u8 = @splat(0);
    var target_ha: [6]u8 = @splat(0);
    netbuf.pull(@sizeOf(ArpPacket)) catch |err| {
        netbuf.release();
        return err;
    };

    if (arp_pkt.hlen != netbuf.dev.addr_len or arp_pkt.plen != 4) {
        netbuf.release();
        return;
    }

    switch (
        std.mem.bigToNative(u16, arp_pkt.htype)
    ) {
        ARPHRD_ETHER => {},
        ARPHRD_IEEE802 => @panic("Not implemented, please handle"),
        else => {
            netbuf.release();
            return ;
        }
    }

    switch (
        std.mem.bigToNative(u16, arp_pkt.ptype)
    ) {
        krn.net.ethernet.ETH_P_IP => {},
        else => {
            krn.logger.WARN("Received weird protocol type", .{});
            netbuf.release();
            return;
        }
    }

    arp_ext = @ptrCast(
        @alignCast(&netbuf.data[netbuf.pos])
    );
    netbuf.pull(@sizeOf(ArpExtension)) catch |err| {
        netbuf.release();
        return err;
    };
    source_ip = arp_ext.spa;
    target_ip = arp_ext.tpa;
    source_ha = arp_ext.sha;
    target_ha = arp_ext.tha;

    if (source_ha[0] & 1 != 0 or std.mem.allEqual(u8, &source_ha, 0)) {
        netbuf.release();
        return;
    }

    if (!update(netbuf.dev, source_ip, source_ha)) {
        _ = put(netbuf.dev, source_ip, source_ha, .VALID) catch |err| {
            netbuf.release();
            return err;
        };
    }

    switch (
        std.mem.bigToNative(u16, arp_pkt.oper)
    ) {
        ARP_REQUEST => try reply(netbuf, arp_pkt, arp_ext),
        ARP_REPLY   => netbuf.release(),
        else        => netbuf.release(),
    }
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
        krn.net.ethernet.output(
            netbuf,
            neigh.mac_addr,
            krn.net.ethernet.ETH_P_IP
        ) catch {};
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
