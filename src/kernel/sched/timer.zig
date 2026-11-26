const arch = @import("arch");
const kernel = @import("../main.zig");

pub const Timer = struct {
    node:       kernel.list.ListHead = kernel.list.ListHead.init(),
    expires:    u32 = 0,
    func:       *const fn (*Timer) void,

    pub fn init(func: *const fn (*Timer) void) Timer {
        return .{ .func = func };
    }
};

// Pending timers of one CPU, sorted by expires
const TimerBase = struct {
    lock:       kernel.Spinlock = kernel.Spinlock.init(),
    head:       ?*Timer = null,
};

const bases = arch.smp.PerCpu(TimerBase, .{}, opaque {});
