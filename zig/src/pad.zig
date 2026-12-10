const std = @import("std");

pub const PadMode = enum(c_int) {
    constant = 0,
    mirror = 1,
    repeat = 2,
};

pub const PadAlign = enum(c_int) {
    top_left = 0,
    center = 1,
};

pub const PadOffsets = struct {
    pad_l: usize,
    pad_r: usize,
    pad_t: usize,
    pad_b: usize,
};

pub fn lcm(a: usize, b: usize) error{Overflow}!usize {
    return std.math.mul(usize, a / std.math.gcd(a, b), b);
}

pub fn computeAlignedDim(max_dim: usize, mod: usize, sub_shift: u5) error{Overflow}!usize {
    if (mod == 0) return error.Overflow;
    const step: usize = @as(usize, 1) << sub_shift;
    const eff_mod = try lcm(mod, step);
    const sum = try std.math.add(usize, max_dim, eff_mod - 1);
    const aligned = try std.math.mul(usize, sum / eff_mod, eff_mod);
    if (aligned > std.math.maxInt(c_int)) return error.Overflow;
    return aligned;
}

pub fn computeOffsets(
    src_w: usize,
    src_h: usize,
    dst_w: usize,
    dst_h: usize,
    sub_w: u5,
    sub_h: u5,
    pad_align: PadAlign,
) PadOffsets {
    switch (pad_align) {
        .top_left => return .{
            .pad_l = 0,
            .pad_r = dst_w - src_w,
            .pad_t = 0,
            .pad_b = dst_h - src_h,
        },
        .center => {
            const step_w: usize = @as(usize, 1) << sub_w;
            const step_h: usize = @as(usize, 1) << sub_h;
            const pad_l = ((dst_w - src_w) / 2) & ~(step_w - 1);
            const pad_t = ((dst_h - src_h) / 2) & ~(step_h - 1);
            return .{
                .pad_l = pad_l,
                .pad_r = dst_w - src_w - pad_l,
                .pad_t = pad_t,
                .pad_b = dst_h - src_h - pad_t,
            };
        },
    }
}

pub inline fn mirrorIndex(idx: isize, len: usize) usize {
    if (len <= 1) return 0;
    const period: isize = @intCast(2 * len);
    const m: usize = @intCast(@mod(idx, period));
    return if (m < len) m else (2 * len) - 1 - m;
}

inline fn repeatIndex(idx: isize, len: usize) usize {
    if (len <= 1 or idx <= 0) return 0;
    const max_idx: isize = @intCast(len - 1);
    if (idx >= max_idx) return len - 1;
    return @intCast(idx);
}

inline fn rowPtrConst(comptime T: type, base: [*]const u8, stride: usize, y: usize) [*]const T {
    return @ptrCast(@alignCast(base + y * stride));
}

inline fn rowPtrMut(comptime T: type, base: [*]u8, stride: usize, y: usize) [*]T {
    return @ptrCast(@alignCast(base + y * stride));
}

pub fn padPlane(
    comptime T: type,
    src_ptr: [*]const u8,
    src_stride: usize,
    src_w: usize,
    src_h: usize,
    dst_ptr: [*]u8,
    dst_stride: usize,
    dst_w: usize,
    dst_h: usize,
    pad_l: usize,
    pad_t: usize,
    mode: PadMode,
    fill: f64,
) void {
    const fill_val: T = @floatCast(fill);

    if (src_w == 0 or src_h == 0) {
        for (0..dst_h) |y| {
            const dst_row = rowPtrMut(T, dst_ptr, dst_stride, y);
            @memset(dst_row[0..dst_w], fill_val);
        }
        return;
    }

    const right_start = pad_l + src_w;
    const pad_l_signed: isize = @intCast(pad_l);
    const pad_t_signed: isize = @intCast(pad_t);

    // Fill interior rows first so top/bottom border rows can memcpy already-padded rows.
    for (0..src_h) |sy| {
        const src_row = rowPtrConst(T, src_ptr, src_stride, sy);
        const dst_row = rowPtrMut(T, dst_ptr, dst_stride, pad_t + sy);

        @memcpy(dst_row[pad_l..right_start], src_row[0..src_w]);

        switch (mode) {
            .constant => {
                if (pad_l > 0) @memset(dst_row[0..pad_l], fill_val);
                if (right_start < dst_w) @memset(dst_row[right_start..dst_w], fill_val);
            },
            .repeat => {
                if (pad_l > 0) @memset(dst_row[0..pad_l], src_row[0]);
                if (right_start < dst_w) @memset(dst_row[right_start..dst_w], src_row[src_w - 1]);
            },
            .mirror => {
                for (0..pad_l) |x| {
                    const sx = mirrorIndex(@as(isize, @intCast(x)) - pad_l_signed, src_w);
                    dst_row[x] = src_row[sx];
                }
                for (right_start..dst_w) |x| {
                    const sx = mirrorIndex(@as(isize, @intCast(x)) - pad_l_signed, src_w);
                    dst_row[x] = src_row[sx];
                }
            },
        }
    }

    const bottom_start = pad_t + src_h;
    switch (mode) {
        .constant => {
            for (0..pad_t) |y| {
                @memset(rowPtrMut(T, dst_ptr, dst_stride, y)[0..dst_w], fill_val);
            }
            for (bottom_start..dst_h) |y| {
                @memset(rowPtrMut(T, dst_ptr, dst_stride, y)[0..dst_w], fill_val);
            }
        },
        .repeat => {
            const first_row = rowPtrConst(T, dst_ptr, dst_stride, pad_t);
            for (0..pad_t) |y| {
                @memcpy(rowPtrMut(T, dst_ptr, dst_stride, y)[0..dst_w], first_row[0..dst_w]);
            }
            const last_row = rowPtrConst(T, dst_ptr, dst_stride, bottom_start - 1);
            for (bottom_start..dst_h) |y| {
                @memcpy(rowPtrMut(T, dst_ptr, dst_stride, y)[0..dst_w], last_row[0..dst_w]);
            }
        },
        .mirror => {
            for (0..pad_t) |y| {
                const sy = mirrorIndex(@as(isize, @intCast(y)) - pad_t_signed, src_h);
                const ref_row = rowPtrConst(T, dst_ptr, dst_stride, pad_t + sy);
                @memcpy(rowPtrMut(T, dst_ptr, dst_stride, y)[0..dst_w], ref_row[0..dst_w]);
            }
            for (bottom_start..dst_h) |y| {
                const sy = mirrorIndex(@as(isize, @intCast(y)) - pad_t_signed, src_h);
                const ref_row = rowPtrConst(T, dst_ptr, dst_stride, pad_t + sy);
                @memcpy(rowPtrMut(T, dst_ptr, dst_stride, y)[0..dst_w], ref_row[0..dst_w]);
            }
        },
    }
}

pub fn zeroPlane(dst_ptr: [*]u8, dst_stride: usize, row_bytes: usize, dst_h: usize) void {
    for (0..dst_h) |y| {
        @memset((dst_ptr + y * dst_stride)[0..row_bytes], 0);
    }
}

pub fn cropPlane(
    src_ptr: [*]const u8,
    src_stride: usize,
    dst_ptr: [*]u8,
    dst_stride: usize,
    x_off_bytes: usize,
    y_off: usize,
    copy_bytes: usize,
    dst_h: usize,
) void {
    for (0..dst_h) |y| {
        @memcpy(
            (dst_ptr + y * dst_stride)[0..copy_bytes],
            (src_ptr + (y_off + y) * src_stride + x_off_bytes)[0..copy_bytes],
        );
    }
}

test "mirrorIndex covers boundaries, negative offsets, and pad > src_dim" {
    try std.testing.expectEqual(@as(usize, 0), mirrorIndex(-5, 1));
    try std.testing.expectEqual(@as(usize, 0), mirrorIndex(0, 1));
    try std.testing.expectEqual(@as(usize, 0), mirrorIndex(7, 1));

    // len = 3: period = 6 -> [..., 2, 1, 0 | 0, 1, 2 | 2, 1, 0, 0, 1, 2, ...]
    const expected = [_]usize{ 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0, 0, 1, 2, 2 };
    for (expected, 0..) |want, i| {
        const idx: isize = @as(isize, @intCast(i)) - 5;
        try std.testing.expectEqual(want, mirrorIndex(idx, 3));
    }
}

test "computeAlignedDim and computeOffsets with subsampling" {
    try std.testing.expectEqual(@as(usize, 16), try computeAlignedDim(13, 8, 1));
    try std.testing.expectEqual(@as(usize, 18), try computeAlignedDim(13, 3, 1));
    try std.testing.expectEqual(@as(usize, 16), try computeAlignedDim(16, 4, 2));

    const max_c_int: usize = std.math.maxInt(c_int);
    try std.testing.expectError(error.Overflow, computeAlignedDim(max_c_int, 2, 0));
    try std.testing.expectError(error.Overflow, computeAlignedDim(100, max_c_int, 1));
    try std.testing.expectError(error.Overflow, computeAlignedDim(100, std.math.maxInt(usize), 1));
    try std.testing.expectError(error.Overflow, computeAlignedDim(std.math.maxInt(usize), 4, 0));
    try std.testing.expectError(error.Overflow, computeAlignedDim(100, 0, 0));

    // 4:2:0 center alignment rounds pad_l and pad_t down to even multiples.
    const off_420 = computeOffsets(10, 6, 16, 12, 1, 1, .center);
    try std.testing.expectEqual(@as(usize, 2), off_420.pad_l);
    try std.testing.expectEqual(@as(usize, 4), off_420.pad_r);
    try std.testing.expectEqual(@as(usize, 2), off_420.pad_t);
    try std.testing.expectEqual(@as(usize, 4), off_420.pad_b);

    const off_tl = computeOffsets(10, 6, 16, 12, 1, 1, .top_left);
    try std.testing.expectEqual(@as(usize, 0), off_tl.pad_l);
    try std.testing.expectEqual(@as(usize, 6), off_tl.pad_r);
    try std.testing.expectEqual(@as(usize, 0), off_tl.pad_t);
    try std.testing.expectEqual(@as(usize, 6), off_tl.pad_b);
}

fn verifyPadMatchesReference(
    comptime T: type,
    src_w: usize,
    src_h: usize,
    dst_w: usize,
    dst_h: usize,
    pad_l: usize,
    pad_t: usize,
    src_extra_elems: usize,
    dst_extra_elems: usize,
    mode: PadMode,
    fill: f64,
) !void {
    const allocator = std.testing.allocator;
    const src_pitch = src_w + src_extra_elems;
    const dst_pitch = dst_w + dst_extra_elems;

    const src = try allocator.alloc(T, src_pitch * src_h);
    defer allocator.free(src);
    @memset(src, @as(T, @floatCast(-99.0)));

    for (0..src_h) |y| {
        for (0..src_w) |x| {
            src[y * src_pitch + x] = @floatCast(@as(f64, @floatFromInt(y * 100 + x + 1)) * 0.25);
        }
    }

    const dst = try allocator.alloc(T, dst_pitch * dst_h);
    defer allocator.free(dst);
    const sentinel: T = @floatCast(-77.5);
    @memset(dst, sentinel);

    padPlane(
        T,
        @ptrCast(src.ptr),
        src_pitch * @sizeOf(T),
        src_w,
        src_h,
        @ptrCast(dst.ptr),
        dst_pitch * @sizeOf(T),
        dst_w,
        dst_h,
        pad_l,
        pad_t,
        mode,
        fill,
    );

    const fill_val: T = @floatCast(fill);
    for (0..dst_h) |y| {
        for (0..dst_w) |x| {
            const rel_x: isize = @as(isize, @intCast(x)) - @as(isize, @intCast(pad_l));
            const rel_y: isize = @as(isize, @intCast(y)) - @as(isize, @intCast(pad_t));
            const want: T = switch (mode) {
                .constant => if (rel_x < 0 or rel_x >= @as(isize, @intCast(src_w)) or
                    rel_y < 0 or rel_y >= @as(isize, @intCast(src_h)))
                    fill_val
                else
                    src[@as(usize, @intCast(rel_y)) * src_pitch + @as(usize, @intCast(rel_x))],
                .repeat => src[repeatIndex(rel_y, src_h) * src_pitch + repeatIndex(rel_x, src_w)],
                .mirror => src[mirrorIndex(rel_y, src_h) * src_pitch + mirrorIndex(rel_x, src_w)],
            };
            try std.testing.expectEqual(want, dst[y * dst_pitch + x]);
        }
        // Stride padding bytes must remain untouched.
        for (dst_w..dst_pitch) |x| {
            try std.testing.expectEqual(sentinel, dst[y * dst_pitch + x]);
        }
    }
}

test "padPlane f32 and f16 across all modes, alignments, strides, and pad > src_dim" {
    inline for (.{ f16, f32 }) |T| {
        inline for (.{ PadMode.constant, PadMode.mirror, PadMode.repeat }) |mode| {
            // top_left with non-trivial strides
            try verifyPadMatchesReference(T, 4, 3, 7, 6, 0, 0, 3, 5, mode, 0.5);
            // center alignment
            try verifyPadMatchesReference(T, 4, 3, 10, 9, 3, 3, 2, 4, mode, -1.25);
            // pad > src_dim on all four sides (multi-period reflection for mirror)
            try verifyPadMatchesReference(T, 3, 2, 13, 10, 5, 4, 1, 3, mode, 2.0);
            // 1x1 source edge case
            try verifyPadMatchesReference(T, 1, 1, 5, 5, 2, 2, 4, 2, mode, 0.0);
            // No-op pad (src == dst)
            try verifyPadMatchesReference(T, 4, 4, 4, 4, 0, 0, 2, 6, mode, 1.0);
        }
    }
}

test "padPlane with 4:2:0 subsampled luma + chroma offsets" {
    const off = computeOffsets(6, 4, 12, 10, 1, 1, .center);
    // Luma plane
    try verifyPadMatchesReference(f32, 6, 4, 12, 10, off.pad_l, off.pad_t, 4, 4, .mirror, 0.0);
    // Chroma plane (half dims and shifted offsets)
    try verifyPadMatchesReference(f32, 3, 2, 6, 5, off.pad_l >> 1, off.pad_t >> 1, 5, 3, .mirror, 0.0);
    try verifyPadMatchesReference(f16, 3, 2, 6, 5, off.pad_l >> 1, off.pad_t >> 1, 3, 7, .repeat, 0.0);
}
