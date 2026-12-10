const std = @import("std");
const vapoursynth = @import("vapoursynth");

const vs = vapoursynth.vapoursynth4;
const ZAPI = vapoursynth.ZAPI;

const ranges_mod = @import("ranges.zig");

pub const CreateError = error{ Reported, OutOfMemory };
pub const TargetError = error{ NotInteger, EmptyProp, OutOfRange };

pub const CreateImplFn = *const fn (
    *const ZAPI,
    *const ZAPI.ZMap(?*const vs.Map),
    *const ZAPI.ZMap(?*vs.Map),
) CreateError!void;

pub fn fail(map_out: *const ZAPI.ZMap(?*vs.Map), msg: [:0]const u8) CreateError {
    map_out.setError(msg);
    return error.Reported;
}

pub fn makeFree(comptime T: type) vs.FilterFree {
    return &struct {
        fn free(instance_data: ?*anyopaque, core: ?*vs.Core, vsapi: *const vs.API) callconv(.c) void {
            if (instance_data) |ptr| {
                const zapi = ZAPI.init(vsapi, core, null);
                const d: *T = @ptrCast(@alignCast(ptr));
                d.deinit(&zapi);
            }
        }
    }.free;
}

pub fn makeCreate(comptime name: []const u8, comptime impl: CreateImplFn) vs.PublicFunction2 {
    return &struct {
        fn create(
            in: ?*const vs.Map,
            out: ?*vs.Map,
            _: ?*anyopaque,
            core: ?*vs.Core,
            vsapi: *const vs.API,
        ) callconv(.c) void {
            const zapi = ZAPI.init(vsapi, core, null);
            const map_in = zapi.initZMap(in);
            const map_out = zapi.initZMap(out);
            impl(&zapi, &map_in, &map_out) catch |err| switch (err) {
                error.Reported => {},
                error.OutOfMemory => map_out.setError(name ++ ": out of memory"),
            };
        }
    }.create;
}

pub fn isValidFloatFormat(f: *const vs.VideoFormat) bool {
    if (f.colorFamily == .Undefined or f.sampleType != .Float) return false;
    return (f.bitsPerSample == 16 and f.bytesPerSample == 2) or
        (f.bitsPerSample == 32 and f.bytesPerSample == 4);
}

pub fn isValidPropName(name: []const u8) bool {
    if (name.len == 0) return false;
    const c0 = name[0];
    if (!std.ascii.isAlphabetic(c0) and c0 != '_') return false;
    for (name[1..]) |c| {
        if (!std.ascii.isAlphanumeric(c) and c != '_') return false;
    }
    return true;
}

fn dupeBytesZ(allocator: std.mem.Allocator, bytes: []const u8) ![:0]u8 {
    const buf = try allocator.allocSentinel(u8, bytes.len, 0);
    @memcpy(buf, bytes);
    return buf;
}

pub fn getMapData(
    zapi: *const ZAPI,
    map: ?*const vs.Map,
    key: [:0]const u8,
    default_val: []const u8,
) []const u8 {
    var err: vs.MapPropertyError = .Success;
    const size = zapi.mapGetDataSize(map, key, 0, &err);
    if (err != .Success or size < 0) return default_val;
    if (size == 0) return "";
    const ptr = zapi.mapGetData(map, key, 0, &err) orelse return default_val;
    if (err != .Success) return default_val;
    return ptr[0..@intCast(size)];
}

pub fn dupePropName(
    allocator: std.mem.Allocator,
    zapi: *const ZAPI,
    map_in: ?*const vs.Map,
    map_out: *const ZAPI.ZMap(?*vs.Map),
    key: [:0]const u8,
    default_val: []const u8,
    err_msg: [:0]const u8,
) CreateError![:0]u8 {
    const raw = getMapData(zapi, map_in, key, default_val);
    if (!isValidPropName(raw)) return fail(map_out, err_msg);
    return dupeBytesZ(allocator, raw);
}

pub fn initPrefixedKeys(
    comptime T: type,
    allocator: std.mem.Allocator,
    prefix: []const u8,
    comptime entries: anytype,
) error{ InvalidPropName, OutOfMemory }!T {
    var total_len: usize = 0;
    inline for (entries) |entry| {
        const suffix: []const u8 = entry[1];
        total_len += prefix.len + suffix.len + 1;
    }

    const buf = try allocator.alloc(u8, total_len);
    errdefer allocator.free(buf);

    var result: T = undefined;
    result.buf = buf;

    var pos: usize = 0;
    inline for (entries) |entry| {
        const suffix: []const u8 = entry[1];
        const key_len = prefix.len + suffix.len;
        @memcpy(buf[pos..][0..prefix.len], prefix);
        @memcpy(buf[pos + prefix.len ..][0..suffix.len], suffix);
        buf[pos + key_len] = 0;
        const key: [:0]const u8 = buf[pos .. pos + key_len :0];
        if (!isValidPropName(key)) return error.InvalidPropName;
        @field(result, entry[0]) = key;
        pos += key_len + 1;
    }

    return result;
}

pub fn readTargetProp(
    zapi: *const ZAPI,
    props: ?*const vs.Map,
    prop_name: [:0]const u8,
    max_target: usize,
) TargetError!usize {
    var err: vs.MapPropertyError = .Success;
    const raw = zapi.mapGetInt(props, prop_name, 0, &err);
    switch (err) {
        .Success => {},
        .Unset => return 0,
        .Index => return error.EmptyProp,
        .Type, .Error => return error.NotInteger,
    }
    if (raw < 0 or raw > @as(i64, @intCast(max_target))) return error.OutOfRange;
    return @intCast(raw);
}

pub fn targetErrorMessage(comptime filter_name: []const u8, err: TargetError) [:0]const u8 {
    return switch (err) {
        error.NotInteger => filter_name ++ ": prop must be an integer",
        error.EmptyProp => filter_name ++ ": prop must not be empty",
        error.OutOfRange => filter_name ++ ": target prop out of range",
    };
}

pub const PropSource = struct {
    node: *vs.Node,
    prop_name: [:0]u8,
};

pub const TargetSource = union(enum) {
    ranges: []const ranges_mod.Range,
    prop: PropSource,

    pub fn init(
        comptime filter_name: []const u8,
        allocator: std.mem.Allocator,
        zapi: *const ZAPI,
        map_in: *const ZAPI.ZMap(?*const vs.Map),
        map_out: *const ZAPI.ZMap(?*vs.Map),
        num_clips: usize,
        num_frames: c_int,
    ) CreateError!TargetSource {
        const has_ranges = zapi.mapNumElements(map_in.map, "ranges") >= 0;
        const has_prop_src = zapi.mapNumElements(map_in.map, "prop_src") >= 0;
        if (has_ranges == has_prop_src) {
            return fail(map_out, filter_name ++ ": exactly one of 'ranges' or 'prop_src' must be provided");
        }

        if (has_ranges) {
            const r_len: usize = @intCast(zapi.mapNumElements(map_in.map, "ranges"));
            const r_slice: []const i64 = if (r_len == 0)
                &.{}
            else
                map_in.getIntArray("ranges") orelse return fail(map_out, filter_name ++ ": failed to read ranges array");

            const parsed = ranges_mod.parse(allocator, r_slice, num_clips, num_frames) catch |parse_err| {
                return fail(map_out, ranges_mod.errorMessage(parse_err));
            };
            return .{ .ranges = parsed };
        }

        const prop_src = map_in.getNode("prop_src") orelse return fail(map_out, filter_name ++ ": failed to retrieve prop_src");
        errdefer zapi.freeNode(prop_src);

        const prop_name = try dupePropName(
            allocator,
            zapi,
            map_in.map,
            map_out,
            "prop",
            "RB_Target",
            filter_name ++ ": invalid property name for 'prop'",
        );
        return .{ .prop = .{ .node = prop_src, .prop_name = prop_name } };
    }

    pub fn deinit(self: TargetSource, allocator: std.mem.Allocator, zapi: *const ZAPI) void {
        switch (self) {
            .ranges => |r| if (r.len > 0) allocator.free(r),
            .prop => |p| {
                zapi.freeNode(p.node);
                allocator.free(p.prop_name);
            },
        }
    }
};

fn patternRank(p: vs.RequestPattern) u8 {
    return switch (p) {
        .General => 0,
        .NoFrameReuse => 1,
        .StrictSpatial => 2,
        else => 0,
    };
}

fn mergePattern(a: vs.RequestPattern, b: vs.RequestPattern) vs.RequestPattern {
    return if (patternRank(a) <= patternRank(b)) a else b;
}

fn addDep(
    list: *std.ArrayList(vs.FilterDependency),
    allocator: std.mem.Allocator,
    source: *vs.Node,
    pattern: vs.RequestPattern,
) error{OutOfMemory}!void {
    for (list.items) |*dep| {
        if (dep.source == source) {
            dep.requestPattern = mergePattern(dep.requestPattern, pattern);
            return;
        }
    }
    try list.append(allocator, .{ .source = source, .requestPattern = pattern });
}

pub const DepSpec = struct {
    source: ?TargetSource = null,
    ref_num_frames: c_int = 0,
    default_clip: ?*vs.Node = null,
    clip_pattern: vs.RequestPattern,
};

pub fn buildDeps(
    allocator: std.mem.Allocator,
    zapi: *const ZAPI,
    clips: anytype,
    spec: DepSpec,
) error{OutOfMemory}![]vs.FilterDependency {
    const Elem = @typeInfo(@TypeOf(clips)).pointer.child;
    var list: std.ArrayList(vs.FilterDependency) = .empty;
    errdefer list.deinit(allocator);

    if (spec.source) |src| switch (src) {
        .prop => |ps| {
            const ps_vi = zapi.getVideoInfo(ps.node);
            const pattern: vs.RequestPattern = if (ps_vi.numFrames >= spec.ref_num_frames) .StrictSpatial else .General;
            try addDep(&list, allocator, ps.node, pattern);
        },
        .ranges => {},
    };

    for (clips) |c| {
        const node: *vs.Node = if (Elem == *vs.Node) c else c.node;
        try addDep(&list, allocator, node, spec.clip_pattern);
    }

    if (spec.default_clip) |dc| {
        try addDep(&list, allocator, dc, spec.clip_pattern);
    }

    return list.toOwnedSlice(allocator);
}

test "isValidPropName validates VapourSynth identifier rules" {
    try std.testing.expect(isValidPropName("RB_Target"));
    try std.testing.expect(isValidPropName("Target"));
    try std.testing.expect(isValidPropName("_private123"));
    try std.testing.expect(isValidPropName("a"));
    try std.testing.expect(isValidPropName("Z_09"));

    try std.testing.expect(!isValidPropName(""));
    try std.testing.expect(!isValidPropName("0abc"));
    try std.testing.expect(!isValidPropName("RB-Target"));
    try std.testing.expect(!isValidPropName("RB Target"));
    try std.testing.expect(!isValidPropName("RB\x00Target"));
    try std.testing.expect(!isValidPropName("\x00Target"));
    try std.testing.expect(!isValidPropName("foo.bar"));
    try std.testing.expect(!isValidPropName("caf\xc3\xa9"));
}

test "initPrefixedKeys packs into one buffer and validates keys" {
    const TestKeys = struct {
        buf: []u8,
        target: [:0]const u8,
        orig_w: [:0]const u8,
    };
    const entries = .{
        .{ "target", "Target" },
        .{ "orig_w", "OrigWidth" },
    };

    const k1 = try initPrefixedKeys(TestKeys, std.testing.allocator, "RB_", entries);
    defer std.testing.allocator.free(k1.buf);
    try std.testing.expectEqualStrings("RB_Target", k1.target);
    try std.testing.expectEqualStrings("RB_OrigWidth", k1.orig_w);

    const k2 = try initPrefixedKeys(TestKeys, std.testing.allocator, "", entries);
    defer std.testing.allocator.free(k2.buf);
    try std.testing.expectEqualStrings("Target", k2.target);
    try std.testing.expectEqualStrings("OrigWidth", k2.orig_w);

    try std.testing.expectError(error.InvalidPropName, initPrefixedKeys(TestKeys, std.testing.allocator, "1_", entries));
    try std.testing.expectError(error.InvalidPropName, initPrefixedKeys(TestKeys, std.testing.allocator, "a\x00b_", entries));
    try std.testing.expectError(error.InvalidPropName, initPrefixedKeys(TestKeys, std.testing.allocator, "bad ", entries));
}

test "addDep deduplicates nodes and merges to most permissive RequestPattern" {
    const n1: *vs.Node = @ptrFromInt(0x1000);
    const n2: *vs.Node = @ptrFromInt(0x2000);

    var list: std.ArrayList(vs.FilterDependency) = .empty;
    defer list.deinit(std.testing.allocator);

    try addDep(&list, std.testing.allocator, n1, .StrictSpatial);
    try addDep(&list, std.testing.allocator, n2, .NoFrameReuse);
    try addDep(&list, std.testing.allocator, n1, .NoFrameReuse);
    try addDep(&list, std.testing.allocator, n2, .General);
    try addDep(&list, std.testing.allocator, n2, .StrictSpatial);

    try std.testing.expectEqual(@as(usize, 2), list.items.len);
    try std.testing.expectEqual(n1, list.items[0].source.?);
    try std.testing.expectEqual(vs.RequestPattern.NoFrameReuse, list.items[0].requestPattern);
    try std.testing.expectEqual(n2, list.items[1].source.?);
    try std.testing.expectEqual(vs.RequestPattern.General, list.items[1].requestPattern);
}
