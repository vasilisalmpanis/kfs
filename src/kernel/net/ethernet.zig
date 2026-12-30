const krn = @import("../main.zig");
const std = @import("std");

pub const ETH_ADDR_LEN = 6;
pub const ETH_HEADER_LEN = 14;
pub const ETH_MIN_PAYLOAD_LEN = 46;

pub const ETH_P_ALL: u16 	= 0x0003;	// Every packet
pub const ETH_P_LOOP: u16 	= 0x0060;	// Ethernet Loopback packet
pub const ETH_P_IP: u16 	= 0x0800;	// Internet Protocol packet
pub const ETH_P_ARP: u16 	= 0x0806;	// Address Resolution packet

pub const EthernetHeader = extern struct {
    dest_mac: [ETH_ADDR_LEN]u8,
    src_mac: [ETH_ADDR_LEN]u8,
    eth_type: u16,

    pub fn setHeader(
        self: *EthernetHeader,
        src: [ETH_ADDR_LEN]u8,
        dst: [ETH_ADDR_LEN]u8,
        eth_type: u16,
    ) void {
        self.src_mac = src;
        self.dest_mac = dst;
        self.eth_type = std.mem.nativeToBig(u16, eth_type);
    }
};

pub fn receive(netbuf: *krn.net.Netbuf) !void {
    const eth_header = netbuf.getEthernetHeader() catch |err| {
        netbuf.release();
        return err;
    };
    krn.net.packet.deliver(netbuf, eth_header.eth_type);
    // We don't operate in promiscuous mode so the NIC
    // is supposed to filter out packets other than broadcast
    // or with dst hardware address other than the NIC's

    netbuf.pull(@sizeOf(krn.net.ethernet.EthernetHeader)) catch |err| {
        netbuf.release();
        return err;
    };


    switch (std.mem.bigToNative(u16, eth_header.eth_type)) {
        krn.net.ethernet.ETH_P_ARP   => krn.net.arp.receive(netbuf) catch {},
        krn.net.ethernet.ETH_P_IP    => krn.net.ipv4.ip.receive(netbuf) catch {},
        else                => {
            krn.logger.WARN(
                "Not supported eth_type: {d}!",
                .{eth_header.eth_type}
            );
            netbuf.release();
        },
    }
}

pub fn loopback(pkt: *krn.net.Netbuf, eth_type: u16) void {
    pkt.push(ETH_HEADER_LEN) catch {
        pkt.release();
        return;
    };
    const eth_header = pkt.getPtr(EthernetHeader) catch {
        pkt.release();
        return;
    };
    eth_header.setHeader(pkt.dev.dev_addr, pkt.dev.broadcast, eth_type);
    pkt.pos = 0;
    krn.net.netbuf.enqueue(pkt);
}

pub fn output(pkt: *krn.net.Netbuf, dst: [ETH_ADDR_LEN]u8, eth_type: u16) !void {
    pkt.push(ETH_HEADER_LEN) catch |err| {
        pkt.release();
        return err;
    };
    const eth_header = pkt.getPtr(EthernetHeader) catch |err| {
        pkt.release();
        return err;
    };
    eth_header.setHeader(pkt.dev.dev_addr, dst, eth_type);
    pkt.dev.ops.xmit(pkt) catch |err| {
        krn.logger.WARN("Failed to xmit: {t}", .{err});
    };
}
