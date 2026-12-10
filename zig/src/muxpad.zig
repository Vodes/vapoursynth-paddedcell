const std = @import("std");
const vapoursynth = @import("vapoursynth");

const vs = vapoursynth.vapoursynth4;
const vsh = vapoursynth.vshelper;
const ZAPI = vapoursynth.ZAPI;

const util = @import("util.zig");
const ranges_mod = @import("ranges.zig");
const pad = @import("pad.zig");

const allocator = std.heap.c_allocator;

pub const args =
    "clips:vnode[];ranges:int[]:opt:empty;prop_src:vnode:opt;prop:data:opt;" ++
    "width:int:opt;height:int:opt;mod:int:opt;mod_w:int:opt;mod_h:int:opt;" ++
    "mode:int:opt;align:int:opt;fill:float:opt;" ++
    "src_left:float[]:opt;src_top:float[]:opt;src_width:float[]:opt;src_height:float[]:opt;" ++
    "prop_prefix:data:opt;";

pub const return_type = "clip:vnode;";

const ClipEntry = struct {
    node: *vs.Node,
    width: usize,
    height: usize,
    offsets: pad.PadOffsets,
    src_left: f64,
    src_top: f64,
    src_width: f64,
    src_height: f64,
};

const PropKeys = struct {
    buf: []u8,
    target: [:0]const u8,
    orig_width: [:0]const u8,
    orig_height: [:0]const u8,
    padded_width: [:0]const u8,
    padded_height: [:0]const u8,
    pad_left: [:0]const u8,
    pad_right: [:0]const u8,
    pad_top: [:0]const u8,
    pad_bottom: [:0]const u8,
    src_left: [:0]const u8,
    src_top: [:0]const u8,
    src_width: [:0]const u8,
    src_height: [:0]const u8,

    const suffixes = .{
        .{ "target", "Target" },
        .{ "orig_width", "OrigWidth" },
        .{ "orig_height", "OrigHeight" },
        .{ "padded_width", "PaddedWidth" },
        .{ "padded_height", "PaddedHeight" },
        .{ "pad_left", "PadLeft" },
        .{ "pad_right", "PadRight" },
        .{ "pad_top", "PadTop" },
        .{ "pad_bottom", "PadBottom" },
        .{ "src_left", "SrcLeft" },
        .{ "src_top", "SrcTop" },
        .{ "src_width", "SrcWidth" },
        .{ "src_height", "SrcHeight" },
    };

    fn init(prefix: []const u8) !PropKeys {
        return util.initPrefixedKeys(PropKeys, allocator, prefix, suffixes);
    }

    fn deinit(self: *const PropKeys) void {
        allocator.free(self.buf);
    }
};

const MuxPadData = struct {
    vi: vs.VideoInfo,
    clips: []ClipEntry,
    source: util.TargetSource,
    keys: PropKeys,
    mode: pad.PadMode,
    fill: f64,
    dst_w: usize,
    dst_h: usize,

    pub fn deinit(self: *MuxPadData, zapi: *const ZAPI) void {
        for (self.clips) |c| zapi.freeNode(c.node);
        allocator.free(self.clips);
        self.source.deinit(allocator, zapi);
        self.keys.deinit();
        allocator.destroy(self);
    }
};

fn writeProps(d: *const MuxPadData, dst: *const ZAPI.ZFrame(*vs.Frame), target: usize) void {
    const props = dst.getPropertiesRW();
    const clip: ?*const ClipEntry = if (target > 0) &d.clips[target - 1] else null;
    const offsets: pad.PadOffsets = if (clip) |c| c.offsets else .{
        .pad_l = 0,
        .pad_r = d.dst_w,
        .pad_t = 0,
        .pad_b = d.dst_h,
    };

    props.setInt(d.keys.target, @intCast(target), .Replace);
    props.setInt(d.keys.orig_width, @intCast(if (clip) |c| c.width else 0), .Replace);
    props.setInt(d.keys.orig_height, @intCast(if (clip) |c| c.height else 0), .Replace);
    props.setInt(d.keys.padded_width, @intCast(d.dst_w), .Replace);
    props.setInt(d.keys.padded_height, @intCast(d.dst_h), .Replace);
    props.setInt(d.keys.pad_left, @intCast(offsets.pad_l), .Replace);
    props.setInt(d.keys.pad_right, @intCast(offsets.pad_r), .Replace);
    props.setInt(d.keys.pad_top, @intCast(offsets.pad_t), .Replace);
    props.setInt(d.keys.pad_bottom, @intCast(offsets.pad_b), .Replace);
    props.setFloat(d.keys.src_left, if (clip) |c| c.src_left else 0.0, .Replace);
    props.setFloat(d.keys.src_top, if (clip) |c| c.src_top else 0.0, .Replace);
    props.setFloat(d.keys.src_width, if (clip) |c| c.src_width else 0.0, .Replace);
    props.setFloat(d.keys.src_height, if (clip) |c| c.src_height else 0.0, .Replace);
}

fn makeUnassignedFrame(d: *const MuxPadData, zapi: *const ZAPI) *const vs.Frame {
    const dst = zapi.initZFrameFromVi(&d.vi, null);
    const bps: usize = @intCast(d.vi.format.bytesPerSample);
    for (0..@intCast(d.vi.format.numPlanes)) |p| {
        const w, const h, const stride = dst.getDimensions(p);
        pad.zeroPlane(zapi.getWritePtr(dst.frame, @intCast(p)), stride, @as(usize, w) * bps, h);
    }
    writeProps(d, &dst, 0);
    return dst.frame;
}

fn makeActiveFrame(
    d: *const MuxPadData,
    target: usize,
    src: *const ZAPI.ZFrame(*const vs.Frame),
    zapi: *const ZAPI,
) *const vs.Frame {
    const clip = &d.clips[target - 1];
    const dst = zapi.initZFrameFromVi(&d.vi, src.frame);

    const sub_w_chroma: u5 = @intCast(d.vi.format.subSamplingW);
    const sub_h_chroma: u5 = @intCast(d.vi.format.subSamplingH);
    const is_f16 = d.vi.format.bytesPerSample == 2;

    for (0..@intCast(d.vi.format.numPlanes)) |p| {
        const pi: i32 = @intCast(p);
        const sub_w: u5 = if (p > 0) sub_w_chroma else 0;
        const sub_h: u5 = if (p > 0) sub_h_chroma else 0;
        const p_pad_l = clip.offsets.pad_l >> sub_w;
        const p_pad_t = clip.offsets.pad_t >> sub_h;

        const src_w, const src_h, const src_stride = src.getDimensions(p);
        const dst_w, const dst_h, const dst_stride = dst.getDimensions(p);
        const src_ptr = zapi.getReadPtr(src.frame, pi);
        const dst_ptr = zapi.getWritePtr(dst.frame, pi);

        if (is_f16) {
            pad.padPlane(f16, src_ptr, src_stride, src_w, src_h, dst_ptr, dst_stride, dst_w, dst_h, p_pad_l, p_pad_t, d.mode, d.fill);
        } else {
            pad.padPlane(f32, src_ptr, src_stride, src_w, src_h, dst_ptr, dst_stride, dst_w, dst_h, p_pad_l, p_pad_t, d.mode, d.fill);
        }
    }

    writeProps(d, &dst, target);
    return dst.frame;
}

fn muxpadGetFrame(
    n: c_int,
    activation_reason: vs.ActivationReason,
    instance_data: ?*anyopaque,
    frame_data: *?*anyopaque,
    frame_ctx: ?*vs.FrameContext,
    core: ?*vs.Core,
    vsapi: *const vs.API,
) callconv(.c) ?*const vs.Frame {
    const d: *const MuxPadData = @ptrCast(@alignCast(instance_data.?));
    const zapi = ZAPI.init(vsapi, core, frame_ctx);

    if (activation_reason == .Initial) {
        switch (d.source) {
            .prop => |ps| {
                frame_data.* = null;
                zapi.requestFrameFilter(n, ps.node);
            },
            .ranges => |r| {
                const target = ranges_mod.lookup(r, n);
                if (target == 0) return makeUnassignedFrame(d, &zapi);
                zapi.requestFrameFilter(n, d.clips[target - 1].node);
            },
        }
        return null;
    }

    if (activation_reason == .AllFramesReady) {
        const target: usize = switch (d.source) {
            .prop => |ps| blk: {
                if (frame_data.* == null) {
                    const pf_raw = zapi.getFrameFilter(n, ps.node) orelse {
                        zapi.setFilterError("MuxPad: failed to fetch prop_src frame");
                        return null;
                    };
                    const pf = ZAPI.ZFrame(*const vs.Frame).init(&zapi, pf_raw);
                    defer pf.deinit();

                    const t = util.readTargetProp(&zapi, pf.getPropertiesRO().map, ps.prop_name, d.clips.len) catch |err| {
                        zapi.setFilterError(util.targetErrorMessage("MuxPad", err));
                        return null;
                    };
                    if (t == 0) return makeUnassignedFrame(d, &zapi);

                    const node = d.clips[t - 1].node;
                    if (node == ps.node) return makeActiveFrame(d, t, &pf, &zapi);

                    // Non-null pointer tag (target + 1) marks stage 2 without heap allocation.
                    frame_data.* = @ptrFromInt(t + 1);
                    zapi.requestFrameFilter(n, node);
                    return null;
                }
                break :blk @intFromPtr(frame_data.*) - 1;
            },
            .ranges => |r| ranges_mod.lookup(r, n),
        };

        const src_raw = zapi.getFrameFilter(n, d.clips[target - 1].node) orelse {
            zapi.setFilterError("MuxPad: failed to fetch target frame");
            return null;
        };
        const src = ZAPI.ZFrame(*const vs.Frame).init(&zapi, src_raw);
        defer src.deinit();
        return makeActiveFrame(d, target, &src, &zapi);
    }

    return null;
}

fn createImpl(zapi: *const ZAPI, map_in: *const ZAPI.ZMap(?*const vs.Map), map_out: *const ZAPI.ZMap(?*vs.Map)) util.CreateError!void {
    const num_clips_raw = zapi.mapNumElements(map_in.map, "clips");
    if (num_clips_raw <= 0) return util.fail(map_out, "MuxPad: at least one clip is required");
    const num_clips: usize = @intCast(num_clips_raw);

    const max_c_int: i64 = std.math.maxInt(c_int);
    const mod_val = map_in.getInt(i64, "mod") orelse 1;
    if (mod_val < 1 or mod_val > max_c_int) return util.fail(map_out, "MuxPad: mod must be between 1 and INT_MAX");

    const mod_w_val = map_in.getInt(i64, "mod_w") orelse mod_val;
    const mod_h_val = map_in.getInt(i64, "mod_h") orelse mod_val;
    if (mod_w_val < 1 or mod_w_val > max_c_int or mod_h_val < 1 or mod_h_val > max_c_int) {
        return util.fail(map_out, "MuxPad: mod_w and mod_h must be between 1 and INT_MAX");
    }

    const mode: pad.PadMode = switch (map_in.getInt(i64, "mode") orelse 1) {
        0 => .constant,
        1 => .mirror,
        2 => .repeat,
        else => return util.fail(map_out, "MuxPad: mode must be 0 (constant), 1 (mirror), or 2 (repeat)"),
    };

    const pad_align: pad.PadAlign = switch (map_in.getInt(i64, "align") orelse 0) {
        0 => .top_left,
        1 => .center,
        else => return util.fail(map_out, "MuxPad: align must be 0 (top_left) or 1 (center)"),
    };

    const fill = map_in.getFloat(f64, "fill") orelse 0.0;

    const opt_float_keys = [_][:0]const u8{ "src_left", "src_top", "src_width", "src_height" };
    var opt_float_ptrs = [_]?[*]const f64{ null, null, null, null };
    for (opt_float_keys, 0..) |key, idx| {
        const count = zapi.mapNumElements(map_in.map, key);
        if (count >= 0) {
            if (@as(usize, @intCast(count)) != num_clips) {
                return util.fail(map_out, "MuxPad: src_left/src_top/src_width/src_height length must match clips length");
            }
            var err: vs.MapPropertyError = .Success;
            const ptr = zapi.mapGetFloatArray(map_in.map, key, &err);
            if (err != .Success or ptr == null) {
                return util.fail(map_out, "MuxPad: failed to read src_left/src_top/src_width/src_height array");
            }
            opt_float_ptrs[idx] = ptr;
        }
    }

    const clips = try allocator.alloc(ClipEntry, num_clips);
    var acquired_clips: usize = 0;
    errdefer {
        for (0..acquired_clips) |j| zapi.freeNode(clips[j].node);
        allocator.free(clips);
    }

    var ref_vi: vs.VideoInfo = undefined;
    var max_w: usize = 0;
    var max_h: usize = 0;

    for (0..num_clips) |i| {
        var err: vs.MapPropertyError = .Success;
        const node = zapi.mapGetNode(map_in.map, "clips", @intCast(i), &err) orelse {
            return util.fail(map_out, "MuxPad: failed to retrieve clip");
        };
        clips[i].node = node;
        acquired_clips = i + 1;

        const vi = zapi.getVideoInfo(node);
        if (!util.isValidFloatFormat(&vi.format)) {
            return util.fail(map_out, "MuxPad: only 16-bit and 32-bit float formats are supported");
        }
        if (vi.width <= 0 or vi.height <= 0) {
            return util.fail(map_out, "MuxPad: all clips must have constant dimensions");
        }
        if (vi.numFrames <= 0) {
            return util.fail(map_out, "MuxPad: all clips must have numFrames > 0");
        }
        if (i == 0) {
            ref_vi = vi.*;
        } else {
            if (!vsh.isSameVideoFormat(&ref_vi.format, &vi.format)) {
                return util.fail(map_out, "MuxPad: all clips must have identical format");
            }
            if (vi.numFrames != ref_vi.numFrames) {
                return util.fail(map_out, "MuxPad: all clips must have identical numFrames");
            }
        }

        const w: usize = @intCast(vi.width);
        const h: usize = @intCast(vi.height);
        max_w = @max(max_w, w);
        max_h = @max(max_h, h);

        clips[i].width = w;
        clips[i].height = h;
        clips[i].src_left = if (opt_float_ptrs[0]) |p| p[i] else 0.0;
        clips[i].src_top = if (opt_float_ptrs[1]) |p| p[i] else 0.0;
        clips[i].src_width = if (opt_float_ptrs[2]) |p| p[i] else @floatFromInt(w);
        clips[i].src_height = if (opt_float_ptrs[3]) |p| p[i] else @floatFromInt(h);
    }

    const sub_w: u5 = @intCast(ref_vi.format.subSamplingW);
    const sub_h: u5 = @intCast(ref_vi.format.subSamplingH);
    const step_w: i64 = @as(i64, 1) << sub_w;
    const step_h: i64 = @as(i64, 1) << sub_h;

    const dst_w: usize = if (map_in.getInt(i64, "width")) |w_in| blk: {
        if (w_in < @as(i64, @intCast(max_w)) or w_in > max_c_int or @rem(w_in, step_w) != 0) {
            return util.fail(map_out, "MuxPad: width must be >= max clip width and divisible by subsampling");
        }
        break :blk @intCast(w_in);
    } else pad.computeAlignedDim(max_w, @intCast(mod_w_val), sub_w) catch {
        return util.fail(map_out, "MuxPad: computed output dimensions exceed 32-bit limit");
    };

    const dst_h: usize = if (map_in.getInt(i64, "height")) |h_in| blk: {
        if (h_in < @as(i64, @intCast(max_h)) or h_in > max_c_int or @rem(h_in, step_h) != 0) {
            return util.fail(map_out, "MuxPad: height must be >= max clip height and divisible by subsampling");
        }
        break :blk @intCast(h_in);
    } else pad.computeAlignedDim(max_h, @intCast(mod_h_val), sub_h) catch {
        return util.fail(map_out, "MuxPad: computed output dimensions exceed 32-bit limit");
    };

    for (clips) |*c| {
        c.offsets = pad.computeOffsets(c.width, c.height, dst_w, dst_h, sub_w, sub_h, pad_align);
    }

    const source = try util.TargetSource.init("MuxPad", allocator, zapi, map_in, map_out, num_clips, ref_vi.numFrames);
    errdefer source.deinit(allocator, zapi);

    const prefix = util.getMapData(zapi, map_in.map, "prop_prefix", "RB_");
    const keys = PropKeys.init(prefix) catch |err| switch (err) {
        error.InvalidPropName => return util.fail(map_out, "MuxPad: invalid property name from 'prop_prefix'"),
        error.OutOfMemory => return error.OutOfMemory,
    };
    errdefer keys.deinit();

    const deps = try util.buildDeps(allocator, zapi, clips, .{
        .source = source,
        .ref_num_frames = ref_vi.numFrames,
        .clip_pattern = .NoFrameReuse,
    });
    defer allocator.free(deps);

    const data = try allocator.create(MuxPadData);
    var out_vi = ref_vi;
    out_vi.width = @intCast(dst_w);
    out_vi.height = @intCast(dst_h);

    data.* = .{
        .vi = out_vi,
        .clips = clips,
        .source = source,
        .keys = keys,
        .mode = mode,
        .fill = fill,
        .dst_w = dst_w,
        .dst_h = dst_h,
    };

    zapi.createVideoFilter(map_out.map, "MuxPad", &data.vi, muxpadGetFrame, util.makeFree(MuxPadData), .Parallel, deps, data);
}

pub const create = util.makeCreate("MuxPad", createImpl);
