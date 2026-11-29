const tsk = @import("../sched/task.zig");
const errors = @import("./error-codes.zig").PosixError;
const krn = @import("../main.zig");

const CLOCK_REALTIME			= 0;
const CLOCK_MONOTONIC			= 1;
const CLOCK_PROCESS_CPUTIME_ID= 2;
const CLOCK_THREAD_CPUTIME_ID	= 3;
const CLOCK_MONOTONIC_RAW		= 4;
const CLOCK_REALTIME_COARSE	= 5;
const CLOCK_MONOTONIC_COARSE	= 6;
const CLOCK_BOOTTIME			= 7;
const CLOCK_REALTIME_ALARM	= 8;
const CLOCK_BOOTTIME_ALARM	= 9;

pub fn clock_gettime64(clock_id: u32, _tp: ?*krn.time.kernel_timespec64) !u32 {
    const  tp = _tp orelse {
        return errors.EFAULT;
    };
    switch (clock_id) {
        CLOCK_REALTIME, CLOCK_REALTIME_ALARM, CLOCK_REALTIME_COARSE => {
            const curr_seconds: u64 = krn.cmos.toUnixSeconds(krn.cmos);
            const monotonic = krn.getTimeFromStart();
            tp.tv_sec = @intCast(curr_seconds);
            tp.tv_nsec = monotonic.tv_nsec;
            return 0;
        },
        CLOCK_MONOTONIC,
        CLOCK_MONOTONIC_RAW,
        CLOCK_MONOTONIC_COARSE,
        CLOCK_BOOTTIME,
        CLOCK_BOOTTIME_ALARM,
        CLOCK_PROCESS_CPUTIME_ID,
        CLOCK_THREAD_CPUTIME_ID => {
            const monotonic = krn.getTimeFromStart();
            tp.tv_sec = monotonic.tv_sec;
            tp.tv_nsec = monotonic.tv_nsec;
            return 0;
        },
        else => {
            @panic("TODO\n");
        },
    }
    return errors.EINVAL;
}

pub fn clock_settime(clock_id: u32, _tp: ?*krn.kernel_timespec) !u32 {
    const  tp = _tp orelse {
        return errors.EFAULT;
    };
    if (clock_id == CLOCK_REALTIME) {
        krn.cmos.setTime(krn.cmos, @intCast(tp.tv_sec));
        return 0;
    }
    return errors.EINVAL;
}


const ITIMER_REAL	    = 0;
const ITIMER_VIRTUAL	= 1;
const ITIMER_PROF	    = 2;

pub fn getitimer(which: u32, value: ?*krn.time.Itimerval) !u32 {
    _ = which;
    _ = value;
    return 0;
}

pub fn setitimer(
    which: u32,
    _value: ?*krn.time.Itimerval,
    old_value: ?*krn.time.Itimerval
) !u32 {
    const value = _value orelse
        return krn.errors.PosixError.EFAULT;
    _ = old_value;
    switch (which) {
        ITIMER_REAL => {
            if (krn.task.current().thread_data) |td| {
                td.armRealTimer(value);
            }
        },
        else => {
            krn.logger.WARN("ITIMER_VIRTUAL and ITIMER_PROF are not impl", .{});
            return krn.errors.PosixError.EINVAL;
        }
    }
    return 0;
}

pub fn getres() !u32 {
    return 0;
}
