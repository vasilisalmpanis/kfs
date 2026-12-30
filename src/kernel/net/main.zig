const kernel = @import("../main.zig");
const std = @import("std");
const drivers = @import("drivers");

pub const ethernet = @import("./ethernet.zig");
pub const ipv4 = @import("./ipv4/main.zig");
pub const arp = @import("./arp.zig");
pub const unix = @import("./unix/af_unix.zig");
pub const packet = @import("./packet/af_packet.zig");
pub const intf = @import("./if.zig");
pub const dev = @import("./core/dev.zig");
pub const netbuf = @import("./netbuf.zig");
pub const Netbuf = netbuf.Netbuf;

pub fn init() void {
    ipv4.init();
    unix.init();
    packet.init();
    arp.init();
    netbuf.init() catch |err| {
        kernel.logger.ERROR("netbuf cannot be initialized: {t}", .{err});
    };
}
