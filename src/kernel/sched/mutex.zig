const atomic = @import("std").atomic;
const tsk = @import("./task.zig");
const wq = @import("../utils/waitqueue.zig");

pub const Mutex = struct {
    locked: atomic.Value(bool) = atomic.Value(bool).init(false),
    owner: ?*tsk.Task = null,
    wq: wq.WaitQueueHead = wq.WaitQueueHead.init(),

    pub fn init() Mutex {
        return Mutex{};
    }

    pub fn trylock(self: *Mutex) bool {
        if (self.locked.swap(true, .acquire))
            return false;
        self.owner = tsk.current();
        return true;
    }

    pub fn lock(self: *Mutex) void {
        if (self.trylock())
            return;
        const current = tsk.current();
        if (self.owner == current)
            @panic("Mutex: recursive lock");

        var node = wq.WaitQueueNode.init(current);
        while (true) {
            self.wq.addToQueue(&node);
            if (self.trylock())
                break;
            self.wq.waitIfInQueue(&node, false, 0);
        }
        self.wq.removeNode(&node);
        if (current.state == .UNINTERRUPTIBLE_SLEEP)
            current.state = .RUNNING;
    }

    pub fn unlock(self: *Mutex) void {
        self.owner = null;
        self.locked.store(false, .release);
        self.wq.wakeUpOne();
    }

    pub fn isLocked(self: *Mutex) bool {
        return self.locked.load(.monotonic);
    }
};
