
pub const Iterator = struct {
    curr: *ListHead,
    head: *ListHead,
    used: bool = false,

    pub fn init(head: *ListHead) Iterator {
        return .{
            .curr = head,
            .head = head,
        };
    }

    pub fn next(self: *Iterator) ?*Iterator {
        if (self.curr == self.head and !self.used) {
            self.used = true;
            return self;
        }
        if (self.curr.next == null)
            return null;
        self.curr = self.curr.next.?;
        if (self.curr == self.head)
            return null;
        return self;
    }

    pub fn isLast(self: *Iterator) bool {
        return self.curr.next == null or self.curr.next == self.head;
    }

    pub fn toEnd(self: *Iterator) void {
        self.used = true;
        self.curr = self.head.prev orelse self.head;
    }
};

pub const ListHead = extern struct {
    next: ?*ListHead = null,
    prev: ?*ListHead = null,

    pub fn init() ListHead {
        return .{};
    }

    pub fn setup(self: *ListHead) void {
        self.next = self;
        self.prev = self;
    }

    inline fn ensureSetup(self: *ListHead) void {
        if (self.next == null or self.prev == null)
            self.setup();
    }

    pub fn iterator(self: *ListHead) Iterator {
        return Iterator.init(self);
    }

    pub fn entry(self: *ListHead, comptime T: type, comptime member: []const u8) *T {
        return @fieldParentPtr(member, self);
    }

    pub fn add(self: *ListHead, new: *ListHead) void {
        self.ensureSetup();
        const next = self.next.?;
        new.prev = self;
        new.next = next;
        next.prev = new;
        self.next = new;
    }

    pub fn addTail(self: *ListHead, new: *ListHead) void {
        self.ensureSetup();
        self.prev.?.add(new);
    }

    pub fn del(self: *ListHead) void {
        if (self.prev == null and self.next == null)
            return;

        if (self.prev) |prev| {
            prev.next = self.next;
        }
        if (self.next) |next| {
            next.prev = self.prev;
        }

        self.prev = null;
        self.next = null;
    }

    pub fn isEmpty(self: *ListHead) bool {
        return self.next == null or self.next == self;
    }
};

pub fn containerOf(comptime T: type, ptr: usize, comptime member: []const u8) *T {
    const offset = @offsetOf(T, member);
    const result: *T = @ptrFromInt(ptr - offset);
    return result;
}

pub fn listMap(
    comptime T: type,
    head: *ListHead, f: fn (arg: *T) void,
    comptime member: [] const u8
) void {
    var buf: ?*ListHead = head;
    while (buf != null) : (buf = buf.?.next) {
        f(containerOf(T, @intFromPtr(buf.?), member));
    }
}
