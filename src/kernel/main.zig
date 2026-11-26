const drv = @import("drivers");
const TTY = @import("drivers").tty.TTY;
const kbd = @import("drivers").keyboard;
const PIT = @import("drivers").pit.PIT;
const system = @import("arch").system;
const gdt = @import("arch").gdt;
const multiboot = @import("arch").multiboot;
pub const screen = @import("drivers").screen;
pub const mm = @import("mm/init.zig");
const dbg = @import("debug");
const builtin = @import("std").builtin;
const idt = @import("arch").idt;
const Serial = @import("drivers").Serial;
const Logger = @import("debug").Logger;
pub const irq = @import("./irq/manage.zig");
pub const exceptions = @import("./irq/exceptions.zig");

// Utils
pub const list = @import("./utils/list.zig");
pub const tree = @import("./utils/tree.zig");
pub const ringbuf = @import("./utils/ringbuf.zig");
pub const wq = @import("./utils/waitqueue.zig");
pub const RefCount = @import("./utils/refcount.zig").RefCount;

pub const kthreadCreate = @import("./sched/kthread.zig").kthreadCreate;
pub const kthreadStop = @import("./sched/kthread.zig").kthreadStop;
pub const kthread = @import("sched/kthread.zig");
pub const STACK_SIZE = @import("sched/kthread.zig").STACK_SIZE;
pub const task = @import("./sched/task.zig");
pub const thread = @import("./sched/thread.zig");
pub const timer = @import("./sched/timer.zig");
pub const sched = @import("./sched/scheduler.zig");
pub const timerHandler = @import("./time/jiffies.zig").timerHandler;
pub const sleep = @import("./sched/task.zig").sleep;
pub const Mutex = @import("./sched/mutex.zig").Mutex;
pub const Spinlock = @import("./sched/spinlock.zig").Spinlock;
pub const userspace = @import("./userspace/userspace.zig");
pub const vdso = @import("./vdso.zig");
pub const signals = @import("./sched/signals.zig");

pub const getSecondsFromStart = @import("./time/jiffies.zig").getSecondsFromStart;
pub const getTimeFromStart = @import("./time/jiffies.zig").getTimeFromStart;
pub const currentMs = @import("./time/jiffies.zig").currentMs;
pub const jiffies = @import("./time/jiffies.zig");
pub const errors = @import("./syscalls/error-codes.zig");

pub const socket = @import("./net/socket.zig");
pub const net = @import("./net/main.zig");
pub const limit = @import("./sched/rlimit.zig");
pub const random = @import("./random.zig");

pub var keyboard: *kbd.Keyboard = &kbd.keyboard;
pub var pit: PIT = undefined;
pub var serial: Serial = undefined;
pub var logger: Logger = undefined;
pub var boot_info: multiboot.Multiboot = undefined;
pub var scr: screen.Screen = undefined;
pub var cmos: *drv.cmos.CMOS = undefined;
pub var cmos_ready = &drv.cmos.ready;

pub const proc_mm = @import("./mm/proc_mm.zig");
pub const fs = @import("fs/fs.zig");

pub const mkdir = @import("./syscalls/mkdir.zig").mkdir;
pub const read = @import("./syscalls/read.zig").read;
pub const do_open = @import("./syscalls/open.zig").do_open;
pub const do_mount = @import("./syscalls/mount.zig").do_mount;
pub const do_umount = @import("./syscalls/mount.zig").do_umount;
pub const do_munmap = @import("./syscalls/mmap.zig").do_munmap;

pub const kernel_timespec = @import("time/spec.zig").kernel_timespec;
pub const time = @import("./time/spec.zig");
pub const kill = @import("./syscalls/kill.zig").kill;
pub const doExecve = @import("./syscalls/exec.zig").doExecve;
pub const poll = @import("./syscalls/poll.zig");
pub const syscalls = @import("syscalls/main.zig");
pub const exit = syscalls.exit;

pub const cmdline = @import("cmdline.zig");
