const std = @import("std");

pub const Range = struct {
    start: i32,
    stop: i32,
    target: usize,
};

pub const ParseError = error{
    InvalidLength,
    TargetOutOfRange,
    BoundsOutOfRange,
    OverlappingRanges,
    OutOfMemory,
};

fn rangeLessThan(_: void, a: Range, b: Range) bool {
    if (a.start != b.start) return a.start < b.start;
    return a.stop < b.stop;
}

pub fn parse(
    allocator: std.mem.Allocator,
    raw: []const i64,
    num_clips: usize,
    num_frames: i32,
) ParseError![]const Range {
    if (raw.len % 3 != 0) return error.InvalidLength;

    const count = raw.len / 3;
    if (count == 0) return &.{};

    const out = try allocator.alloc(Range, count);
    errdefer allocator.free(out);

    for (0..count) |i| {
        const target = raw[i * 3 + 0];
        const start = raw[i * 3 + 1];
        const stop = raw[i * 3 + 2];

        if (target < 1 or target > @as(i64, @intCast(num_clips))) {
            return error.TargetOutOfRange;
        }
        if (start < 0 or stop < start or stop >= @as(i64, num_frames)) {
            return error.BoundsOutOfRange;
        }

        out[i] = .{
            .start = @intCast(start),
            .stop = @intCast(stop),
            .target = @intCast(target),
        };
    }

    std.sort.pdq(Range, out, {}, rangeLessThan);

    for (1..out.len) |i| {
        if (out[i].start <= out[i - 1].stop) {
            return error.OverlappingRanges;
        }
    }

    return out;
}

pub fn lookup(ranges: []const Range, frame: i32) usize {
    var lo: usize = 0;
    var hi: usize = ranges.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const r = ranges[mid];
        if (frame < r.start) {
            hi = mid;
        } else if (frame > r.stop) {
            lo = mid + 1;
        } else {
            return r.target;
        }
    }
    return 0;
}

pub fn errorMessage(err: ParseError) [:0]const u8 {
    return switch (err) {
        error.InvalidLength => "ranges length must be a multiple of 3",
        error.TargetOutOfRange => "ranges target index out of bounds (must be 1..len(clips))",
        error.BoundsOutOfRange => "ranges start/stop out of bounds (must satisfy 0 <= start <= stop < numFrames)",
        error.OverlappingRanges => "ranges contain overlapping frame intervals",
        error.OutOfMemory => "out of memory",
    };
}

test "parse sorts unsorted ranges and binary search finds boundaries and gaps" {
    const raw = [_]i64{
        2, 20, 25,
        1, 0,  5,
        3, 10, 10,
        1, 26, 30,
    };
    const parsed = try parse(std.testing.allocator, &raw, 3, 40);
    defer std.testing.allocator.free(parsed);

    try std.testing.expectEqual(@as(usize, 4), parsed.len);
    try std.testing.expectEqual(@as(i32, 0), parsed[0].start);
    try std.testing.expectEqual(@as(i32, 10), parsed[1].start);
    try std.testing.expectEqual(@as(i32, 20), parsed[2].start);
    try std.testing.expectEqual(@as(i32, 26), parsed[3].start);

    try std.testing.expectEqual(@as(usize, 1), lookup(parsed, 0));
    try std.testing.expectEqual(@as(usize, 1), lookup(parsed, 3));
    try std.testing.expectEqual(@as(usize, 1), lookup(parsed, 5));
    try std.testing.expectEqual(@as(usize, 0), lookup(parsed, 6));
    try std.testing.expectEqual(@as(usize, 0), lookup(parsed, 9));
    try std.testing.expectEqual(@as(usize, 3), lookup(parsed, 10));
    try std.testing.expectEqual(@as(usize, 0), lookup(parsed, 11));
    try std.testing.expectEqual(@as(usize, 2), lookup(parsed, 20));
    try std.testing.expectEqual(@as(usize, 2), lookup(parsed, 25));
    try std.testing.expectEqual(@as(usize, 1), lookup(parsed, 26));
    try std.testing.expectEqual(@as(usize, 1), lookup(parsed, 30));
    try std.testing.expectEqual(@as(usize, 0), lookup(parsed, 31));
    try std.testing.expectEqual(@as(usize, 0), lookup(parsed, -1));
}

test "parse empty ranges" {
    const raw = [_]i64{};
    const parsed = try parse(std.testing.allocator, &raw, 2, 10);
    defer std.testing.allocator.free(parsed);

    try std.testing.expectEqual(@as(usize, 0), parsed.len);
    try std.testing.expectEqual(@as(usize, 0), lookup(parsed, 0));
    try std.testing.expectEqual(@as(usize, 0), lookup(parsed, 5));
}

test "parse rejects invalid length, targets, bounds, and overlaps" {
    try std.testing.expectError(error.InvalidLength, parse(std.testing.allocator, &.{ 1, 0 }, 2, 10));
    try std.testing.expectError(error.InvalidLength, parse(std.testing.allocator, &.{ 1, 0, 1, 2 }, 2, 10));

    try std.testing.expectError(error.TargetOutOfRange, parse(std.testing.allocator, &.{ 0, 0, 5 }, 2, 10));
    try std.testing.expectError(error.TargetOutOfRange, parse(std.testing.allocator, &.{ 3, 0, 5 }, 2, 10));
    try std.testing.expectError(error.TargetOutOfRange, parse(std.testing.allocator, &.{ 1, 0, 5 }, 0, 10));

    try std.testing.expectError(error.BoundsOutOfRange, parse(std.testing.allocator, &.{ 1, -1, 5 }, 2, 10));
    try std.testing.expectError(error.BoundsOutOfRange, parse(std.testing.allocator, &.{ 1, 6, 5 }, 2, 10));
    try std.testing.expectError(error.BoundsOutOfRange, parse(std.testing.allocator, &.{ 1, 0, 10 }, 2, 10));

    // Exact endpoint touch is an overlap because intervals are inclusive.
    try std.testing.expectError(error.OverlappingRanges, parse(std.testing.allocator, &.{ 1, 0, 5, 2, 5, 9 }, 2, 10));
    // Nested overlap in reverse input order.
    try std.testing.expectError(error.OverlappingRanges, parse(std.testing.allocator, &.{ 2, 3, 4, 1, 0, 9 }, 2, 10));
    // Duplicate single-frame interval.
    try std.testing.expectError(error.OverlappingRanges, parse(std.testing.allocator, &.{ 1, 4, 4, 2, 4, 4 }, 2, 10));
}
