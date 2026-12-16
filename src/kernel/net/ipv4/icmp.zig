const std = @import("std");
const krn = @import("../../main.zig");
const ip = @import("ip.zig");

pub const ICMP_ECHOREPLY:       u8 = 0;	    // Echo Reply
pub const ICMP_DEST_UNREACH:    u8 = 3;	    // Destination Unreachable
pub const ICMP_SOURCE_QUENCH:   u8 = 4;	    // Source Quench
pub const ICMP_REDIRECT:        u8 = 5;	    // Redirect (change route)
pub const ICMP_ECHO:            u8 = 8;	    // Echo Request
pub const ICMP_TIME_EXCEEDED:   u8 = 11;	// Time Exceeded
pub const ICMP_PARAMETERPROB:   u8 = 12;	// Parameter Problem
pub const ICMP_TIMESTAMP:       u8 = 13;	// Timestamp Request
pub const ICMP_TIMESTAMPREPLY:  u8 = 14;	// Timestamp Reply
pub const ICMP_INFO_REQUEST:    u8 = 15;	// Information Request
pub const ICMP_INFO_REPLY:      u8 = 16;	// Information Reply
pub const ICMP_ADDRESS:         u8 = 17;	// Address Mask Request
pub const ICMP_ADDRESSREPLY:    u8 = 18;	// Address Mask Reply

pub const IcmpEchoHeader = extern struct {
    message_type:   u8 = 0,
    code:           u8 = 0,
    check:          u16 = 0,
    identifier:     u16 = 0,
    sequence:       u16 = 0,

    pub fn checksum(self: *const IcmpEchoHeader, message_len: usize) u16 {
        const bytes: [*]const u8 = @ptrCast(self);
        const message = bytes[0..message_len];
        var sum: u32 = 0;
        var i: usize = 0;
        while (i + 1 < message.len) {
            defer i += 2;
            sum += (@as(u32, message[i]) << 8) | @as(u32, message[i + 1]);
        }
        if (i < message.len)
            sum += @as(u32, message[i]) << 8;
        while (sum >> 16 != 0) {
            sum = (sum & 0xffff) + (sum >> 16);
        }
        return @truncate(~sum);
    }

    pub fn handleReply(
        self: *IcmpEchoHeader,
        msg_len: usize,
        pkt: *krn.net.Netbuf
    ) void {
        _ = self;
        _ = msg_len;
        krn.net.ipv4.raw.map(
            krn.net.ipv4.IPPROTO_ICMP,
            @ptrCast(&krn.net.ipv4.raw.raw_input),
            @ptrCast(pkt)
        ) catch |err| {
            krn.logger.WARN("err in icmp handleReply(): {t}", .{err});
        };
        pkt.release();
    }
};

pub fn output(pkt: *krn.net.Netbuf, ip_hdr: *ip.IpHeader) !void {
    const icmp_len = ip_hdr.totalLen() - ip_hdr.headerLen();
    const icmp_h = pkt.getPtr(IcmpEchoHeader) catch {
        pkt.release();
        return;
    };
    if (icmp_h.code != 0) {
        pkt.release();
        return;
    }

    if (icmp_h.checksum(icmp_len) != 0) {
        pkt.release();
        return;
    }

    icmp_h.message_type = ICMP_ECHOREPLY;
    icmp_h.check = 0;
    icmp_h.check = std.mem.nativeToBig(u16, icmp_h.checksum(icmp_len));
    const next_hop = krn.net.ipv4.route.lookup(ip_hdr.saddr) orelse {
        pkt.release();
        return;
    };
    pkt.dev = next_hop.intf;
    try ip.output(
        pkt,
        &next_hop,
        ip_hdr.daddr,
        ip_hdr.saddr,
        ip_hdr.protocol,
        64,
        false,
    );

}

pub fn receive(pkt: *krn.net.Netbuf, ip_hdr: *ip.IpHeader, broadcast: bool) !void {
    const icmp_len = ip_hdr.totalLen() - ip_hdr.headerLen();
    const icmp_h = pkt.getPtr(IcmpEchoHeader) catch {
        pkt.release();
        return;
    };
    switch (icmp_h.message_type) {
        ICMP_ECHO => {
            if (broadcast) {
                const addr = krn.net.ipv4.dev.selectAddr(pkt.dev, ip_hdr.saddr) orelse {
                    pkt.release();
                    return;
                };
                ip_hdr.daddr = @bitCast(addr);
            }
            try output(pkt, ip_hdr);
        },
        else => {
            pkt.pull(@sizeOf(IcmpEchoHeader)) catch |err| {
                pkt.release();
                return err;
            };
            icmp_h.handleReply(icmp_len, pkt);
        },
    }
}
