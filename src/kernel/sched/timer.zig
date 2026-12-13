const arch = @import("arch");
const kernel = @import("../main.zig");
const drivers = @import("drivers");
const std = @import("std");

pub const Timer = struct {
    node:       kernel.list.ListHead = kernel.list.ListHead.init(),
    expires:    u32 = 0,
    cpu:        ?u32 = null,
    func:       *const fn (*Timer) void,

    pub fn init(func: *const fn (*Timer) void) Timer {
        return .{ .func = func };
    }

    pub fn setup(self: *Timer) void {
        self.node.setup();
    }

    pub fn isPending(self: *const Timer) bool {
        return self.node.next != null;
    }
};

// Pending timers of one CPU, sorted by expires
const TimerBase = struct {
    lock:       kernel.Spinlock = kernel.Spinlock.init(),
    head:       ?*Timer = null,
    running:    ?*Timer = null,
    in_callback: bool = false,
};

const bases = arch.smp.PerCpu(TimerBase, .{}, opaque {});

pub fn timeAfterEq(a: u32, b: u32) bool {
    return @as(i32, @bitCast(a -% b)) >= 0;
}

fn baseOf(t: *Timer) *TimerBase {
    return bases.ptrOn(t.cpu.?);
}

fn unlink(base: *TimerBase, t: *Timer) void {
    if (base.head == t) {
        base.head = if (t.node.isEmpty())
            null
        else
            t.node.next.?.entry(Timer, "node");
    }
    t.node.del();
}

fn insert(base: *TimerBase, t: *Timer) void {
    const head = base.head orelse {
        t.node.setup();
        base.head = t;
        return;
    };
    var it = head.node.iterator();
    while (it.next()) |n| {
        const curr = n.curr.entry(Timer, "node");
        if (timeAfterEq(t.expires, curr.expires))
            continue;
        curr.node.addTail(&t.node);
        if (curr == head)
            base.head = t;
        return;
    }
    head.node.addTail(&t.node);
}

/// Arms the timer and rearms it if it was already
/// pending.
pub fn add(t: *Timer, expires: u32) void {
    if (t.cpu == null)
        t.cpu = arch.smp.logical_id.get();
    const base = baseOf(t);
    const state = base.lock.lock_irq_disable();
    defer base.lock.unlock_irq_enable(state);

    if (t.isPending())
        unlink(base, t);
    t.expires = expires;
    t.setup();
    insert(base, t);
}

pub fn addTimespec(t: *Timer, timespec: *kernel.time.kernel_timespec) void {
    const now = @atomicLoad(u32, &kernel.jiffies.jiffies, .monotonic);
    const secs: u32 = @intCast(timespec.tv_sec);
    const nsecs: u32 = @intCast(timespec.tv_nsec);
    const ticks: u32 = nsecs / drivers.pit.ns_in_one_tick;
    const expires: u32 = now +| (secs *| drivers.pit.HZ) +| ticks;
    add(t, expires);
}

/// Returns true if the timer was pending.
pub fn del(t: *Timer) bool {
    if (t.cpu == null)
        return false;
    const base = baseOf(t);
    const state = base.lock.lock_irq_disable();
    defer base.lock.unlock_irq_enable(state);

    if (!t.isPending())
        return false;
    unlink(base, t);
    return true;
}

pub fn delSync(t: *Timer) bool {
    if (t.cpu == null)
        return false;
    const base = baseOf(t);
    var state = base.lock.lock_irq_disable();
    while (base.running == t) {
        base.lock.unlock_irq_enable(state);
        while (@atomicLoad(?*Timer, &base.running, .monotonic) == t)
            std.atomic.spinLoopHint();
        state = base.lock.lock_irq_disable();
    }
    defer base.lock.unlock_irq_enable(state);
    if (!t.isPending())
        return false;
    unlink(base, t);
    return true;
}

// Volatile: read by a nested tick on this CPU and sti/cli
// are not compiler barriers.
inline fn inCallbackPtr() *volatile bool {
    return &bases.ptr().in_callback;
}

pub inline fn inCallback() bool {
    return inCallbackPtr().*;
}

// Runs expired timers with interrupts enabled, from the
// tail of the timer interrupt (softirq-like), so a callback
// spinning on a lock can still service IPIs.
pub fn runFromIrq() void {
    const flag = inCallbackPtr();
    if (flag.*)
        return;
    flag.* = true;
    arch.cpu.enableInterrupts();
    run();
    arch.cpu.disableInterrupts();
    flag.* = false;
}

fn run() void {
    if (!kernel.sched.areTimersEnabled())
        return;
    const base = bases.ptr();
    var state = base.lock.lock_irq_disable();
    while (base.head) |t| {
        const now = @atomicLoad(u32, &kernel.jiffies.jiffies, .monotonic);
        if (!timeAfterEq(now, t.expires))
            break;
        unlink(base, t);
        base.running = t;
        base.lock.unlock_irq_enable(state);
        t.func(t);
        state = base.lock.lock_irq_disable();
    }
    base.running = null;
    base.lock.unlock_irq_enable(state);
}
