const kernel = @import("../main.zig");
const timer = @import("./timer.zig");

const PosixTimer = struct {
    timer:  timer.Timer,
    td:     *ThreadData,
    lst:    kernel.list.ListHead,

    pub fn fire(t: *timer.Timer) void {
        const hrtimer: *PosixTimer = @fieldParentPtr("timer", t);
        hrtimer.td.pending.setSignal(.SIGALRM);
    }

    pub fn new(td: *ThreadData) ?*PosixTimer {
        const new_timer = kernel.mm.kmalloc(PosixTimer) orelse
            return null;
        new_timer.td = td;
        new_timer.lst.setup();
        new_timer.timer = timer.Timer.init(&PosixTimer.fire);
        return new_timer;
    }
};

pub const ThreadData = struct {
    nr_threads:         usize = 0,
    threads:            kernel.list.ListHead,
    ref:                kernel.RefCount,
    lock:               kernel.Spinlock,
    pending:            kernel.signals.SigPending,
    group_exit:         bool = false,
    group_exit_code:    i32 = 0,
    posix_timers:       ?*PosixTimer = null,
    real_timer:         ?*PosixTimer = null,
    rlim:               [kernel.limit.RLIM_NLIMITS]kernel.limit.Rlimit,

    fn setup(self: *ThreadData) void {
        self.nr_threads = 0;
        self.threads.setup();
        self.ref = kernel.RefCount.init();
        self.ref.get();
        self.ref.dropFn = delete;
        self.lock = kernel.Spinlock.init();
        self.pending = kernel.signals.SigPending.init();
        self.group_exit = false;
        self.group_exit_code = 0;
        self.posix_timers = null;
        self.real_timer = null;
        self.rlim = kernel.limit.default_rlimits;
    }

    fn delete(ref: *kernel.RefCount) void {
        const data: *ThreadData = @fieldParentPtr("ref", ref);
        data.freeTimers();
        kernel.mm.kfree(data);
    }

    pub fn new() ?*ThreadData {
        if (kernel.mm.kmalloc(ThreadData)) |data| {
            data.setup();
            return data;
        }
        return null;
    }

    pub fn addNode(self: *ThreadData, task: *kernel.task.Task) void {
        const lock_state = self.lock.lock_irq_disable();
        self.threads.addTail(&task.thread_node);
        self.nr_threads += 1;
        self.lock.unlock_irq_enable(lock_state);
    }

    pub fn findThread(self: *ThreadData, tid: u32) ?*kernel.task.Task {
        const lock_state = self.lock.lock_irq_disable();
        defer self.lock.unlock_irq_enable(lock_state);

        var it = self.threads.iterator();
        if (it.next() == null)
            return null;
        var prev = &self.threads;
        while (it.next()) |i| {
            if (prev == i.curr)
                break ;
            prev = i.curr;
            const thread = i.curr.entry(kernel.task.Task, "thread_node");
            if (thread.pid == tid) {
                return thread;
            }
        }
        return null;
    }

    pub fn addPosixTimer(self: *ThreadData, value: *kernel.time.Itimerval) void {
        const new_timer = PosixTimer.new(self) orelse
            return ;
        if (self.posix_timers) |head| {
            head.lst.addTail(&new_timer.lst);
        } else {
            self.posix_timers = new_timer;
        }
        timer.addTimespec(&new_timer.timer, &value.value);
        if (value.interval.tv_sec != 0 or value.interval.tv_nsec != 0)
            kernel.logger.WARN("Interval timers are not implemented!", .{});
        // TODO: interval
    }

    pub fn armRealTimer(self: *ThreadData, value: *kernel.time.Itimerval) void {
        if (value.interval.tv_sec != 0 or value.interval.tv_nsec != 0)
            kernel.logger.WARN("Interval timers are not implemented!", .{});
        if (value.value.tv_nsec == 0 and value.value.tv_sec == 0) {
            if (self.real_timer) |t| {
                _ = timer.del(&t.timer);
                kernel.mm.kfree(t);
                self.real_timer = null;
            }
            return ;
        }
        if (self.real_timer) |t| {
            _ = timer.del(&t.timer);
        }
        const t = self.real_timer orelse blk: {
            const new_timer = PosixTimer.new(self) orelse
                return ;
            self.real_timer = new_timer;
            break :blk new_timer;
        };
        timer.addTimespec(&t.timer, &value.value);
    }

    pub fn freeTimers(self: *ThreadData) void {
        while (self.posix_timers) |t| {
            if (t.lst.isEmpty()) {
                self.posix_timers = null;
            } else {
                self.posix_timers = t.lst.next.?.entry(PosixTimer, comptime "lst");
            }
            t.lst.del();
            // TODO: del sync (maybe running)
            _ = timer.del(&t.timer);
            kernel.mm.kfree(t);
        }
        if (self.real_timer) |t| {
            self.real_timer = null;
            _ = timer.del(&t.timer);
            kernel.mm.kfree(t);
        }
    }
};
