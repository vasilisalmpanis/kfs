const atomic = @import("std").atomic;
const tsk = @import("./task.zig");
const std = @import("std");
const arch = @import("arch");
const sched = @import("./scheduler.zig");
const dbg = @import("debug");

pub const Spinlock = struct {
    locked: atomic.Value(bool) = atomic.Value(bool).init(false),

    pub fn init() Spinlock {
        return Spinlock{};
    }

    // Takes the lock.
    // Can be used in atomic context.
    pub fn lock(self: *Spinlock) void {
        sched.preemtionDisable();
        while (self.locked.swap(true, .acquire)) {
            sched.preemtionEnable();
            std.atomic.spinLoopHint();
            sched.preemtionDisable();
        }
    }

    // Releases the lock.
    // Can be used in atomic context.
    pub fn unlock(self: *Spinlock) void {
        self.locked.store(false, .release);
        sched.preemtionEnable();
    }

    // Disables interrupts before taking the lock
    // Can be take in process context.
    pub fn lock_irq_disable(self: *Spinlock) bool {
        const lock_state = arch.cpu.areIntEnabled();

        while (true) {
            if (lock_state)
                arch.cpu.disableInterrupts();
            if (!self.locked.swap(true, .acquire))
                return lock_state;
            if (lock_state)
                arch.cpu.enableInterrupts();

            // We need to spin with interrupts enabled,
            // else we are stuck here - one pause command
            // with interrupts enabled is not enought no
            // get IPI interrupt without KVM
            while (self.locked.load(.monotonic))
                std.atomic.spinLoopHint();
        }
        return lock_state;
    }

    // Takes the lock and disables timers on the current
    // CPU. This can be used for routines that need to allocate
    // things inside the critical section, and the timer uses
    // the same lock.
    pub fn lock_timers_disable(self: *Spinlock) void {
        sched.timersDisable();
        sched.preemtionDisable();
        while (self.locked.swap(true, .acquire)) {
            sched.preemtionEnable();
            sched.timersEnable();
            std.atomic.spinLoopHint();
            sched.timersDisable();
            sched.preemtionDisable();
        }
    }

    pub fn unlock_timers_enable(self: *Spinlock) void {
        self.unlock();
        sched.timersEnable();
    }

    // Enables interrupts after releasing the lock
    // Can be take in process context.
    pub fn unlock_irq_enable(self: *Spinlock, lock_state: bool) void {
        self.locked.store(false, .release);
        if (lock_state)
            arch.cpu.enableInterrupts();
    }

    pub inline fn isLocked(self: *Spinlock) bool {
        return self.locked.load(.monotonic);
    }
};
