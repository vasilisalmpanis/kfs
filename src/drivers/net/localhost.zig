const drv = @import("../main.zig");
const pci = drv.pci;
const kernel = @import("kernel");
const arch = @import("arch");
const std = @import("std");

fn localhost_up(net_dev: *kernel.net.dev.NetDevice) !void {
    _ = net_dev;
}

fn localhost_xmit(packet: *kernel.net.Netbuf) !void {
    if (packet.dev.flags & kernel.net.intf.IFF_UP == 0)
        return;
    const new_pkt = packet.clone() orelse
        return kernel.errors.PosixError.ENOMEM;
    new_pkt.pos = 0;
    kernel.net.netbuf.enqueue(new_pkt);
}

fn localhost_change_mtu(self: *kernel.net.dev.NetDevice, mtu: i32) !void {
    self.mtu = @intCast(mtu);
}

const localhost_ops = kernel.net.dev.NetDeviceOps{
    .up         = localhost_up,
    .xmit       = localhost_xmit,
    .change_mtu = localhost_change_mtu,
};

pub var dev: ?*kernel.net.dev.NetDevice = null;

pub fn init() void {
    dev = kernel.net.dev.NetDevice.new(
        "lo",
        @splat(0),
        &localhost_ops
    );
    if (dev) |_dev| {
        _dev.flags = kernel.net.intf.IFF_LOOPBACK | kernel.net.intf.IFF_NOARP;

        kernel.net.dev.register(_dev) catch {
            kernel.mm.kfree(_dev);
            dev = null;
            kernel.logger.WARN("Loopback device could not be registered\n", .{});
            return;
        };

        kernel.net.ipv4.dev.setAddr(
            _dev,
            null,
            "lo",
            .{127, 0, 0, 1},
            .{255, 0, 0, 0},
        ) catch {
            kernel.net.dev.unregister(_dev);
            kernel.mm.kfree(_dev);
            dev = null;
            kernel.logger.WARN("Loopback ipv4 address could not be allocated\n", .{});
            return;
        };
        kernel.net.dev.loopback_dev = _dev;
    }
}
