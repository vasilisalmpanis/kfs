// Auto-generated kernel type interface
const std = @import("std");
pub const dbg = @import("debug.zig");
pub const mm = @import("mm.zig");
pub const errors = @import("errors.zig");

pub const loader = struct {
    pub const Module = struct {
        name : []const u8,
        exit : ?*const fn() callconv(.c) void,
        list : kernel.list.ListHead,
        code : []u8,
    };

    pub const R_X86_Type = enum(u8) {
        R_386_NONE = 0,
        R_386_32 = 1,
        R_386_PC32 = 2,
        R_386_GOT32 = 3,
        R_386_PLT32 = 4,
        R_386_COPY = 5,
        R_386_GLOB_DAT = 6,
        R_386_JMP_SLOT = 7,
        R_386_RELATIVE = 8,
        R_386_GOTOFF = 9,
        R_386_GOTPC = 10,
        R_386_32PLT = 11,
        R_386_16 = 20,
        R_386_PC16 = 21,
        R_386_8 = 22,
        R_386_PC8 = 23,
        R_386_SIZE32 = 28,
        _,
    };


};

pub const arch = struct {
    pub const io = struct {
        pub extern fn inb(u16)u8;
        pub extern fn inw(u16)u16;
        pub extern fn inl(u16)u32;
        pub extern fn outb(u16, u8)void;
        pub extern fn outw(u16, u16)void;
        pub extern fn outl(u16, u32)void;
    };

    pub const system = struct {
    };

    pub const gdt = struct {
        pub const gdt_ptr = struct {
        };

        pub const tss = struct {
        };

        pub const gdt_entries = struct {
        };

        pub const Gdtr = packed struct {
            limit : u16= 0,
            base : u32= 0,
        };

        pub const GdtEntry = packed struct {
            limit_low : u16,
            base_low : u16,
            base_middle : u8,
            access : u8,
            granularity : u8,
            base_high : u8,
        };

    };

    pub const multiboot = struct {
        pub const MultibootInfo1 = packed struct {
            flags : u32,
            mem_lower : u32,
            mem_upper : u32,
            boot_device : u32,
            cmdline : u32,
            mods_count : u32,
            mods_addr : u32,
            syms_0 : u32,
            syms_1 : u32,
            syms_2 : u32,
            syms_3 : u32,
            mmap_length : u32,
            mmap_addr : u32,
            drives_length : u32,
            drives_addr : u32,
            config_table : u32,
            boot_loader_name : u32,
            apm_table : u32,
            vbe_control_info : u32,
            vbe_mode_info : u32,
            vbe_mode : u16,
            vbe_interface_seg : u16,
            vbe_interface_off : u16,
            vbe_interface_len : u16,
            framebuffer_addr : u64,
            framebuffer_pitch : u32,
            framebuffer_width : u32,
            framebuffer_height : u32,
            framebuffer_bpp : u8,
            framebuffer_type : u8,
        };

        pub const Multibo2otMemoryMap1 = struct {
            size : u32,
            addr : [2]u32,
            len : [2]u32,
            type : u32,
        };

        pub const FramebufferInfo1 = struct {
            address : u32,
            width : u32,
            height : u32,
            pitch : u32,
        };

        pub const Header = struct {
            total_size : u32,
            reserved : u32,
        };

        pub const Tag = struct {
            type : u32,
            size : u32,
        };

        pub const TagBootCommandLine = struct {
            type : u32= 1,
            size : u32,
        };

        pub const TagBootLoaderName = struct {
            type : u32= 2,
            size : u32,
        };

        pub const TagModules = struct {
            type : u32= 3,
            size : u32,
            start : u32,
            end : u32,
        };

        pub const TagBasicMemInfo = struct {
            type : u32= 4,
            size : u32,
            mem_lower : u32,
            mem_upper : u32,
        };

        pub const TagBIOSBootDevice = struct {
            type : u32= 5,
            size : u32,
            biosdev : u32,
            partition : u32,
            sub_partition : u32,
        };

        pub const MemMapEntry = struct {
            base_addr : u64,
            length : u64,
            type : u32,
            reserved : u32,
        };

        pub const TagMemoryMap = struct {
            type : u32= 6,
            size : u32,
            entry_size : u32,
            entry_version : u32,
        };

        pub const TagVBEInfo = struct {
            type : u32= 7,
            size : u32,
            mode : u16,
            interface_seg : u16,
            interface_off : u16,
            interface_len : u16,
            control_info : [512]u8,
            mode_info : [256]u8,
        };

        pub const TagFrameBufferInfo = struct {
            type : u32= 8,
            size : u32,
            addr : u64,
            pitch : u32,
            width : u32,
            height : u32,
            bpp : u8,
            fb_type : u8,
            reserved : u8,
        };

        pub const TagELFSymbols = struct {
            type : u32= 9,
            size : u32,
            num : u16,
            entsize : u16,
            shndx : u16,
            reserved : u16,
        };

        pub const TagAPMTable = struct {
            type : u32= 10,
            size : u32,
            version : u16,
            cseg : u16,
            offset : u32,
            cseg_16 : u16,
            dseg : u16,
            flags : u16,
            cseg_len : u16,
            cseg_16_len : u16,
            dseg_len : u16,
        };

        pub const TagEFI32SysTablePointer = struct {
            type : u32= 11,
            size : u32,
            pointer : u32,
        };

        pub const TagEFI64SysTablePointer = struct {
            type : u32= 12,
            size : u32,
            pointer : u64,
        };

        pub const TagSMBIOSTables = struct {
            type : u32= 13,
            size : u32,
            major : u8,
            minor : u8,
            reserved : [6]u8,
        };

        pub const TagACPIOldRSDP = struct {
            type : u32= 14,
            size : u32,
        };

        pub const TagACPINewRSDP = struct {
            type : u32= 15,
            size : u32,
        };

        pub const TagNetInfo = struct {
            type : u32= 16,
            size : u32,
        };

        pub const TagEFIMemMap = struct {
            type : u32= 17,
            size : u32,
            descriptor_size : u32,
            descriptor_version : u32,
        };

        pub const TagEFIBootNotTerm = struct {
            type : u32= 18,
            size : u32,
        };

        pub const TagEFI32HandlePtr = struct {
            type : u32= 19,
            size : u32,
            pointer : u32,
        };

        pub const TagEFI64HandlePtr = struct {
            type : u32= 20,
            size : u32,
            pointer : u64,
        };

        pub const TagImageLoadBasePhysAddr = struct {
            type : u32= 21,
            size : u32,
            load_base_addr : u32,
        };

        pub const Multiboot = struct {
            addr : u32,
            header : *arch.multiboot.Header,
            curr_tag : ?*arch.multiboot.Tag= null,
            tag_addresses : [22]u32,
        };

    };

    pub const vmm = struct {
        pub const PagingFlags = packed struct {
            present : bool= true,
            writable : bool= true,
            user : bool= false,
            write_through : bool= false,
            cache_disable : bool= false,
            accessed : bool= false,
            dirty : bool= false,
            huge_page : bool= false,
            global : bool= false,
            available : u3= 0,
        };

        pub const VASpair = struct {
            virt : u32= 0,
            phys : u32= 0,
        };

        pub const tlb_ack = struct {
        };

        pub extern fn shootdownTLB(?*anyopaque)void;
        pub const VMM = struct {
            pmm : *arch.pmm.PMM,
        };

    };

    pub const pmm = struct {
        pub const PMM = struct {
            free_area : []u32,
            index : u32,
            size : u64,
            begin : u32,
            end : u32,
            used_pages : u32,
        };

    };

    pub const idt = struct {
        pub extern fn exceptionHandler(*arch.Regs)*arch.Regs;
        pub extern fn irqHandler(*arch.Regs)*arch.Regs;
        pub extern fn processSignalsHelper(*arch.Regs)*arch.Regs;
    };

    pub const fpu = struct {
        pub const FPUState = extern struct {
            raw : [527]u8,
        };

    };

    pub const Regs = struct {
        gs : u32,
        fs : u32,
        es : u32,
        ds : u32,
        edi : u32,
        esi : u32,
        ebp : u32,
        esp : u32,
        ebx : u32,
        edx : u32,
        ecx : u32,
        eax : i32,
        orig_eax : i32,
        int_no : u32,
        err_code : u32,
        eip : u32,
        cs : u32,
        eflags : u32,
        useresp : u32,
        ss : u32,
    };

    pub const cpu = struct {

        pub const TSS = packed struct {
            back_link : u16,
            _padding0 : u16,
            esp0 : u32,
            ss0 : u16,
            _padding1 : u16,
            esp1 : u32,
            ss1 : u16,
            _padding2 : u16,
            esp2 : u32,
            ss2 : u16,
            _padding3 : u16,
            cr3 : u32,
            eip : u32,
            eflags : u32,
            eax : u32,
            ecx : u32,
            edx : u32,
            ebx : u32,
            esp : u32,
            ebp : u32,
            esi : u32,
            edi : u32,
            es : u16,
            cs : u16,
            ss : u16,
            ds : u16,
            fs : u16,
            gs : u16,
            ldt : u16,
            trace : u16,
            bitmap : u16,
        };

        pub const Operations = struct {
            sendEOI : *const fn(u32) void,
            sendIPI : ?*const fn(u32, u8) void= null,
        };

    };

    pub const cpuid = struct {
        pub const Result = struct {
            eax : u32,
            ebx : u32,
            ecx : u32,
            edx : u32,
        };

        pub const Leaf1EdxFeatures = packed struct {
            fpu : bool= false,
            vme : bool= false,
            de : bool= false,
            pse : bool= false,
            tsc : bool= false,
            msr : bool= false,
            pae : bool= false,
            mce : bool= false,
            cx8 : bool= false,
            apic : bool= false,
            _edx_10 : bool= false,
            sep : bool= false,
            mtrr : bool= false,
            pge : bool= false,
            mca : bool= false,
            cmov : bool= false,
            pat : bool= false,
            pse36 : bool= false,
            psn : bool= false,
            clfsh : bool= false,
            _edx_20 : bool= false,
            ds : bool= false,
            acpi : bool= false,
            mmx : bool= false,
            fxsr : bool= false,
            sse : bool= false,
            sse2 : bool= false,
            ss : bool= false,
            htt : bool= false,
            tm : bool= false,
            ia64 : bool= false,
            pbe : bool= false,
        };

        pub const Leaf1EcxFeatures = packed struct {
            sse3 : bool= false,
            pclmulqdq : bool= false,
            dtes64 : bool= false,
            monitor : bool= false,
            ds_cpl : bool= false,
            vmx : bool= false,
            smx : bool= false,
            est : bool= false,
            tm2 : bool= false,
            ssse3 : bool= false,
            cnxt_id : bool= false,
            sdbg : bool= false,
            fma : bool= false,
            cx16 : bool= false,
            xtpr : bool= false,
            pdcm : bool= false,
            _ecx_16 : bool= false,
            pcid : bool= false,
            dca : bool= false,
            sse4_1 : bool= false,
            sse4_2 : bool= false,
            x2apic : bool= false,
            movbe : bool= false,
            popcnt : bool= false,
            tsc_deadline : bool= false,
            aes : bool= false,
            xsave : bool= false,
            osxsave : bool= false,
            avx : bool= false,
            f16c : bool= false,
            rdrand : bool= false,
            hypervisor : bool= false,
        };

        pub const Leaf7EbxFeatures = packed struct {
            fsgsbase : bool= false,
            ia32_tsc_adjust : bool= false,
            sgx : bool= false,
            bmi1 : bool= false,
            hle : bool= false,
            avx2 : bool= false,
            fdp_excptn_only : bool= false,
            smep : bool= false,
            bmi2 : bool= false,
            erms : bool= false,
            invpcid : bool= false,
            rtm : bool= false,
            pqm : bool= false,
            fpucsds_deprec : bool= false,
            mpx : bool= false,
            pqe : bool= false,
            avx512f : bool= false,
            avx512dq : bool= false,
            rdseed : bool= false,
            adx : bool= false,
            smap : bool= false,
            avx512_ifma : bool= false,
            pcommit : bool= false,
            clflushopt : bool= false,
            clwb : bool= false,
            intel_pt : bool= false,
            avx512pf : bool= false,
            avx512er : bool= false,
            avx512cd : bool= false,
            sha : bool= false,
            avx512bw : bool= false,
            avx512vl : bool= false,
        };

        pub const Leaf7EcxFeatures = packed struct {
            prefetchwt1 : bool= false,
            avx512_vbmi : bool= false,
            umip : bool= false,
            pku : bool= false,
            ospke : bool= false,
            waitpkg : bool= false,
            avx512_vbmi2 : bool= false,
            cet_ss : bool= false,
            gfni : bool= false,
            vaes : bool= false,
            vpclmulqdq : bool= false,
            avx512_vnni : bool= false,
            avx512_bitalg : bool= false,
            tme_en : bool= false,
            avx512_vpopcntdq : bool= false,
            _ecx_15 : bool= false,
            la57 : bool= false,
            mawau0 : bool= false,
            mawau1 : bool= false,
            mawau2 : bool= false,
            mawau3 : bool= false,
            mawau4 : bool= false,
            rdpid : bool= false,
            kl : bool= false,
            bus_lock_detect : bool= false,
            cldemote : bool= false,
            _ecx_26 : bool= false,
            movdiri : bool= false,
            movdir64b : bool= false,
            enqcmd : bool= false,
            sgx_lc : bool= false,
            pks : bool= false,
        };

        pub const Leaf7EdxFeatures = packed struct {
            _edx_0 : bool= false,
            _edx_1 : bool= false,
            avx512_4vnniw : bool= false,
            avx512_4fmaps : bool= false,
            fsrm : bool= false,
            uintr : bool= false,
            _edx_6 : bool= false,
            _edx_7 : bool= false,
            avx512_vp2inters : bool= false,
            srbds_ctrl : bool= false,
            md_clear : bool= false,
            rtm_always_abort : bool= false,
            _edx_12 : bool= false,
            tsx_force_abort : bool= false,
            serialize : bool= false,
            hybrid : bool= false,
            tsxldtrk : bool= false,
            _edx_17 : bool= false,
            pconfig : bool= false,
            arch_lbr : bool= false,
            cet_ibt : bool= false,
            _edx_21 : bool= false,
            amx_bf16 : bool= false,
            avx512_fp16 : bool= false,
            amx_tile : bool= false,
            amx_int8 : bool= false,
            ibrs_ibpb : bool= false,
            stibp : bool= false,
            l1d_flush : bool= false,
            ia32_arch_cap : bool= false,
            ia32_core_cap : bool= false,
            ssbd : bool= false,
        };

        pub const Leaf1Features = struct {
            edx : arch.cpuid.Leaf1EdxFeatures,
            ecx : arch.cpuid.Leaf1EcxFeatures,
        };

        pub const Leaf7Features = struct {
            ebx : arch.cpuid.Leaf7EbxFeatures,
            ecx : arch.cpuid.Leaf7EcxFeatures,
            edx : arch.cpuid.Leaf7EdxFeatures,
        };

        pub const Info = struct {
            supported : bool= false,
            max_basic_leaf : u32= 0,
            max_extended_leaf : u32= 0,
            vendor : [12]u8,
            brand : [48]u8,
            features : arch.cpuid.Leaf1Features,
            ext_features : arch.cpuid.Leaf7Features,
        };

    };

    pub const acpi = struct {
        pub const SDTHeader = extern struct {
            Signature : [4]u8,
            Length : u32,
            Revision : u8,
            Checksum : u8,
            OEMID : [6]u8,
            OEMTableID : [8]u8,
            OEMRevision : u32,
            CreatorID : u32,
            CreatorRevision : u32,
        };

        pub const RSDT = extern struct {
            header : arch.acpi.SDTHeader,
        };

        pub const RSDPDescriptor = extern struct {
            signature : [8]u8,
            checksum : u8,
            oem_id : [6]u8,
            revision : u8,
            rsdt_address : u32,
        };

    };

    pub const sw = struct {
    };

    pub const syscalls = struct {
        pub const thread = struct {
            pub const UserDesc = extern struct {
                entry_number : i32,
                base_addr : u32,
                limit : u32,
                bits : std.syscalls.thread.UserDescBits,
            };

        };

        pub extern fn syscallsManager(?*anyopaque)void;
    };

    pub const smp = struct {

        pub const apic = struct {
            pub const ApicBaseMsr = packed struct {
                reserved0 : u8= 0,
                is_bsp : bool= false,
                reserved1 : u1= 0,
                x2apic_enable : bool= false,
                apic_global_enable : bool= false,
                base_addr : u24= 0,
                reserved2 : u28= 0,
            };

            pub const ProcessorLocalAPIC = packed struct {
                type : u8,
                length : u8,
                acpi_proc_id : u8,
                apic_id : u8,
                flags : u32,
            };

            pub const IOAPIC = packed struct {
                type : u8,
                length : u8,
                io_apic_id : u8,
                reserved : u8,
                io_apic_addr : u32,
                gsi_base : u32,
            };

            pub const IOAPICInterruptSourceOverride = packed struct {
                type : u8,
                length : u8,
                bus_source : u8,
                irq_source : u8,
                gsi : u32,
                flags : u16,
            };

            pub const MADTEntry = extern struct {
                type : u8,
                length : u8,
            };

            pub const MADT = extern struct {
                header : arch.acpi.SDTHeader,
                local_address : u32,
                flags : u32,
            };

        };

        pub const ioapic = struct {
            pub const SourceOverride = struct {
                gsi : u32,
                active_low : bool,
                level_triggered : bool,
            };

            pub const Controller = struct {
                io_apic_id : u8,
                gsi_base : u32,
                version : u32= 0,
                redir_entr_count : u32= 0,
                regs : [*]u32,
                lock : kernel.Spinlock,
            };

        };

        pub const logical_id = struct {
        };


        pub extern fn apMain()noreturn;
    };

};

pub const kernel = struct {
    pub const screen = struct {
        pub const Screen = struct {
            tty : [1]drivers.platform.tty.TTY,
            frmb : drivers.framebuffer.FrameBuffer,
        };

    };

    pub const mm = struct {
        pub const proc_mm = struct {
            pub const MAP_TYPE = enum(u4) {
                SHARED = 1,
                PRIVATE = 2,
                SHARED_VALIDATE = 3,
                DROPPABLE = 8,
            };


            pub const MAP = packed struct {
                TYPE : kernel.mm.proc_mm.MAP_TYPE,
                FIXED : bool= false,
                ANONYMOUS : bool= false,
                _32BIT : bool= false,
                _7 : u1= 0,
                GROWSDOWN : bool= false,
                _9 : u2= 0,
                DENYWRITE : bool= false,
                EXECUTABLE : bool= false,
                LOCKED : bool= false,
                NORESERVE : bool= false,
                POPULATE : bool= false,
                NONBLOCK : bool= false,
                STACK : bool= false,
                HUGETLB : bool= false,
                SYNC : bool= false,
                FIXED_NOREPLACE : bool= false,
                _21 : u5= 0,
                UNINITIALIZED : bool= false,
                _ : u5= 0,
            };

            pub const VMA = struct {
                start : u32,
                end : u32,
                mm : ?*kernel.mm.proc_mm.MM,
                flags : kernel.mm.proc_mm.MAP,
                prot : u32,
                file : ?*kernel.fs.file.File,
                offset : u32,
                list : kernel.list.ListHead,
            };

            pub const MM = struct {
                stack_top : u32= 0,
                stack_bottom : u32= 0,
                code : u32= 0,
                data : u32= 0,
                arg_start : u32= 0,
                arg_end : u32= 0,
                argc : u32= 0,
                env_start : u32= 0,
                env_end : u32= 0,
                bss : u32= 0,
                heap : u32= 0,
                brk_start : u32= 0,
                brk : u32= 0,
                vas : u32= 0,
                lock : kernel.Spinlock,
                vmas : ?*kernel.mm.proc_mm.VMA= null,
                cpus_cores : std.atomic.Value(u32),
                ref : kernel.RefCount,
            };

        };






        pub const KernelAllocator = struct {
        };

    };

    pub const irq = struct {
        pub extern fn registerHandler(u32, *const fn(?*anyopaque) callconv(.c) void, ?*anyopaque)void;
        pub extern fn unregisterHandler(u32)void;
        pub extern fn registerIPIHandler(u32, *const fn(?*anyopaque) callconv(.c) void)void;
    };

    pub const exceptions = struct {
        pub const Exceptions = enum(u5) {
            DivisionError = 0,
            Debug = 1,
            NonMaskableInterrupt = 2,
            Breakpoint = 3,
            Overflow = 4,
            BoundRangeExceeded = 5,
            InvalidOpcode = 6,
            DeviceNotAvailable = 7,
            DoubleFault = 8,
            CoprocessorSegmentOverrun = 9,
            InvalidTSS = 10,
            SegmentNotPresent = 11,
            StackSegmentFault = 12,
            GeneralProtectionFault = 13,
            PageFault = 14,
            Reserved_1 = 15,
            x87FloatingPointException = 16,
            AlignmentCheck = 17,
            MachineCheck = 18,
            SIMDFloatingPointException = 19,
            VirtualizationException = 20,
            ControlProtectionException = 21,
            Reserved_2 = 22,
            Reserved_3 = 23,
            Reserved_4 = 24,
            Reserved_5 = 25,
            Reserved_6 = 26,
            Reserved_7 = 27,
            HypervisorInjectionException = 28,
            VMMCommunicationException = 29,
            SecurityException = 30,
            Reserved_8 = 31,
        };


    };

    pub const list = struct {
        pub const Iterator = struct {
            curr : *kernel.list.ListHead,
            head : *kernel.list.ListHead,
            used : bool= false,
        };

        pub const ListHead = extern struct {
            next : ?*kernel.list.ListHead,
            prev : ?*kernel.list.ListHead,
        };

    };

    pub const tree = struct {
        pub const TreeNode = struct {
            parent : ?*kernel.tree.TreeNode= null,
            child : ?*kernel.tree.TreeNode= null,
            next : ?*kernel.tree.TreeNode= null,
            prev : ?*kernel.tree.TreeNode= null,
        };

        pub const TreeIterator = struct {
            root : *kernel.tree.TreeNode,
            next_node : ?*kernel.tree.TreeNode,
        };

        pub const Iterator = struct {
            curr : *kernel.tree.TreeNode,
            head : ?*kernel.tree.TreeNode,
            used : bool= false,
        };

    };

    pub const ringbuf = struct {
        pub const RingBuf = struct {
            buf : []u8,
            mask : u32,
            r : u32= 0,
            w : u32= 0,
            line_count : u32= 0,
        };

    };

    pub const wq = struct {
        pub const WaitQueueNode = struct {
            task : *kernel.task.Task,
            list : kernel.list.ListHead,
            wake_fn : ?*const fn(*kernel.wq.WaitQueueNode) void,
        };

        pub const WaitQueueHead = struct {
            list : kernel.list.ListHead,
            lock : kernel.Spinlock,
        };

    };

    pub const RefCount = struct {
        count : std.atomic.Value(usize),
        dropFn : *const fn(*kernel.RefCount) void,
    };

    pub const kthread = struct {
    };

    pub const task = struct {
        pub const TaskState = enum(u8) {
            RUNNING = 0,
            UNINTERRUPTIBLE_SLEEP = 1,
            INTERRUPTIBLE_SLEEP = 2,
            STOPPED = 3,
            ZOMBIE = 4,
        };


        pub const TaskType = enum(u8) {
            KTHREAD = 0,
            PROCESS = 1,
        };


        pub const Task = struct {
            pid : u16,
            tsktype : kernel.task.TaskType,
            name : [16]u8,
            uid : u16,
            gid : u16,
            groups : [32]u16,
            groups_count : u8= 0,
            pgid : u16= 1,
            sid : u16= 1,
            tgid : u16= 0,
            ctty : ?*kernel.fs.file.File= null,
            stack_bottom : u32,
            state : kernel.task.TaskState,
            kernel_esp : u32= 0,
            regs : arch.Regs,
            tls : u32= 0,
            limit : u32= 0,
            tls_entry_number : u32= 6,
            tls_selector : u16= 32,
            tls_access : u8= 114,
            tls_gran : u8= 0,
            fpu_state : ?*arch.fpu.FPUState= null,
            fpu_used : bool= false,
            save_fpu_state : bool= false,
            tree : kernel.tree.TreeNode,
            list : kernel.list.ListHead,
            thread_data : ?*kernel.thread.ThreadData,
            group_leader : *kernel.task.Task,
            thread_node : kernel.list.ListHead,
            refcount : kernel.RefCount,
            wakeup_time : u32= 0,
            clear_tid : ?*u32= null,
            utime : u32= 0,
            stime : u32= 0,
            mm : ?*kernel.mm.proc_mm.MM= null,
            fs : *kernel.fs.FSInfo,
            files : *kernel.fs.file.TaskFiles,
            sighand : ?*kernel.signals.SigHand= null,
            sigpending : kernel.signals.SigPending,
            sigmask : kernel.signals.sigset_t,
            altstack : kernel.signals.SigAltStack,
            wait_wq : kernel.wq.WaitQueueHead,
            vfork_wq : ?*kernel.wq.WaitQueueHead= null,
            robust_list : ?*kernel.syscalls.robust_list.RobustListHead= null,
            threadfn : ?*const fn(?*const anyopaque) i32= null,
            arg : ?*const anyopaque= null,
            result : i32= 0,
            should_stop : bool= false,
        };

        pub const initial_task = struct {
        };

        pub const current_task = struct {
        };

        pub const stack_top = struct {
        };


    };

    pub const thread = struct {
        pub const ThreadData = struct {
            nr_threads : u32= 0,
            threads : kernel.list.ListHead,
            ref : kernel.RefCount,
            lock : kernel.Spinlock,
            pending : kernel.signals.SigPending,
            group_exit : bool= false,
            group_exit_code : i32= 0,
            posix_timers : ?*std.sched.thread.PosixTimer= null,
            real_timer : ?*std.sched.thread.PosixTimer= null,
            rlim : [16]kernel.limit.Rlimit,
        };

    };

    pub const timer = struct {
        pub const Timer = struct {
            node : kernel.list.ListHead,
            expires : u32= 0,
            cpu : ?u32= null,
            func : *const fn(*kernel.timer.Timer) void,
        };

    };

    pub const sched = struct {
    };

    pub extern fn timerHandler(?*anyopaque)void;
    pub const Mutex = struct {
        locked : std.atomic.Value(bool),
    };

    pub const Spinlock = struct {
        locked : std.atomic.Value(bool),
    };

    pub const userspace = struct {
    };

    pub const vdso = struct {
        pub const VdsoData = extern struct {
            seq : u32= 0,
            monotonic_sec : i32= 0,
            monotonic_nsec : i32= 0,
            realtime_sec : i64= 0,
            realtime_nsec : i32= 0,
            _pad : i32= 0,
        };

        pub extern fn setTime()void;
    };

    pub const signals = struct {
        pub const SigAltStack = extern struct {
            sp : u32= 0,
            flags : u32= 0,
            size : u32= 0,
        };

        pub const Ucontext = extern struct {
            flags : u32= 0,
            link : ?*kernel.signals.Ucontext= null,
            stack : kernel.signals.SigAltStack,
            mcontext : std.sched.signals.SigContext,
            mask : kernel.signals.sigset_t,
        };

        pub const Siginfo = extern struct {
            signo : i32,
            errno : i32,
            code : i32,
            fields : std.sched.signals.SiginfoFieldsUnion,
        };

        pub const sigset_t = extern struct {
            _bits : [2]u32,
        };

        pub const Sigaction = extern struct {
            handler : extern union { handler: ?*const fn(i32) callconv(.c) void, sigaction: ?*const fn(i32, *const kernel.signals.Siginfo, ?*anyopaque) callconv(.c) void },
            flags : u32,
            restorer : ?*const fn() callconv(.c) void= null,
            mask : kernel.signals.sigset_t,
        };

        pub const Signal = enum(u8) {
            SIGHUP = 0,
            SIGINT = 1,
            SIGQUIT = 2,
            SIGILL = 3,
            SIGTRAP = 4,
            SIGABRT = 5,
            SIGBUS = 6,
            SIGFPE = 7,
            SIGKILL = 8,
            SIGUSR1 = 9,
            SIGSEGV = 10,
            SIGUSR2 = 11,
            SIGPIPE = 12,
            SIGALRM = 13,
            SIGTERM = 14,
            SIGSTKFLT = 15,
            SIGCHLD = 16,
            SIGCONT = 17,
            SIGSTOP = 18,
            SIGTSTP = 19,
            SIGTTIN = 20,
            SIGTTOU = 21,
            SIGURG = 22,
            SIGXCPU = 23,
            SIGXFSZ = 24,
            SIGVTALRM = 25,
            SIGPROF = 26,
            SIGWINCH = 27,
            SIGIO = 28,
            SIGPOLL = 29,
            SIGPWR = 30,
            SIGSYS = 31,
            SIGRT00 = 32,
            SIGRT01 = 33,
            SIGRT02 = 34,
            SIGRT03 = 35,
            SIGRT04 = 36,
            SIGRT05 = 37,
            SIGRT06 = 38,
            SIGRT07 = 39,
            SIGRT08 = 40,
            SIGRT09 = 41,
            SIGRT10 = 42,
            SIGRT11 = 43,
            SIGRT12 = 44,
            SIGRT13 = 45,
            SIGRT14 = 46,
            SIGRT15 = 47,
            SIGRT16 = 48,
            SIGRT17 = 49,
            SIGRT18 = 50,
            SIGRT19 = 51,
            SIGRT20 = 52,
            SIGRT21 = 53,
            SIGRT22 = 54,
            SIGRT23 = 55,
            SIGRT24 = 56,
            SIGRT25 = 57,
            SIGRT26 = 58,
            SIGRT27 = 59,
            SIGRT28 = 60,
            SIGRT29 = 61,
            SIGRT30 = 62,
            SIGRT31 = 63,
        };


        pub const SigPending = struct {
            set : std.bit_set.Array(usize, 64),
        };

        pub const SigHand = struct {
            actions : std.enums.EnumArray(kernel.signals.Signal, kernel.signals.Sigaction),
            ref : kernel.RefCount,
        };

    };

    pub const jiffies = struct {
        pub const cpu_user_ticks = struct {
        };



        pub const CpuTicks = struct {
            user : u64,
            system : u64,
            idle : u64,
        };

        pub extern fn timerHandler(?*anyopaque)void;
    };

    pub const errors = struct {
    };

    pub const socket = struct {
        pub const IoVec = extern struct {
            base : ?[*]u8,
            len : u32,
        };

        pub const ProtocolFamily = struct {
            create : *const fn(u16, u8) anyerror!*kernel.socket.Socket,
        };

        pub const sockaddr = extern struct {
            sa_family : u16,
            sa_data : [14]u8,
        };

        pub const sockaddr_in = extern struct {
            family : u16= 2,
            port : u16,
            addr : u32,
            zero : [8]u8,
        };

        pub const MsgHdr = extern struct {
            name : ?*anyopaque= null,
            namelen : u32= 0,
            iov : ?[*]kernel.socket.IoVec= null,
            iovlen : u32= 0,
            control : ?*anyopaque= null,
            controllen : u32= 0,
            flags : u32= 0,
        };

        pub const ProtocolOps = struct {
            ioctl : *const fn(*kernel.socket.Socket, u32, u32) anyerror!u32,
            getName : *const fn(*kernel.socket.Socket, *kernel.socket.sockaddr, bool) anyerror!u32,
            bind : *const fn(*kernel.socket.Socket, *anyopaque, u32) anyerror!void,
            listen : *const fn(*kernel.socket.Socket, u32) anyerror!void,
            connect : *const fn(*kernel.socket.Socket, *anyopaque, u32) anyerror!void,
            accept : *const fn(*kernel.socket.Socket) anyerror!u32,
            recvmsg : *const fn(*kernel.socket.Socket, *kernel.socket.MsgHdr, u32) anyerror!u32,
            sendmsg : *const fn(*kernel.socket.Socket, *kernel.socket.MsgHdr, u32) anyerror!u32,
            poll : *const fn(*kernel.socket.Socket, *kernel.poll.PollFd, ?*kernel.poll.PollTable) anyerror!u32,
            socketpair : *const fn(*kernel.socket.Socket, *kernel.socket.Socket) anyerror!void,
            release : *const fn(*kernel.socket.Socket) anyerror!void,
            setopt : *const fn(*kernel.socket.Socket, u32, i32, ?*anyopaque, i32) anyerror!void,
        };

        pub const Socket = struct {
            socket_type : u16= 1,
            protocol : u8= 0,
            family : u16= 0,
            list : kernel.list.ListHead,
            lock : kernel.Spinlock,
            pkt_list : ?*kernel.net.netbuf.Netbuf,
            rw_queue : kernel.wq.WaitQueueHead,
            file : *kernel.fs.file.File,
            ops : *const kernel.socket.ProtocolOps,
            broadcast : bool= false,
        };

    };

    pub const net = struct {
        pub const ethernet = struct {
            pub const EthernetHeader = extern struct {
                dest_mac : [6]u8,
                src_mac : [6]u8,
                eth_type : u16,
            };

        };

        pub const ipv4 = struct {
            pub const af_inet = struct {
                pub const IPv4Dev = struct {
                    list : kernel.list.ListHead,
                    label : [16]u8,
                    ip : [4]u8,
                    broadcast : [4]u8,
                    mask : u32,
                };

                pub const IPv4Socket = struct {
                    sock : kernel.socket.Socket,
                    ttl : u8= 64,
                    local_addr : u32= 0,
                    local_port : u16= 0,
                    remote_addr : u32= 0,
                    remote_port : u16= 0,
                    connected : bool= false,
                };

            };

            pub const raw = struct {
            };

            pub const udp = struct {
            };

            pub const tcp = struct {
                pub const TCPSocket = struct {
                    inet : kernel.net.ipv4.af_inet.IPv4Socket,
                    con_wq : kernel.wq.WaitQueueHead,
                    tcp_state : kernel.net.ipv4.tcp.TCPState,
                    snd_nxt : u32= 0,
                    snd_una : u32= 0,
                    snd_wnd : u16= 0,
                    iss : u32= 0,
                    mss : u32= 536,
                    unacked_pkts : ?*kernel.net.netbuf.Netbuf= null,
                    timer : kernel.timer.Timer,
                    rcv_nxt : u32= 0,
                    rcv_wnd : u16= 0,
                    irs : u32= 0,
                };

                pub const TCPState = enum(u16) {
                    ESTABLISHED = 0,
                    SYN_SENT = 1,
                    SYN_RECV = 2,
                    FIN_WAIT1 = 3,
                    FIN_WAIT2 = 4,
                    TIME_WAIT = 5,
                    CLOSE = 6,
                    CLOSE_WAIT = 7,
                    LAST_ACK = 8,
                    LISTEN = 9,
                    CLOSING = 10,
                    NEW_SYN_RECV = 11,
                    BOUND_INACTIVE = 12,
                    MAX_STATES = 13,
                };


            };

            pub const ip = struct {
                pub const IPFlags = packed struct {
                    MF : bool= false,
                    DF : bool= false,
                    reserved : bool= false,
                };

                pub const IpHeader = extern struct {
                    vers_ihl : u8= 0,
                    tos : u8= 0,
                    tot_len : u16= 0,
                    id : u16= 0,
                    frag_off : u16= 0,
                    ttl : u8= 0,
                    protocol : u8= 0,
                    check : u16= 0,
                    saddr : u32= 0,
                    daddr : u32= 0,
                };

            };

            pub const route = struct {
                pub const RtEntry = extern struct {
                    pad1 : u32,
                    dst : kernel.socket.sockaddr,
                    gateway : kernel.socket.sockaddr,
                    genmask : kernel.socket.sockaddr,
                    flags : u16,
                    pad2 : i16,
                    pad3 : u32,
                    pad4 : u32,
                    metric : i16,
                    dev : ?[*:0]const u8,
                    mtu : u32,
                    window : u32,
                    irtt : u16,
                };

                pub const Route = struct {
                    list : kernel.list.ListHead,
                    dst : u32,
                    mask : u32,
                    gateway : u32,
                    flags : u32,
                    dev : *kernel.net.dev.NetDevice,
                };

                pub const Hop = struct {
                    intf : *kernel.net.dev.NetDevice,
                    dev : *kernel.net.dev.NetDevice,
                    daddr : u32,
                    local : bool,
                    broadcast : bool,
                };

            };

            pub const dev = struct {

            };

        };

        pub const arp = struct {
            pub const Neighbor = struct {
                state : std.net.arp.NeighState,
                mac_addr : [6]u8,
                queue : ?*kernel.net.netbuf.Netbuf= null,
                lock : kernel.Mutex,
            };

        };

        pub const unix = struct {
            pub const IPv4Socket = struct {
                sock : kernel.socket.Socket,
            };

        };

        pub const intf = struct {
            pub const Ifmap = extern struct {
                mem_start : u32,
                mem_end : u32,
                base_addr : u16,
                irq : u8,
                dma : u8,
                port : u8,
            };

            pub const Ifreq = extern struct {
                ifr_name : [16]u8,
                ifr_ifru : extern union { addr: kernel.socket.sockaddr, flags: u16, ivalue: i32, mtu: i32, map: kernel.net.intf.Ifmap, slave: [16]u8, newname: [16]u8, data: u32 },
            };

            pub const Ifconf = extern struct {
                ifc_len : i32,
                ifc_buf : u32,
            };

        };

        pub const dev = struct {
            pub const NetDeviceOps = struct {
                up : *const fn(*kernel.net.dev.NetDevice) anyerror!void,
                xmit : *const fn(*kernel.net.netbuf.Netbuf) anyerror!void,
                change_mtu : *const fn(*kernel.net.dev.NetDevice, i32) anyerror!void,
            };

            pub const NetDevice = struct {
                name : [16]u8,
                ifindex : u32= 0,
                flags : u32= 0,
                addr_len : u8= 6,
                dev_addr : [6]u8,
                broadcast : [6]u8,
                ops : *const kernel.net.dev.NetDeviceOps,
                priv : ?*anyopaque= null,
                lock : kernel.Mutex,
                list : kernel.list.ListHead,
                ip_list : ?*kernel.net.ipv4.af_inet.IPv4Dev= null,
                mtu : u32= 1500,
            };

        };

        pub const netbuf = struct {
            pub const Netbuf = struct {
                head : []u8,
                data : []u8,
                lst : kernel.list.ListHead,
                pos : u32= 0,
                dev : *kernel.net.dev.NetDevice,
            };

        };


    };

    pub const limit = struct {
        pub const Rlimit = extern struct {
            rlim_cur : u64,
            rlim_max : u64,
        };

    };

    pub const random = struct {
    };


    pub const fs = struct {

        pub const SuperBlock = struct {
            ops : *const kernel.fs.SuperOps,
            root : *kernel.fs.DEntry,
            fs : *kernel.fs.filesystem.FileSystem,
            ref : kernel.RefCount,
            list : kernel.list.ListHead,
            block_size : u32,
            inode_map : std.hash_map.HashMap(u32, *kernel.fs.Inode, std.hash_map.AutoContext(u32), 80),
            dev_file : ?*kernel.fs.file.File= null,
            magic : u32,
        };

        pub const Statfs = extern struct {
            type : u32,
            bsize : u32,
            blocks : u32= 0,
            bfree : u32= 0,
            bavail : u32= 0,
            files : u32= 0,
            ffree : u32= 0,
            fsid : u32,
            namelen : u64,
            frsize : u32= 0,
            flags : u32= 0,
        };

        pub const SuperOps = struct {
            alloc_inode : *const fn(*kernel.fs.SuperBlock) anyerror!*kernel.fs.Inode,
            destroy_inode : ?*const fn(*kernel.fs.SuperBlock, *kernel.fs.Inode) anyerror!void= null,
            statfs : ?*const fn(*kernel.fs.SuperBlock) anyerror!kernel.fs.Statfs= null,
        };

        pub const Mount = struct {
            sb : *kernel.fs.SuperBlock,
            root : *kernel.fs.DEntry,
            tree : kernel.tree.TreeNode,
            list : kernel.list.ListHead,
            ref : kernel.RefCount,
            source : []const u8,
        };

        pub const mount = struct {

        };

        pub const DEntry = struct {
            sb : *kernel.fs.SuperBlock,
            inode : *kernel.fs.Inode,
            ref : kernel.RefCount,
            name : []u8,
            tree : kernel.tree.TreeNode,
        };

        pub const filesystem = struct {
            pub const FileSystem = struct {
                name : []const u8,
                list : kernel.list.ListHead,
                sbs : kernel.list.ListHead,
                virtual : bool= true,
                ops : *const kernel.fs.filesystem.FileSystemOps,
            };

            pub const FileSystemOps = struct {
                getSB : *const fn(*kernel.fs.filesystem.FileSystem, ?*kernel.fs.file.File) anyerror!*kernel.fs.SuperBlock,
            };

        };



        pub const Inode = struct {
            i_no : u32= 0,
            sb : ?*kernel.fs.SuperBlock,
            ref : kernel.RefCount,
            mode : kernel.fs.UMode,
            uid : u32= 0,
            gid : u32= 0,
            atime : u32= 0,
            ctime : u32= 0,
            mtime : u32= 0,
            dev_id : drivers.device.dev_t,
            data : extern union { dev: ?*drivers.device.Device, sock: ?*kernel.socket.Socket, pipe: ?*kernel.fs.pipe.Pipe },
            size : u32= 0,
            links : u32= 1,
            ops : *const kernel.fs.InodeOps,
            fops : *const kernel.fs.file.FileOps,
        };

        pub const InodeOps = struct {
            create : *const fn(*kernel.fs.Inode, []const u8, kernel.fs.UMode, *kernel.fs.DEntry) anyerror!*kernel.fs.DEntry,
            mknod : ?*const fn(*kernel.fs.Inode, []const u8, kernel.fs.UMode, *kernel.fs.DEntry, drivers.device.dev_t) anyerror!*kernel.fs.DEntry,
            unlink : ?*const fn(*kernel.fs.Inode, *kernel.fs.DEntry) anyerror!void= null,
            lookup : *const fn(*kernel.fs.DEntry, []const u8) anyerror!*kernel.fs.DEntry,
            mkdir : *const fn(*kernel.fs.Inode, *kernel.fs.DEntry, []const u8, kernel.fs.UMode) anyerror!*kernel.fs.DEntry,
            rmdir : ?*const fn(*kernel.fs.DEntry, *kernel.fs.DEntry) anyerror!void= null,
            get_link : ?*const fn(*kernel.fs.Inode, *[]u8) anyerror!void,
            symlink : ?*const fn(*kernel.fs.DEntry, []const u8, []const u8) anyerror!void= null,
            link : ?*const fn(*kernel.fs.DEntry, []const u8, kernel.fs.path.Path) anyerror!void= null,
            readlink : ?*const fn(*kernel.fs.Inode, [*]u8, u32) anyerror!u32= null,
            rename : ?*const fn(*kernel.fs.DEntry, *kernel.fs.DEntry, *kernel.fs.DEntry, []const u8) anyerror!void= null,
            setattr : ?*const fn(*kernel.fs.Inode, *const kernel.fs.InodeAttrs) anyerror!void= null,
            get512Blocks : *const fn(*kernel.fs.Inode) u32,
        };

        pub const InodeAttrs = struct {
            mode : ?*kernel.fs.UMode= null,
            uid : ?u32= null,
            gid : ?u32= null,
            atime : ?*kernel.kernel_timespec= null,
            mtime : ?*kernel.kernel_timespec= null,
        };




        pub const path = struct {
            pub const Path = struct {
                mnt : *kernel.fs.Mount,
                dentry : *kernel.fs.DEntry,
            };

        };

        pub const file = struct {
            pub const File = struct {
                mode : kernel.fs.UMode,
                flags : u32,
                ops : *const kernel.fs.file.FileOps,
                pos : u32,
                inode : *kernel.fs.Inode,
                ref : kernel.RefCount,
                path : ?kernel.fs.path.Path,
                data : ?*anyopaque,
            };

            pub const FileOps = struct {
                open : *const fn(*kernel.fs.file.File, *kernel.fs.Inode) anyerror!void,
                close : *const fn(*kernel.fs.file.File) void,
                write : *const fn(*kernel.fs.file.File, [*]const u8, u32) anyerror!u32,
                read : *const fn(*kernel.fs.file.File, [*]u8, u32) anyerror!u32,
                lseek : ?*const fn(*kernel.fs.file.File, i32, u32) anyerror!u32= null,
                readdir : ?*const fn(*kernel.fs.file.File, []u8) anyerror!u32= null,
                ioctl : ?*const fn(*kernel.fs.file.File, u32, u32) anyerror!u32= null,
                poll : ?*const fn(*kernel.fs.file.File, *kernel.poll.PollFd, ?*kernel.poll.PollTable) anyerror!u32= null,
                mmap : ?*const fn(*kernel.fs.file.File, *kernel.mm.proc_mm.VMA) anyerror!void= null,
            };

            pub const TaskFiles = struct {
                map : std.bit_set.DynamicManaged,
                closexec : std.bit_set.DynamicManaged,
                fds : std.hash_map.HashMap(usize, *kernel.fs.file.File, std.hash_map.AutoContext(usize), 80),
                lock : kernel.Spinlock,
                ref : kernel.RefCount,
            };

        };




        pub const pipe = struct {
            pub const Pipe = struct {
                _buffer : [2048]u8,
                rb : kernel.ringbuf.RingBuf,
                readers : u32= 1,
                writers : u32= 1,
                read_queue : kernel.wq.WaitQueueHead,
                write_queue : kernel.wq.WaitQueueHead,
                lock : kernel.Mutex,
            };

        };

        pub const epoll = struct {
            pub const EpollEntry = struct {
                fd : i32,
                events : u32,
                data : u64,
            };

            pub const EpollState = struct {
                entries : std.array_list.Aligned(kernel.fs.epoll.EpollEntry, null),
            };

        };

        pub const examplefs = struct {
            pub const ExampleFileSystem = struct {
                base : kernel.fs.filesystem.FileSystem,
            };

        };

        pub const sysfs = struct {
            pub const SysFileSystem = struct {
                base : kernel.fs.filesystem.FileSystem,
            };

        };

        pub const devfs = struct {
            pub const DevFileSystem = struct {
                base : kernel.fs.filesystem.FileSystem,
            };

        };

        pub const ext2 = struct {
            pub const Ext2FileSystem = struct {
                base : kernel.fs.filesystem.FileSystem,
            };

        };

        pub const procfs = struct {
            pub const ProcFileSystem = struct {
                base : kernel.fs.filesystem.FileSystem,
            };

        };

        pub const DentryHash = struct {
            sb : u32,
            ino : u32,
            name : []const u8,
        };

        pub const InoNameContext = struct {
        };

        pub const Dirent = extern struct {
            ino : u32,
            off : u32,
            reclen : u16,
            name : [256]u8,
        };

        pub const Dirent64 = extern struct {
            ino : u64,
            off : u64,
            reclen : u16,
            type : u8,
        };

        pub const LinuxDirent = extern struct {
            ino : u32,
            off : u32,
            reclen : u16,
            type : u8,
        };

        pub const UMode = packed struct {
            other : u3= 0,
            grp : u3= 0,
            usr : u3= 0,
            type : u7= 0,
        };

        pub const FSInfo = struct {
            root : kernel.fs.path.Path,
            pwd : kernel.fs.path.Path,
            umask : u32= 18,
            ref : kernel.RefCount,
        };

    };

    pub const kernel_timespec = extern struct {
        tv_sec : i32,
        tv_nsec : i32,
    };

    pub const time = struct {

        pub const kernel_timespec64 = extern struct {
            tv_sec : i64,
            tv_nsec : i64,
        };

        pub const Itimerval = struct {
            interval : kernel.kernel_timespec,
            value : kernel.kernel_timespec,
        };

    };

    pub const poll = struct {
        pub const PollFd = extern struct {
            fd : i32,
            events : u16,
            revents : u16,
        };

        pub const PollTable = struct {
            wq_nodes_inline : [64]?std.syscalls.poll.PollTableEntry,
            wq_nodes_idx : u32= 0,
            wq_nodes : ?std.array_list.Aligned(?std.syscalls.poll.PollTableEntry, null)= null,
        };

        pub const FDSet = extern struct {
            fds_bits : [32]u32,
        };

    };

    pub const syscalls = struct {
        pub const access = struct {
        };

        pub const brk = struct {
        };

        pub const chdir = struct {
        };

        pub const chmod = struct {
        };

        pub const chown = struct {
        };

        pub const clock = struct {
        };

        pub const clone = struct {
            pub const CloneFlags = packed struct {
                sigmask : u8= 0,
                VM : bool= false,
                FS : bool= false,
                FILES : bool= false,
                SIGHAND : bool= false,
                PIDFD : bool= false,
                PTRACE : bool= false,
                VFORK : bool= false,
                PARENT : bool= false,
                THREAD : bool= false,
                NEWNS : bool= false,
                SYSVSEM : bool= false,
                SETTLS : bool= false,
                PARENT_SETTID : bool= false,
                CHILD_CLEARTID : bool= false,
                DETACHED : bool= false,
                UNTRACED : bool= false,
                CHILD_SETTID : bool= false,
                NEWCGROUP : bool= false,
                NEWUTS : bool= false,
                NEWIPC : bool= false,
                NEWUSER : bool= false,
                NEWPID : bool= false,
                NEWNET : bool= false,
                IO : bool= false,
            };

        };

        pub const close = struct {
        };

        pub const dup = struct {
        };

        pub const exec = struct {
        };

        pub const exit = struct {
        };

        pub const fcntl = struct {
        };

        pub const futex = struct {
        };

        pub const fork = struct {
        };

        pub const getcwd = struct {
        };

        pub const getdents = struct {
        };

        pub const ioctl = struct {
        };

        pub const kill = struct {
        };

        pub const kshell = struct {
        };

        pub const link = struct {
        };

        pub const lseek = struct {
        };

        pub const mkdir = struct {
        };

        pub const mknod = struct {
        };

        pub const mmap = struct {
        };

        pub const module = struct {
        };

        pub const mount = struct {
        };

        pub const mprotect = struct {
        };

        pub const open = struct {
        };

        pub const pipe = struct {
        };


        pub const readlink = struct {
        };

        pub const read = struct {

        };

        pub const rename = struct {
        };

        pub const reboot = struct {
        };

        pub const sendfile = struct {
        };

        pub const sigaction = struct {
        };

        pub const sleep = struct {
        };

        pub const socketcall = struct {
        };

        pub const statfs = struct {
        };

        pub const statx = struct {
        };

        pub const stat = struct {
            pub const Timespec = extern struct {
                tv_sec : u32,
                tv_nsec : u32,
            };

            pub const Stat = extern struct {
                st_dev : u64,
                __padding : u32,
                _st_ino : u32,
                st_mode : u32,
                st_nlink : u32,
                st_uid : u32,
                st_gid : u32,
                st_rdev : u64,
                __pad0 : u32,
                st_size : i64,
                st_blksize : u32,
                st_blocks : u64,
                st_atim : kernel.syscalls.stat.Timespec,
                st_mtim : kernel.syscalls.stat.Timespec,
                st_ctim : kernel.syscalls.stat.Timespec,
                st_ino : u64,
            };

            pub const timespec = extern struct {
                sec : i32,
                nsec : i32,
            };

            pub const StatLinux = extern struct {
                dev : u64,
                __dev_padding : u32,
                __ino_truncated : u32,
                mode : u32,
                nlink : u32,
                uid : u32,
                gid : u32,
                rdev : u64,
                __rdev_padding : u32,
                size : i64,
                blksize : i32,
                blocks : i64,
                atim : kernel.syscalls.stat.timespec,
                mtim : kernel.syscalls.stat.timespec,
                ctim : kernel.syscalls.stat.timespec,
                ino : u64,
            };

        };

        pub const symlink = struct {
        };

        pub const sysinfo = struct {
            pub const Sysinfo = extern struct {
                uptime : i32= 0,
                loads : [3]u32,
                totalram : u32= 0,
                freeram : u32= 0,
                sharedram : u32= 0,
                bufferram : u32= 0,
                totalswap : u32= 0,
                freeswap : u32= 0,
                procs : u16= 0,
                pad : u16= 0,
                totalhigh : u32= 0,
                freehigh : u32= 0,
                mem_unit : u32= 1,
                _padding : [8]u8,
            };

        };

        pub const time = struct {
        };

        pub const truncate = struct {
        };

        pub const umask = struct {
        };

        pub const uname = struct {
        };

        pub const unlink = struct {
        };

        pub const wait = struct {
        };

        pub const write = struct {

        };

        pub const id = struct {
        };

        pub const robust_list = struct {
            pub const RobustListHead = extern struct {
                list : std.syscalls.robust_list.RobustList,
                futex_offset : u32,
                list_op_pending : *std.syscalls.robust_list.RobustList,
            };

        };

        pub const epoll = struct {
            pub const EpollEvent = extern struct {
                events : u32,
                data : u64,
            };

        };

        pub const rlimit = struct {
        };

        pub const random = struct {
        };

        pub const affinity = struct {
        };

        pub const flock = struct {
        };

    };


    pub const cmdline = struct {
    };

};

pub const debug = struct {
    pub const Logger = struct {
        log_level : debug.log.LogLevel,
    };

    pub const log = struct {
        pub const LogLevel = enum(u3) {
            DEBUG = 0,
            INFO = 1,
            WARN = 2,
            ERROR = 3,
            OFF = 4,
        };


        pub const LogDestination = enum(u1) {
            SERIAL = 0,
            SCREEN = 1,
        };



    };

};

pub const drivers = struct {
    pub const Keyboard = struct {
        pub extern fn sendCommand(*drivers.Keyboard, u8)void;
        pub extern fn saveScancode(*drivers.Keyboard, u8)void;
        write_pos : u8= 0,
        read_pos : u8= 0,
        buffer : [256]u8,
        keymap : *const std.enums.EnumMap(drivers.keyboard.ScanCode, drivers.keyboard.KeymapEntry),
        shift : bool,
        cntl : bool,
        alt : bool,
        caps : bool,
        mode : u32= 0,
    };


    pub const shell = struct {
        pub const ShellCommand = struct {
            name : []const u8,
            desc : []const u8,
            hndl : *const fn(*drivers.shell.Shell, [][]const u8) void,
        };

        pub const Shell = struct {
            arg_buf : [10][]const u8,
            commands : std.hash_map.HashMap([]const u8, drivers.shell.ShellCommand, std.hash_map.StringContext, 80),
        };

    };

    pub const framebuffer = struct {
        pub const Img = struct {
            width : u32,
            height : u32,
            data : []const u32,
        };

        pub const Font = struct {
            width : u8,
            height : u8,
            data : [256][]const u16,
        };

        pub const ScrollDirection = enum(u1) {
            up = 0,
            down = 1,
        };


        pub const RenderMode = enum(u1) {
            double_buffered = 0,
            zero_copy = 1,
        };


        pub const DirtyRect = struct {
            x1 : u32,
            y1 : u32,
            x2 : u32,
            y2 : u32,
        };

        pub const FrameBuffer = struct {
            fb_info : *arch.multiboot.TagFrameBufferInfo,
            fb_ptr : [*]u32,
            virt_buffer : ?[*]u32,
            font : *const drivers.framebuffer.Font,
            mode : drivers.framebuffer.RenderMode,
            stride : u32,
            width : u32,
            height : u32,
            total_pixels : u32,
            cwidth : u32,
            cheight : u32,
            cell_w : u32,
            cell_h : u32,
            dirty : drivers.framebuffer.DirtyRect,
            has_dirty : bool,
            lock : kernel.Spinlock,
        };

    };

    pub const keyboard = struct {
        pub const ScanCode = enum(u8) {
            K_ESC = 1,
            K_1 = 2,
            K_2 = 3,
            K_3 = 4,
            K_4 = 5,
            K_5 = 6,
            K_6 = 7,
            K_7 = 8,
            K_8 = 9,
            K_9 = 10,
            K_0 = 11,
            K_MINUS = 12,
            K_EQUALS = 13,
            K_BACKSPACE = 14,
            K_TAB = 15,
            K_Q = 16,
            K_W = 17,
            K_E = 18,
            K_R = 19,
            K_T = 20,
            K_Y = 21,
            K_U = 22,
            K_I = 23,
            K_O = 24,
            K_P = 25,
            K_OSQB = 26,
            K_CSQB = 27,
            K_ENTER = 28,
            K_LCTRL = 29,
            K_A = 30,
            K_S = 31,
            K_D = 32,
            K_F = 33,
            K_G = 34,
            K_H = 35,
            K_J = 36,
            K_K = 37,
            K_L = 38,
            K_SEMICOL = 39,
            K_QUOTE = 40,
            K_BCKQUOTE = 41,
            K_LSHIFT = 42,
            K_BCKSL = 43,
            K_Z = 44,
            K_X = 45,
            K_C = 46,
            K_V = 47,
            K_B = 48,
            K_N = 49,
            K_M = 50,
            K_COMMA = 51,
            K_DOT = 52,
            K_SLASH = 53,
            K_RSHIFT = 54,
            K_KPAD_STAR = 55,
            K_LALT = 56,
            K_WHITESPACE = 57,
            K_CAPSLOCK = 58,
            K_F1 = 59,
            K_F2 = 60,
            K_F3 = 61,
            K_F4 = 62,
            K_F5 = 63,
            K_F6 = 64,
            K_F7 = 65,
            K_F8 = 66,
            K_F9 = 67,
            K_F10 = 68,
            K_NUMLOCK = 69,
            K_SCRLLOCK = 70,
            K_HOME = 71,
            K_UP = 72,
            K_PGUP = 73,
            K_KPAD_MINUS = 74,
            K_LEFT = 75,
            K_KPAD_FIVE = 76,
            K_RIGHT = 77,
            K_KPAD_PLUS = 78,
            K_END = 79,
            K_DOWN = 80,
            K_PGDN = 81,
            K_INS = 82,
            K_DEL = 83,
            K_ALT_SYSRQ = 84,
            K_FN = 85,
            K_LLALT = 86,
            K_F11 = 87,
            K_F12 = 88,
            K_LMODAL = 91,
            K_RMODAL = 92,
            K_MENU = 93,
            K_POWER = 94,
            K_SLEEP = 95,
            K_WAKE = 99,
            _,
        };


        pub const KeymapEntry = struct {
            normal : u8,
            shift : ?u8= null,
            ctrl : ?u8= null,
            alt : ?u8= null,
        };

        pub const KeyEvent = struct {
            ctl : bool,
            val : u8,
        };

        pub const CtrlType = enum(u8) {
            LEFT = 0,
            RIGHT = 1,
            UP = 2,
            DOWN = 3,
            HOME = 4,
            END = 5,
            PGUP = 6,
            PGDN = 7,
            INSERT = 8,
            DELETE = 9,
            TTY1 = 10,
            TTY2 = 11,
            TTY3 = 12,
            TTY4 = 13,
            TTY5 = 14,
            TTY6 = 15,
            TTY7 = 16,
            TTY8 = 17,
            TTY9 = 18,
            TTY10 = 19,
            _,
        };



        pub extern fn keyboardInterrupt(?*anyopaque)void;
    };

    pub const pit = struct {
        pub const PIT = struct {
            clock_freq : u32= 1193182,
        };

    };

    pub const storage = struct {
        pub const bus = struct {
        };

        pub const driver = struct {
            pub const StorageDriver = struct {
                driver : drivers.driver.Driver,
                probe : *const fn(*drivers.storage.device.StorageDevice) anyerror!void,
                remove : *const fn(*drivers.storage.device.StorageDevice) anyerror!void,
            };

        };

        pub const device = struct {
            pub const StorageDevice = struct {
                dev : drivers.device.Device,
            };

        };



        pub const ata = struct {
            pub const ATADrive = struct {
                name : [41]u8,
                channel : std.storage.ata.ChannelType,
                io_base : u16= 0,
                ctrl_base : u16= 0,
                bmide_base : u16= 0,
                irq_num : u32= 0,
                current_op : std.storage.ata.ATA_Operation,
                status : std.storage.ata.ATA_Status,
                device_cmd : u8= 0,
                lba28 : u32= 0,
                lba48 : u64= 0,
                drive : u8= 0,
                irq_enabled : bool= false,
                prdt_phys : u32= 0,
                prdt_virt : u32= 0,
                dma_buff_phys : u32= 0,
                dma_buff_virt : u32= 0,
                dma_initialized : bool= false,
                partitions : std.array_list.Aligned(*std.storage.partitions.Partition, null),
            };

            pub extern fn ata_primary(?*anyopaque)void;
            pub extern fn ata_secondary(?*anyopaque)void;
            pub const Iterator = struct {
                drives : *const std.array_list.Aligned(*drivers.storage.ata.ATADrive, null),
                current : u32,
            };

            pub const ATAManager = struct {
                drives : std.array_list.Aligned(*drivers.storage.ata.ATADrive, null),
            };

        };

    };

    pub const cmos = struct {
        pub const CMOS = struct {
            curr_time : [7]u8,
            updateTime : *const fn(*drivers.cmos.CMOS) void,
            incSec : *const fn(*drivers.cmos.CMOS) void,
            toUnixSeconds : *const fn(*drivers.cmos.CMOS) u64,
            setTime : *const fn(*drivers.cmos.CMOS, u64) void,
        };

    };

    pub const bus = struct {
        pub const Bus = struct {
            name : []const u8,
            list : kernel.list.ListHead,
            drivers : ?*drivers.driver.Driver,
            drivers_mutex : kernel.Mutex,
            devices : ?*drivers.device.Device,
            device_mutex : kernel.Mutex,
            sysfs_dentry : ?*kernel.fs.DEntry= null,
            sysfs_devices : ?*kernel.fs.DEntry= null,
            sysfs_drivers : ?*kernel.fs.DEntry= null,
            match : *const fn(*drivers.driver.Driver, *drivers.device.Device) bool,
            scan : ?*const fn(*drivers.bus.Bus) void,
        };

    };

    pub const device = struct {
        pub const dev_t = packed struct {
            major : u8,
            minor : u8,
        };

        pub const Device = struct {
            name : []const u8,
            bus : *drivers.bus.Bus,
            driver : ?*drivers.driver.Driver,
            id : drivers.device.dev_t,
            lock : kernel.Mutex,
            list : kernel.list.ListHead,
            tree : kernel.tree.TreeNode,
            data : ?*anyopaque,
        };

    };

    pub const driver = struct {
        pub const Driver = struct {
            name : []const u8,
            list : kernel.list.ListHead,
            minor_set : std.bit_set.Array(usize, 256),
            minor_mutex : kernel.Mutex,
            major : u8= 0,
            fops : ?*kernel.fs.file.FileOps= null,
            probe : *const fn(*drivers.driver.Driver, *drivers.device.Device) anyerror!void,
            remove : *const fn(*drivers.driver.Driver, *drivers.device.Device) anyerror!void,
        };

    };

    pub const cdev = struct {
    };

    pub const bdev = struct {
    };

    pub const platform = struct {
        pub const bus = struct {
        };

        pub const driver = struct {
            pub const PlatformDriver = struct {
                driver : drivers.driver.Driver,
                probe : *const fn(*drivers.platform.device.PlatformDevice) anyerror!void,
                remove : *const fn(*drivers.platform.device.PlatformDevice) anyerror!void,
            };

        };

        pub const device = struct {
            pub const PlatformDevice = struct {
                dev : drivers.device.Device,
            };

        };

        pub const serial = struct {
            pub const Serial = struct {
                addr : u16= 0,
                wait_queue : kernel.wq.WaitQueueHead,
            };

        };

        pub const nulldev = struct {
        };

        pub const random = struct {
        };

        pub const tty = struct {
            pub const TTY = struct {
                width : u32= 80,
                height : u32= 25,
                main_page : std.platform.tty_struct.Page,
                alt_page : std.platform.tty_struct.Page,
                curr_page : *std.platform.tty_struct.Page,
                use_alt_screen : bool= false,
                term : std.platform.termios.Termios,
                winsz : std.platform.tty_struct.WinSize,
                file_buff : kernel.ringbuf.RingBuf,
                lock : kernel.Spinlock,
                nonblock : bool= false,
                read_queue : kernel.wq.WaitQueueHead,
                session_id : i32= 1,
                fg_pgid : i32= 1,
                is_controlling : bool= true,
                vt_index : u16= 1,
                vt_active : bool= true,
                kd_mode : u32= 0,
                backend : std.platform.tty_struct.Backend,
                backend_ops : std.platform.tty_struct.BackendOps,
                backend_data : ?*anyopaque= null,
                _input_len : u32= 0,
                tab_len : u32= 8,
                saved_x : u32= 0,
                saved_y : u32= 0,
                pstate : std.platform.tty_struct.ParserState,
                csi_params : [8]u16,
                csi_mask : u8= 0,
                csi_n : u8= 0,
                csi_priv : bool= false,
            };

            pub const VtStat = extern struct {
                v_active : u16,
                v_signal : u16,
                v_state : u16,
            };

        };

        pub const fb = struct {
        };

        pub const mouse = struct {
            pub extern fn mouseHandler(?*anyopaque)void;
        };





    };


    pub const pci = struct {
        pub const bus = struct {
            pub const ConfigCommand = packed struct {
                always_zero : u2= 0,
                reg_offset : u6= 0,
                func_num : u3= 0,
                dev_num : u5= 0,
                bus_num : u8= 0,
                reserved : u7= 0,
                enable : bool= false,
            };

        };

        pub const driver = struct {
            pub const PCIDriver = struct {
                driver : drivers.driver.Driver,
                ids : ?[]const drivers.pci.driver.PCIid,
                probe : *const fn(*drivers.pci.device.PCIDevice) anyerror!void,
                remove : *const fn(*drivers.pci.device.PCIDevice) anyerror!void,
            };

            pub const PCIid = struct {
                class : u8,
                subclass : u8,
                vendorid : u16,
                deviceid : u16,
            };

        };

        pub const device = struct {
            pub const PCIDevice = struct {
                vendor_id : u16= 0,
                device_id : u16= 0,
                command : u16= 0,
                status : u16= 0,
                revision_id : u8= 0,
                prog_IF : u8= 0,
                subclass : u8= 0,
                class_code : u8= 0,
                cache_line_size : u8= 0,
                latency_timer : u8= 0,
                header_type : u8= 0,
                bist : u8= 0,
                bar0 : u32= 0,
                bar1 : u32= 0,
                bar2 : u32= 0,
                bar3 : u32= 0,
                bar4 : u32= 0,
                bar5 : u32= 0,
                cardbus_cis : u32= 0,
                subsystem_vendor_id : u16= 0,
                subsystem_id : u16= 0,
                expansion_rom_base_addr : u32= 0,
                capabil_ptr : u8= 0,
                reserved_1 : u8= 0,
                reserved_2 : u16= 0,
                reserved_3 : u32= 0,
                int_line : u8= 0,
                int_pin : u8= 0,
                min_grant : u8= 0,
                max_latency : u8= 0,
                pci_cmd : drivers.pci.bus.ConfigCommand,
                dev : drivers.device.Device,
            };

        };



        pub const ide = struct {
        };

        pub const e1000 = struct {
            pub const E1000Device = struct {
                pub extern fn intHandler(?*anyopaque)void;
                mem : [*]u32,
                mem_base : u32,
                mem_size : u32,
                io_base : u32,
                int_line : u8,
                eeprom_exists : bool= false,
                mac : [6]u8,
                rxtx_mem : ?std.net.e1000.DmaMemory= null,
                rx_buffers : [32]?std.net.e1000.DmaMemory,
                rx_descs : [*]std.net.e1000.E1000RxDesc,
                tx_descs : [*]std.net.e1000.E1000TxDesc,
                worker_thread : ?*kernel.task.Task= null,
                wait_queue : kernel.wq.WaitQueueHead,
                rx_curr : u8= 0,
                tx_curr : u8= 0,
                tx_clean : u8= 0,
                tx_bufs : [8]?*kernel.net.netbuf.Netbuf,
                tx_lock : kernel.Spinlock,
            };

        };

        pub const localhost = struct {
        };

    };

};

pub const api = struct {
    pub extern fn kheap_alloc(u32, bool, bool)u32;
    pub extern fn kheap_free(u32)void;
    pub extern fn registerPlatformDevice(*drivers.platform.device.PlatformDevice)i32;
    pub extern fn unregisterPlatformDevice(*drivers.platform.device.PlatformDevice)i32;
    pub extern fn allocPlatformDevice([*]const u8, u32)?*drivers.platform.device.PlatformDevice;
    pub extern fn registerPlatformDriver(*drivers.driver.Driver)i32;
    pub extern fn unregisterPlatformDriver(*drivers.driver.Driver)i32;
    pub extern fn addCharacterDevice(*drivers.device.Device, u16)i32;
    pub extern fn rmCharacterDevice(u16)i32;
    pub extern fn printf([*]const u8, u32)void;
    pub extern fn print_serial([*]const u8, u32)void;
    pub extern fn setKBD(*drivers.Keyboard)void;
    pub extern fn restoreKBD()void;
    pub extern fn setCMOS(*drivers.cmos.CMOS)void;
    pub extern fn restoreCMOS()void;
    pub extern fn registerHandler(u32, *const fn(?*anyopaque) callconv(.c) void, ?*anyopaque)void;
    pub extern fn unregisterHandler(u32)void;
    pub extern fn module_panic([*]const u8, u32)void;
};

