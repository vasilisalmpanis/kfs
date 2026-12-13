const arch = @import("../main.zig");
const krn = @import("kernel");
const tsk = krn.task;
const registerHandler = krn.irq.registerHandler;
const systable = @import("table.zig");
const errors = krn.errors;
pub const thread = @import("thread.zig");

pub fn syscallsManager(_arg: ?*anyopaque) callconv(.c) void {
    const arg = _arg orelse
        return;
    const state: *arch.Regs = @ptrCast(@alignCast(arg));
    tsk.current().regs = state.*;
    arch.cpu.enableInterrupts();
    defer arch.cpu.disableInterrupts();
    if (state.eax < 0) {
        state.eax = -1;
        return;
    }
    const sys: systable.Syscall = @enumFromInt(state.eax);
    if (sys != .SYS_write
        and sys != .SYS_read
        and sys != .SYS_writev
        and sys != .SYS_pwritev
        and sys != .SYS_clock_gettime64
        and sys != .SYS_newselect
        and sys != .SYS_ioctl
    ) {
        krn.logger.INFO("[PID {d:<2}]: {d:>4} {t}", .{
            tsk.current().pid,
            state.eax,
            sys
        });
    }
    if (systable.SyscallTable.get(sys)) |hndlr| {
        const result: u32 = hndlr(
            state.ebx,
            state.ecx,
            state.edx,
            state.esi,
            state.edi,
            state.ebp,
        ) catch |err| {
            switch (err) {
                krn.errors.PosixError.EINTR,
                krn.errors.PosixError.ECHILD, => {},
                else => krn.logger.ERROR("[PID {d:<2}]: {t}: {t}\n", .{
                    tsk.current().pid,
                    sys,
                    err
                }),
            }

            state.eax = errors.toErrno(err);
            return ;
        };
        state.eax = @bitCast(result);
    } else {
        krn.logger.ERROR("[PID: {d:<2}]: not implemented: {t}", .{
            tsk.current().pid, sys
        });
        state.eax = errors.toErrno(errors.PosixError.ENOSYS);
        return ;
    }
}

pub fn initSyscalls() void {
    registerHandler(
        arch.SYSCALL_INTERRUPT - arch.CPU_EXCEPTION_COUNT,
        &syscallsManager,
        null
    );
}
