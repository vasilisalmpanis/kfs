// Keep current drive saved 
// Only select another if we need to use another
// The suggestion is to read the Status register FIFTEEN TIMES, and only pay attention to the value returned by the last one -- after selecting a new master or slave device
const std = @import("std");
const dbg = @import("debug");
const kernel = @import("kernel");
const irq = kernel.irq;
const arch = @import("arch");
const lst = kernel.list;
const pci = @import("../pci/device.zig");
const driver = @import("../main.zig");
const ata = @import("device.zig");
const part = @import("./partitions.zig");

// BUS MASTER IDE
const BMIDE_COMMAND             = 0x00;
const BMIDE_STATUS              = 0x02;
const BMIDE_PRDT_ADDR           = 0x04;

const BMIDE_CMD_START           = 0x01;
const BMIDE_CMD_READ            = 0x08;

const BMIDE_STATUS_ACTIVE       = 0x01;
const BMIDE_STATUS_ERROR        = 0x02;
const BMIDE_STATUS_INTERRUPT    = 0x04;
const BMIDE_STATUS_DMA0_CAPABLE = 0x20;
const BMIDE_STATUS_DMA1_CAPABLE = 0x40;
const BMIDE_STATUS_SIMPLEX      = 0x80;

// 
const ATA_PRIMARY_IRQ       = 14;
const ATA_SECONDARY_IRQ     = 15;
const ATA_PRIMARY_IO        = 0x1F0;
const ATA_SECONDARY_IO      =  0x170;
const ATA_PRIMARY_STATUS    = 0x3F6;
const ATA_SECONDARY_STATUS  = 0x376;

const ATA_SR_BSY   = 0x80;
const ATA_SR_DRDY  = 0x40;
const ATA_SR_DF    = 0x20;
const ATA_SR_DSC   = 0x10;
const ATA_SR_DRQ   = 0x08;
const ATA_SR_CORR  = 0x04;
const ATA_SR_IDX   = 0x02;
const ATA_SR_ERR   = 0x01;

const ATA_ER_BBK   = 0x80;
const ATA_ER_UNC   = 0x40;
const ATA_ER_MC    = 0x20;
const ATA_ER_IDNF  = 0x10;
const ATA_ER_MCR   = 0x08;
const ATA_ER_ABRT  = 0x04;
const ATA_ER_TK0NF = 0x02;
const ATA_ER_AMNF  = 0x01;

const ATA_CMD_READ_PIO         = 0x20;
const ATA_CMD_READ_PIO_EXT     = 0x24;
const ATA_CMD_READ_DMA         = 0xC8;
const ATA_CMD_READ_DMA_EXT     = 0x25;
const ATA_CMD_WRITE_PIO        = 0x30;
const ATA_CMD_WRITE_PIO_EXT    = 0x34;
const ATA_CMD_WRITE_DMA        = 0xCA;
const ATA_CMD_WRITE_DMA_EXT    = 0x35;
const ATA_CMD_CACHE_FLUSH      = 0xE7;
const ATA_CMD_CACHE_FLUSH_EXT  = 0xEA;
const ATA_CMD_PACKET           = 0xA0;
const ATA_CMD_IDENTIFY_PACKET  = 0xA1;
const ATA_CMD_IDENTIFY         = 0xEC;

const ATAPI_CMD_READ   = 0xA8;
const ATAPI_CMD_EJECT  = 0x1B;

const ATA_IDENT_DEVICETYPE   =  0;
const ATA_IDENT_CYLINDERS    =  2;
const ATA_IDENT_HEADS        =  6;
const ATA_IDENT_SECTORS      =  12;
const ATA_IDENT_SERIAL       =  20;
const ATA_IDENT_MODEL        =  54;
const ATA_IDENT_CAPABILITIES =  98;
const ATA_IDENT_FIELDVALID   =  106;
const ATA_IDENT_MAX_LBA      =  120;
const ATA_IDENT_COMMANDSETS  =  164;
const ATA_IDENT_MAX_LBA_EXT  =  200;

const IDE_ATA    = 0x00;
const IDE_ATAPI  = 0x01;
 
const ATA_MASTER = 0x00;
const ATA_SLAVE  = 0x01;

// IO Port Inputs
const ATA_REG_DATA        = 0x00;
const ATA_REG_FEATURES    = 0x01;
const ATA_REG_SECCOUNT0   = 0x02;
const ATA_REG_LBA0        = 0x03;
const ATA_REG_LBA1        = 0x04;
const ATA_REG_LBA2        = 0x05;
const ATA_REG_HDDEVSEL    = 0x06;
const ATA_REG_COMMAND     = 0x07;

// IO Port Outputs
const ATA_REG_ERROR       = 0x01;
const ATA_REG_STATUS      = 0x07;

const ATA_REG_SECCOUNT1   = 0x08;
const ATA_REG_LBA3        = 0x09;
const ATA_REG_LBA4        = 0x0A;
const ATA_REG_LBA5        = 0x0B;
const ATA_REG_CONTROL     = 0x0C;
const ATA_REG_ALTSTATUS   = 0x0C;
const ATA_REG_DEVADDRESS  = 0x0D;

// Channels:
const ATA_PRIMARY   = 0x00;
const ATA_SECONDARY = 0x01;
 
// Directions:
const ATA_READ  = 0x00;
const ATA_WRITE = 0x013;

const ATA_Operation = enum(u8) {
    ATA_OP_NONE = 0,
    ATA_OP_READ,
    ATA_OP_WRITE,
    ATA_OP_IDENTIFY
};

const ATA_Status = enum(u8) {
    ATA_STATUS_IDLE = 0,
    ATA_STATUS_BUSY,
    ATA_STATUS_COMPLETE,
    ATA_STATUS_ERROR,
    ATA_STATUS_TIMEOUT
};

const PRDEntry = extern struct {
    phys: u32,
    size: u16,
    reserved: u8,
    eot: u8,
};

const DMABuffer = struct {
    prdt_phys: usize,
    prdt_virt: usize,
    phys: usize,
    virt: usize,

    pub fn fillPRDT(self: *const DMABuffer, size: u16) void {
        const prdt: *PRDEntry = @ptrFromInt(self.prdt_virt);
        prdt.* = .{
            .phys = @intCast(self.phys),
            .size = size,
            .reserved = 0,
            .eot = 0x80,
        };
    }
};

const Request = struct {
    list: lst.ListHead,
    wq: kernel.wq.WaitQueueHead,
    status: ATA_Status,

    drive: *const ATADrive,
    op: ATA_Operation,
    lba: u32,
    sectors: u8,
    dma: *DMABuffer,

    pub fn setup(
        self: *Request,
        drive: *const ATADrive,
        op: ATA_Operation,
        lba: u32,
        sectors: u8,
        dma: *DMABuffer,
    ) void {
        self.* = .{
            .list = lst.ListHead.init(),
            .wq = kernel.wq.WaitQueueHead.init(),
            .status = .ATA_STATUS_IDLE,
            .drive = drive,
            .op = op,
            .lba = lba,
            .sectors = sectors,
            .dma = dma,
        };
        self.list.setup();
        self.wq.setup();
    }

    pub fn isDone(self: *const Request) bool {
        return switch (self.status) {
            .ATA_STATUS_IDLE, .ATA_STATUS_BUSY => false,
            else => true,
        };
    }
};

const ChannelType = enum {
    PRIMARY_MASTER,
    PRIMARY_SLAVE,
    SECONDARY_MASTER,
    SECONDARY_SLAVE,

    pub fn isMaster(self: ChannelType) bool {
        return self == .PRIMARY_MASTER or self == .SECONDARY_MASTER;
    }

    pub fn isPrimary(self: ChannelType) bool {
        return self == .PRIMARY_MASTER or self == .PRIMARY_SLAVE;
    }

    pub fn getBus(self: ChannelType) u8 {
        return if (self.isPrimary()) ATA_PRIMARY else ATA_SECONDARY;
    }

    pub fn getChannel(self: ChannelType) u8 {
        return if (self.isMaster()) ATA_MASTER else ATA_SLAVE;
    }

    pub fn getIOReg(self: ChannelType) u16 {
        return if (self.isPrimary()) ATA_PRIMARY_IO else ATA_SECONDARY_IO;
    }

    pub fn getStatusReg(self: ChannelType) u16 {
        return if (self.isPrimary()) ATA_PRIMARY_STATUS else ATA_SECONDARY_STATUS;
    }

    pub fn getIRQ(self: ChannelType) u32 {
        return if (self.isPrimary()) ATA_PRIMARY_IRQ else ATA_SECONDARY_IRQ;
    }

    pub fn getBMIDEOffset(self: ChannelType) u8 {
        return if (self.isPrimary()) 0 else 0x08;
    }

    pub fn getDevCmd(self: ChannelType) u8 {
        return if (self.isMaster()) 0xE0 else 0xF0;
    }
};

const Channel = struct {
    lock: kernel.Spinlock = kernel.Spinlock.init(),
    queue: lst.ListHead = lst.ListHead.init(),
    current: ?*Request = null,

    io_base: u16 = 0,
    ctrl_base: u16 = 0,
    bmide_base: u16 = 0,

    pub fn setup(self: *Channel, ch_type: ChannelType, bmide_base: u16) void {
        self.io_base = ch_type.getIOReg();
        self.ctrl_base = ch_type.getStatusReg();
        self.bmide_base = bmide_base + ch_type.getBMIDEOffset();
        self.queue.setup();
    }

    fn submitAndWait(self: *Channel, req: *Request) !void {
        var state = self.lock.lock_irq_disable();
        self.queue.addTail(&req.list);
        self.startNext();

        while (!req.isDone()) {
            req.wq.waitAndUnlock(false, 0, &self.lock, state);
            state = self.lock.lock_irq_disable();
        }
        const status = req.status;
        self.lock.unlock_irq_enable(state);

        if (status != .ATA_STATUS_COMPLETE)
            return kernel.errors.PosixError.EIO;
    }

    // Should be called with lock held
    fn complete(self: *Channel) void {
        const req = self.current orelse return;
        const bm_status = arch.io.inb(self.bmide_base + BMIDE_STATUS);
        if (bm_status & BMIDE_STATUS_INTERRUPT == 0)
            return;

        const ata_status = req.drive.ataReadReg(ATA_REG_STATUS);
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, 0);
        arch.io.outb(self.bmide_base + BMIDE_STATUS, bm_status | 0x06);

        if (bm_status & BMIDE_STATUS_ERROR != 0 or
            ata_status & (ATA_SR_ERR | ATA_SR_DF) != 0
        ) {
            kernel.logger.ERROR(
                "DMA transfer error. BMIDE: 0x{X}, ATA: 0x{X}",
                .{bm_status, ata_status}
            );
            req.status = .ATA_STATUS_ERROR;
        } else {
            req.status = .ATA_STATUS_COMPLETE;
        }

        self.current = null;
        self.startNext();
        req.wq.wakeUpOne();
    }

    // Should be called with lock held
    fn startNext(self: *Channel) void {
        while (self.current == null and !self.queue.isEmpty()) {
            const req = self.queue.next.?.entry(Request, "list");
            req.list.del();
            req.list.setup();

            if (self.issue(req)) {
                self.current = req;
            } else {
                req.status = .ATA_STATUS_ERROR;
                req.wq.wakeUpOne();
            }
        }
    }

    fn issue(self: *Channel, req: *Request) bool {
        const drive = req.drive;
        const is_read = req.op == .ATA_OP_READ;
        const bm_dir: u8 = if (is_read) BMIDE_CMD_READ else 0;
        const cmd: u8 = if (is_read) ATA_CMD_READ_DMA else ATA_CMD_WRITE_DMA;

        drive.ataWriteReg(
            ATA_REG_HDDEVSEL,
            drive.device_cmd | @as(u8, @truncate((req.lba >> 24) & 0x0F))
        );
        drive.delay();
        if (!drive.waitReady()) {
            kernel.logger.ERROR("Drive not ready", .{});
            return false;
        }

        req.dma.fillPRDT(@as(u16, req.sectors) * ATADrive.SECTOR_SIZE);
        const status = arch.io.inb(self.bmide_base + BMIDE_STATUS);
        arch.io.outb(self.bmide_base + BMIDE_STATUS, status | 0x06);
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, bm_dir);
        arch.io.outl(self.bmide_base + BMIDE_PRDT_ADDR, req.dma.prdt_phys);

        drive.ataWriteReg(ATA_REG_SECCOUNT0, req.sectors);
        drive.ataWriteReg(ATA_REG_LBA0, @truncate(req.lba));
        drive.ataWriteReg(ATA_REG_LBA1, @truncate(req.lba >> 8));
        drive.ataWriteReg(ATA_REG_LBA2, @truncate(req.lba >> 16));

        req.status = .ATA_STATUS_BUSY;
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, bm_dir | BMIDE_CMD_START);
        drive.ataWriteReg(ATA_REG_COMMAND, cmd);
        return true;
    }
};

var channels: [2]Channel = .{ .{}, .{} };

var current_channel: ChannelType = .PRIMARY_MASTER;

pub const ATADrive = struct {
    name: [41]u8 = @splat(0),
    channel: ChannelType = .PRIMARY_MASTER,
    chan: *Channel,

    io_base: u16 = 0,
    ctrl_base: u16 = 0,
    bmide_base: u16 = 0,

    irq_num: u32 = 0,

    current_op: ATA_Operation   = .ATA_OP_NONE,
    status:     ATA_Status      = .ATA_STATUS_IDLE,
    device_cmd: u8 = 0,

    lba28: u32 = 0,
    lba48: u64 = 0,
    drive: u8 = 0,

    irq_enabled: bool = false,

    // DMA
    dma: DMABuffer = undefined,
    dma_lock: kernel.Mutex = kernel.Mutex.init(),
    dma_initialized: bool = false,

    partitions: std.ArrayList(*part.Partition) = undefined,

    pub const SECTOR_SIZE = 512;
    pub const DMA_BUFFER_PAGES = 8;
    const TIMEOUT_READY = 10000;
    const TIMEOUT_DMA = 10000000;
    const STATUS_READ_COUNT = 15;

    fn init(
        ch_type: ChannelType,
        bmide_base: u16,
        name: [41]u8
    ) ?ATADrive {
        var drv = ATADrive{
            .channel = ch_type,
            .chan = &channels[ch_type.getBus()],
            .io_base = ch_type.getIOReg(),
            .ctrl_base = ch_type.getStatusReg(),
            .bmide_base = bmide_base + ch_type.getBMIDEOffset(),
            .irq_num = ch_type.getIRQ(),
            .device_cmd = ch_type.getDevCmd(),
        };
        @memcpy(drv.name[0..41], name[0..41]);
        drv.lba28 = @as(*u32, @ptrCast(@alignCast(&ide_buf[60]))).*;
        drv.lba48 = @as(*u64, @ptrCast(@alignCast(&ide_buf[100]))).*;
        return drv;
    }

    fn selectChannel(self: *const ATADrive) void {
        if (self.channel != current_channel) {
            ideSelectChannel(self.channel);
        }
    }

    fn initDMA(self: *ATADrive) void {
        const lock_state = kernel.mm.mem_lock.lock_irq_disable();
        const phys = kernel.mm.virt_memory_manager.pmm.allocPages(DMA_BUFFER_PAGES + 1);
        const buff_phys: u32 = @intCast(phys + kernel.mm.PAGE_SIZE);

        kernel.logger.INFO("DMA PHYS: 0x{X:0>8} - 0x{X:0>8}", .{
            phys, phys + (DMA_BUFFER_PAGES + 1) * kernel.mm.PAGE_SIZE
        });

        const virt = kernel.mm.virt_memory_manager.findFreeSpace(
            DMA_BUFFER_PAGES + 1,
            0xD0000000,
            0xE0000000,
            false
        );
        kernel.mm.virt_memory_manager.mapPage(virt, phys, .{});
        @memset(@as([*]u8, @ptrFromInt(virt))[0..4096], 0);

        const buff_virt = virt + kernel.mm.PAGE_SIZE;

        for (0..DMA_BUFFER_PAGES) |i| {
            const vrt = buff_virt + i * kernel.mm.PAGE_SIZE;
            const phs = buff_phys + i * kernel.mm.PAGE_SIZE;
            kernel.mm.virt_memory_manager.mapPage(
                vrt,
                phs,
                .{}
            );
            @memset(@as([*]u8, @ptrFromInt(vrt))[0..4096], 0);
        }
        kernel.mm.mem_lock.unlock_irq_enable(lock_state);

        self.dma = .{
            .prdt_phys = phys,
            .prdt_virt = virt,
            .phys = buff_phys,
            .virt = buff_virt,
        };

        const status = arch.io.inb(self.bmide_base + BMIDE_STATUS);
        arch.io.outb(self.bmide_base + BMIDE_STATUS, status | 0x06);
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, 0x00);

        arch.io.outl(self.bmide_base + BMIDE_PRDT_ADDR, @as(u32, @intCast(phys)));
        self.dma_initialized = true;
    }

    fn delay(self: *const ATADrive) void {
        for (0..4) |_| {
            _ = arch.io.inb(self.ctrl_base);
        }
    }

    fn poll_ide(self: *const ATADrive) void {
        self.delay();
        while (self.ataReadReg(ATA_REG_STATUS) & ATA_SR_BSY != 0) {}
        var status: u8 = 0;
        while (status & ATA_SR_DRQ == 0) {
            status = self.ataReadReg(ATA_REG_STATUS);
            if (status & ATA_SR_ERR != 0) {
                kernel.logger.INFO("error in polling", .{});
                return;
            }
        }
    }

    fn waitNotBusy(self: *const ATADrive) bool {
        var timeout: u32 = TIMEOUT_READY;
        while (timeout > 0) {
            const status = self.ataReadReg(ATA_REG_STATUS);
            if (status & ATA_SR_BSY == 0) {
                return true;
            }
            timeout -= 1;
        }
        return false;
    }

    fn waitReady(self: *const ATADrive) bool {
        var timeout: u32 = TIMEOUT_READY;
        while (timeout > 0) {
            const status = self.ataReadReg(ATA_REG_STATUS);
            if (status & ATA_SR_BSY == 0 and status & ATA_SR_DRDY != 0) {
                return true;
            }
            timeout -= 1;
        }
        return false;
    }

    fn waitDataReady(self: *const ATADrive) bool {
        if (!self.waitNotBusy()) return false;
        var timeout: u32 = TIMEOUT_READY;
        while (timeout > 0) {
            const status = self.ataReadReg(ATA_REG_STATUS);
            if (status & ATA_SR_ERR != 0) {
                const err = self.ataReadReg(ATA_REG_ERROR);
                kernel.logger.ERROR("ATA Error: status=0x{X}, error=0x{X}", .{status, err});
                return false;
            }
            if (status & ATA_SR_DRQ != 0) return true;
            timeout -= 1;
        }
        return false;
    }

    fn writeSectorsDMA(self: *const ATADrive, lba: u32, num_sectors: u8) !void {
        self.selectDeviceLBA(lba);
        if (!self.dma_initialized or !self.waitReady()) {
            kernel.logger.ERROR("Drive not ready", .{});
            return;
        }

        const transfer_size = @as(u16, if (num_sectors == 0) 64 else num_sectors) * 512;
        self.dma.fillPRDT(transfer_size);

        const status = arch.io.inb(self.bmide_base + BMIDE_STATUS);
        arch.io.outb(self.bmide_base + BMIDE_STATUS, status | 0x06);
        const prev_reg = arch.io.inb(self.bmide_base + BMIDE_COMMAND);
        const read: u8 = BMIDE_CMD_READ;
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, prev_reg & ~read);

        const device_cmd: u8 = self.device_cmd | @as(u8, @truncate((lba >> 24) & 0x0F));
        self.ataWriteReg(ATA_REG_SECCOUNT0, num_sectors);
        self.ataWriteReg(ATA_REG_LBA0, @truncate(lba));
        self.ataWriteReg(ATA_REG_LBA1, @truncate(lba >> 8));
        self.ataWriteReg(ATA_REG_LBA2, @truncate(lba >> 16));
        self.ataWriteReg(ATA_REG_HDDEVSEL, device_cmd);

        arch.io.outb(self.bmide_base + BMIDE_COMMAND, BMIDE_CMD_START);
        self.ataWriteReg(ATA_REG_COMMAND, ATA_CMD_WRITE_DMA);

        self.delay();
        try self.waitDMA();
        return;
    }

    // Should be called with dma_lock held, until the caller
    // is done with the DMA buffer
    pub fn transfer(self: *ATADrive, op: ATA_Operation, lba: u32, sectors: u8) !void {
        var req: Request = undefined;
        req.setup(self, op, lba, sectors, &self.dma);
        try self.chan.submitAndWait(&req);
    }

    pub fn readSectorsDMA(self: *const ATADrive, lba: u32, num_sectors: u8) !void {
        self.selectDeviceLBA(lba);
        if (!self.dma_initialized or !self.waitReady()) {
            kernel.logger.ERROR("Drive not ready", .{});
            return;
        }

        const transfer_size = @as(u16, if (num_sectors == 0) 256 else num_sectors) * 512;
        self.dma.fillPRDT(transfer_size);

        const status = arch.io.inb(self.bmide_base + BMIDE_STATUS);
        arch.io.outb(self.bmide_base + BMIDE_STATUS, status | 0x06);
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, BMIDE_CMD_READ);

        const device_cmd: u8 = self.device_cmd | @as(u8, @truncate((lba >> 24) & 0x0F));
        self.ataWriteReg(ATA_REG_SECCOUNT0, num_sectors);
        self.ataWriteReg(ATA_REG_LBA0, @truncate(lba));
        self.ataWriteReg(ATA_REG_LBA1, @truncate(lba >> 8));
        self.ataWriteReg(ATA_REG_LBA2, @truncate(lba >> 16));
        self.ataWriteReg(ATA_REG_HDDEVSEL, device_cmd);

        arch.io.outb(self.bmide_base + BMIDE_COMMAND, BMIDE_CMD_START);
        self.ataWriteReg(ATA_REG_COMMAND, ATA_CMD_READ_DMA);

        self.delay();
        try self.waitDMA();
        return;
    }

    fn waitDMA(self: *const ATADrive) !void {
        var timeout: u32 = TIMEOUT_DMA;

        while (timeout > 0) {
            const bmide_status = arch.io.inb(self.bmide_base + BMIDE_STATUS);
            const ata_status = self.ataReadReg(ATA_REG_STATUS);

            if (bmide_status & BMIDE_STATUS_ERROR != 0 or ata_status & ATA_SR_ERR != 0) {
                kernel.logger.ERROR("DMA transfer error. BMIDE: 0x{X}, ATA: 0x{X}", .{bmide_status, ata_status});
                self.stopDMA();
                return kernel.errors.PosixError.EIO;
            }

            if (bmide_status & BMIDE_STATUS_INTERRUPT != 0 and ata_status & ATA_SR_BSY == 0) {
                // kernel.logger.INFO("Read DMA finished successfully|", .{});
                self.stopDMA();
                arch.io.outb(self.bmide_base + BMIDE_STATUS, bmide_status | BMIDE_STATUS_INTERRUPT);
                self.delay();
                // const sector: []const u8 = @as([*]u8, @ptrFromInt(self.dma.virt))[0..512];
                // if (!std.mem.allEqual(u8, sector, 0)) {
                //     kernel.logger.INFO("DATA: {s}", .{sector});
                // }
                return ;
            }
            timeout -= 1;
        }

        kernel.logger.ERROR("DMA transfer timeout", .{});
        self.stopDMA();
        return kernel.errors.PosixError.EIO;
    }

    fn stopDMA(self: *const ATADrive) void {
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, 0x00);
    }

    inline fn ataWriteReg(channel: *const ATADrive, reg: u8, value: u8) void {
        arch.io.outb(channel.io_base + reg, value);
    }

    inline fn ataReadReg(channel: *const ATADrive, reg: u8) u8 {
        return arch.io.inb(channel.io_base + reg);
    }

    pub fn read_full_drive_dma(self: *const ATADrive) void {
        // self.selectChannel();
        const num_sec: u32 = 1;
        for (0..self.lba28 / num_sec) |i| {
            const lba = i * num_sec;
            self.readSectorsDMA(lba, 1) catch {};
        }
    }

    fn setDMAAddr(self: *const ATADrive) void {
        const status = arch.io.inb(self.bmide_base + BMIDE_STATUS);
        arch.io.outb(self.bmide_base + BMIDE_STATUS, status | 0x06);
        arch.io.outb(self.bmide_base + BMIDE_COMMAND, 0x00);
        arch.io.outl(self.bmide_base + BMIDE_PRDT_ADDR, self.dma.prdt_phys);
    }

    fn selectDeviceLBA(self: *const ATADrive, lba: u32) void {
        var devsel: u8 = if (self.channel.isMaster()) 0xE0 else 0xF0;
        devsel |= @as(u8, @truncate((lba >> 24) & 0x0F));
        self.ataWriteReg(ATA_REG_HDDEVSEL, devsel);
        self.delay();
        self.setDMAAddr();
        current_channel = self.channel;
    }
};

var ide_buf: [*]u16 = undefined;

fn ata_interrupt(arg: ?*anyopaque) callconv(.c) void {
    const channel: *Channel = @ptrCast(@alignCast(arg.?));
    const state = channel.lock.lock_irq_disable();
    defer channel.lock.unlock_irq_enable(state);
    channel.complete();
}

fn ideSelectChannel(ch_type: ChannelType) void {
    const io_base: u16 = ch_type.getIOReg();
    const cmd: u8 = if (ch_type.isMaster()) 0xE0 else 0xF0;
    current_channel = ch_type;
    arch.io.outb(io_base + ATA_REG_HDDEVSEL, cmd);
    for (0..4) |_| {
        _ = arch.io.inb(ch_type.getStatusReg());
    }
}

fn ata_identify(ch_type: ChannelType) u8 {
    const io_base: u16 = ch_type.getIOReg();
    ideSelectChannel(ch_type);
    // Check if any drive present and ready
    var status = arch.io.inb(io_base + ATA_REG_STATUS);
    if (status == 0 or status == 0xFF) {
        return 0;
    }
    // ATA specs say these values must be zero before sending IDENTIFY */
    arch.io.outb(io_base + ATA_REG_SECCOUNT0, 0);
    arch.io.outb(io_base + ATA_REG_LBA0, 0);
    arch.io.outb(io_base + ATA_REG_LBA1, 0);
    arch.io.outb(io_base + ATA_REG_LBA2, 0);
    // Now, send IDENTIFY */
    arch.io.outb(io_base + ATA_REG_COMMAND, ATA_CMD_IDENTIFY);
    // Now, poll untill BSY is clear. */
    while(arch.io.inb(io_base + ATA_REG_STATUS) & ATA_SR_BSY != 0) {}
    status = arch.io.inb(io_base + ATA_REG_STATUS);
    while(!(status & ATA_SR_DRQ != 0)) {
        if(status & ATA_SR_ERR != 0)
        {
            kernel.logger.ERROR("{s} status 0x{x}\n", .{@tagName(ch_type), status});
            return 0;
        }
        status = arch.io.inb(io_base + ATA_REG_STATUS);
    }
    for(0..256) |i| {
        ide_buf[i] = arch.io.inw(io_base + ATA_REG_DATA);
    }
    irq.registerHandler(
        ch_type.getIRQ(),
        ata_interrupt,
        &channels[ch_type.getBus()]
    );
    return 1;
}

fn ata_probe_channel(
    ch_type: ChannelType,
    ide_device: *const pci.PCIDevice
) ?ATADrive {
    var str: [41]u8 = @splat(0);
    if(ata_identify(ch_type) != 0)
    {
        for (0..20) |i| {
            const word_idx = ATA_IDENT_MODEL / 2 + i;
            const word = ide_buf[word_idx];

            str[i * 2] = @truncate(word >> 8);
            str[i * 2 + 1] = @truncate(word & 0xFF);
        }

        var pci_cmd = ide_device.read(pci.PCI_COMMAND);
        if (pci_cmd & (1 << 2) == 0) {
            // Enable bus master
            pci_cmd |= (1 << 2);
            ide_device.write(pci.PCI_COMMAND, pci_cmd);
        }

        if (ATADrive.init(
            ch_type,
            @truncate(ide_device.bar4 & 0xFFF0),
            str
        )) |drv| {
            return drv;
        }
    }
    return null;
}

pub const Iterator = struct {
    drives: *const std.ArrayList(*ATADrive),
    current: usize,

    pub fn next(self: *Iterator) ?*const ATADrive {
        if (self.current >= self.drives.items.len) return null;
        const drive = self.drives.items[self.current];
        self.current += 1;
        return drive;
    }
};

pub const ATAManager = struct {
    drives: std.ArrayList(*ATADrive) = undefined,

    pub fn init(self: *ATAManager) !void {
        self.drives = std.ArrayList(*ATADrive).initCapacity(
            kernel.mm.kernel_allocator.allocator(),
            1) catch {
            return kernel.errors.PosixError.ENOMEM;
        };
    }

    pub fn addDevice(self: *ATAManager, device: ATADrive) !*ATADrive {
        kernel.logger.INFO("Adding drive {s} {s}",
            .{@tagName(device.channel), device.name}
        );
        if (kernel.mm.kmalloc(ATADrive)) |drive| {
            errdefer kernel.mm.kfree(drive);
            drive.* = device;
            drive.partitions = std.ArrayList(*part.Partition).initCapacity(
                kernel.mm.kernel_allocator.allocator(),
                1) catch {
                return kernel.errors.PosixError.ENOMEM;
            };
            try self.drives.append(
                kernel.mm.kernel_allocator.allocator(),
                drive
            );
            return drive;
        }
        return error.OutOfMemory;
    }

    pub fn iterate(self: *const ATAManager) Iterator {
        return Iterator{
            .drives = &self.drives,
            .current = 0,
        };
    }
};

pub var ata_manager: ATAManager = undefined;

pub var drive_names: std.bit_set.IntegerBitSet(26) = std.bit_set.Integer(26).empty;
var drive_names_lock = kernel.Mutex.init();

fn getDriveName() ?[] const u8 {
    drive_names_lock.lock();
    defer drive_names_lock.unlock();

    var it = drive_names.iterator(.{.direction = .forward, .kind = .unset});
    while (it.next()) |i| {
        if (!drive_names.isSet(i)) {
            if (kernel.mm.kmallocSlice(u8, 3)) |new_name| {
                drive_names.toggle(i);
                @memcpy(new_name[0..2], "sd");
                new_name[2] = @as(u8, @truncate(i)) + 'a';
                return new_name;
            } else {
                return null;
            }
        }
    }
    return null;
}

fn releaseDriveName(name: []const u8) void {
    if (name.len < 3) return;
    const idx: u8 = name[2];

    drive_names_lock.lock();
    drive_names.unset(idx);
    drive_names_lock.unlock();
}

pub fn createStorageDev(
    drive: ATADrive,
    name: []const u8,
    manager: *ATAManager
) !void {
    if (ata.StorageDevice.alloc(name)) |ata_dev| {
        errdefer ata_dev.free();
        ata_dev.dev.data = try manager.addDevice(drive);
        try ata_dev.register();
    } else {
        kernel.logger.ERROR("Failed to alloc StorageDevice", .{});
        return error.OutOfMemory;
    }
    kernel.logger.INFO("ATA drive {s}\n",.{drive.name});
}

pub fn ata_init(pci_device: *pci.PCIDevice) void {
    const temp: ?[*]u16 = kernel.mm.kmallocArray(u16, 256);
    if (temp) |buf| {
        ide_buf = buf;
    } else {
        dbg.printf("error Initializing ata\n", .{});
        return ;
    }
    @memset(ide_buf[0..256], 0);
    if (kernel.mm.kmalloc(ATAManager)) |manager| {
        manager.init() catch {
            dbg.printf("error Initializing ata manager\n", .{});
            return;
        };
        pci_device.dev.data = @ptrCast(manager);
        const bmide_base: u16 = @truncate(pci_device.bar4 & 0xFFF0);
        channels[ATA_PRIMARY].setup(.PRIMARY_MASTER, bmide_base);
        channels[ATA_SECONDARY].setup(.SECONDARY_MASTER, bmide_base);
        inline for (std.meta.tags(ChannelType)) |channel| {
            if (ata_probe_channel(
                channel,
                pci_device,
            ))|drive| {
                if (getDriveName()) |name| {
                    createStorageDev(drive, name, manager) catch |err| {
                        kernel.logger.ERROR("Failed to create Storage Device: {any}", .{err});
                    };
                    kernel.mm.kfree(name.ptr);
                } else kernel.logger.ERROR("Failed to alloc name for ATADrive", .{});
            }
        }
    }
}

var ata_driver = driver.storage.StorageDriver{
    .driver = driver.driver.Driver{
        .fops = &ata_file_ops,
        .list = undefined,
        .name = "ata",
        .probe = undefined,
        .remove = undefined,
    },
    .probe = ata_probe,
    .remove = ata_remove,
};


fn ata_probe(device: *driver.storage.StorageDevice) !void {
    if (device.dev.data == null)
        return kernel.errors.PosixError.EIO;
    const drive: *ATADrive = @ptrCast(@alignCast(device.dev.data));
    kernel.logger.INFO(
        "Probing drive: {any} {s}",
        .{drive.channel, drive.name}
    );
    drive.initDMA();
    try part.parsePartitionTable(drive);
    try driver.bdev.addBdev(
        &device.dev,
        kernel.fs.UMode.blockdev()
    );
    for (drive.partitions.items, 0..) |item, idx| {
        try driver.bdev.addDevFile(
            kernel.fs.UMode.blockdev(),
            try part.allocPartName(device.dev.name, idx + 1),
            &device.dev
        );
        kernel.logger.DEBUG(
            "Added partition {s} as {s}{d}", 
            .{item.name, device.dev.name, idx}
        );
    }
    // Create block device for drive
    // Maybe: think about creating bdevs for partitions
}

fn ata_remove(_: *driver.storage.StorageDevice) !void {
}

pub fn init() void {
    kernel.logger.DEBUG("DRIVER INIT ATA", .{});
    driver.storage.driver.storage_register_driver(&ata_driver.driver) catch {
        kernel.logger.ERROR("ATA driver cannot be registered\n", .{});
    };
}


// File operations

var ata_file_ops = kernel.fs.FileOps{
    .open = ata_open,
    .close = ata_close,
    .read = ata_read,
    .write = ata_write,
    .lseek = null,
};

fn ata_open(file: *kernel.fs.File, _: *kernel.fs.Inode) !void {
    kernel.logger.WARN("ata file opened {s}\n", .{file.path.?.dentry.name});
}

fn ata_close(_: *kernel.fs.File) void {
}

fn ata_read(file: *kernel.fs.File, buff: [*]u8, size: usize) !usize {
    if( file.inode.data.dev) |d| {
        const ata_dev: *ATADrive = @ptrCast(@alignCast(d.data));

        // 0 - reading full drive, not partition
        const part_idx = try part.getPartIdx(file.path.?.dentry.name);
        var start_lba: u32 = 0;
        if (part_idx != 0) {
            const partition = ata_dev.partitions.items[part_idx - 1];
            start_lba = partition.start_lba;
        }

        const lba: u32 = start_lba + @as(u32, @intCast(file.pos)) / ATADrive.SECTOR_SIZE;
        if (part_idx != 0) {
            const partition = ata_dev.partitions.items[part_idx - 1];
            if (lba > partition.end_lba) {
                return 0;
            }
        } else {
            if (lba > ata_dev.lba28)
                return 0;
        }
        // ata_dev.selectChannel();

        var _size: u32 = @intCast(size);
        if (_size > 64 * ATADrive.SECTOR_SIZE)
            _size = ATADrive.SECTOR_SIZE * 64;
        var to_read: u32 = _size;

        if ((@as(u32, @intCast(file.pos)) + to_read) % ATADrive.SECTOR_SIZE != 0) {
            to_read += (ATADrive.SECTOR_SIZE - (@as(u32, @intCast(file.pos)) + to_read) % ATADrive.SECTOR_SIZE);
        }
        const offset: u32 = @as(u32, @intCast(file.pos)) % ATADrive.SECTOR_SIZE;
        const sectors_to_read: u8 = @intCast((to_read + offset) / ATADrive.SECTOR_SIZE);

        ata_dev.dma_lock.lock();
        defer ata_dev.dma_lock.unlock();
        try ata_dev.transfer(.ATA_OP_READ, lba, sectors_to_read);

        const dma_buf: [*]u8 = @ptrFromInt(ata_dev.dma.virt);
        @memcpy(buff[0.._size], dma_buf[offset..offset + _size]);

        file.pos += _size;
        return _size;
    }
    return 0;
}

fn ata_write(file: *kernel.fs.File, buff: [*]const u8, size: usize) !usize {
    if( file.inode.data.dev) |d| {
        const ata_dev: *ATADrive = @ptrCast(@alignCast(d.data));
        const part_idx = try part.getPartIdx(file.path.?.dentry.name);
        var start_lba: u32 = 0;
        if (part_idx != 0) {
            const partition = ata_dev.partitions.items[part_idx - 1];
            start_lba = partition.start_lba;
        }

        const lba: u32 = start_lba + @as(u32, @intCast(file.pos)) / ATADrive.SECTOR_SIZE;
        if (part_idx != 0) {
            const partition = ata_dev.partitions.items[part_idx - 1];
            if (lba > partition.end_lba)
                return kernel.errors.PosixError.ENOSPC;
        } else {
            if (lba > ata_dev.lba28)
                return kernel.errors.PosixError.ENOSPC;
        }
        const offset: u32 = @as(u32, @intCast(file.pos)) % ATADrive.SECTOR_SIZE;
        var to_write = ATADrive.SECTOR_SIZE - offset;

        if (size < to_write)
            to_write = @intCast(size);

        ata_dev.dma_lock.lock();
        defer ata_dev.dma_lock.unlock();
        try ata_dev.transfer(.ATA_OP_READ, lba, 1);
        const dma_buf: [*]u8 = @ptrFromInt(ata_dev.dma.virt);
        @memcpy(dma_buf[offset..offset + to_write], buff[0..to_write]);
        try ata_dev.transfer(.ATA_OP_WRITE, lba, 1);
        return to_write;
    }
    return 0;
}
