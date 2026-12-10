const std = @import("std");
const vapoursynth = @import("vapoursynth");

const vs = vapoursynth.vapoursynth4;
const ZAPI = vapoursynth.ZAPI;

const util = @import("util.zig");
const pad = @import("pad.zig");

const allocator = std.heap.c_allocator;

pub const args = "clip:vnode;prop_prefix:data:opt;";
pub const return_type = "clip:vnode;";

const UnpadKeys = struct {
    buf: []u8,
    target: [:0]const u8,
    orig_width: [:0]const u8,
    orig_height: [:0]const u8,
    padded_width: [:0]const u8,
    padded_height: [:0]const u8,
    pad_left: [:0]const u8,
    pad_top: [:0]const u8,

    const suffixes = .{
        .{ "target", "Target" },
        .{ "orig_width", "OrigWidth" },
        .{ "orig_height", "OrigHeight" },
        .{ "padded_width", "PaddedWidth" },
        .{ "padded_height", "PaddedHeight" },
        .{ "pad_left", "PadLeft" },
        .{ "pad_top", "PadTop" },
    };

    fn init(prefix: []const u8) !UnpadKeys {
        return util.initPrefixedKeys(UnpadKeys, allocator, prefix, suffixes);
    }

    fn deinit(self: *const UnpadKeys) void {
        allocator.free(self.buf);
    }
};

const UnpadData = struct {
    vi: vs.VideoInfo,
    clip: *vs.Node,
    keys: UnpadKeys,

    pub fn deinit(self: *UnpadData, zapi: *const ZAPI) void {
        zapi.freeNode(self.clip);
        self.keys.deinit();
        allocator.destroy(self);
    }
};

fn readIntProp(zapi: *const ZAPI, map: ?*const vs.Map, key: [:0]const u8) error{WrongType}!?i64 {
    var err: vs.MapPropertyError = .Success;
    const val = zapi.mapGetInt(map, key, 0, &err);
    return switch (err) {
        .Success => val,
        .Unset => null,
        else => error.WrongType,
    };
}

fn failFrame(zapi: *const ZAPI, msg: [:0]const u8) ?*const vs.Frame {
    zapi.setFilterError(msg);
    return null;
}

fn unpadGetFrame(
    n: c_int,
    activation_reason: vs.ActivationReason,
    instance_data: ?*anyopaque,
    _: *?*anyopaque,
    frame_ctx: ?*vs.FrameContext,
    core: ?*vs.Core,
    vsapi: *const vs.API,
) callconv(.c) ?*const vs.Frame {
    const d: *const UnpadData = @ptrCast(@alignCast(instance_data.?));
    const zapi = ZAPI.init(vsapi, core, frame_ctx);

    if (activation_reason == .Initial) {
        zapi.requestFrameFilter(n, d.clip);
        return null;
    }

    if (activation_reason == .AllFramesReady) {
        const src_raw = zapi.getFrameFilter(n, d.clip) orelse {
            return failFrame(&zapi, "Unpad: failed to fetch source frame");
        };
        const src = ZAPI.ZFrame(*const vs.Frame).init(&zapi, src_raw);
        var src_owned = true;
        defer if (src_owned) src.deinit();

        const p_map = src.getPropertiesRO().map;
        const target = readIntProp(&zapi, p_map, d.keys.target) catch {
            return failFrame(&zapi, "Unpad: Target property must be an integer");
        };
        if (target != null and target.? == 0) {
            src_owned = false;
            return src.frame;
        }

        const prop_err = "Unpad: padding properties must be integers";
        const orig_w = (readIntProp(&zapi, p_map, d.keys.orig_width) catch return failFrame(&zapi, prop_err)) orelse {
            src_owned = false;
            return src.frame;
        };
        const orig_h = (readIntProp(&zapi, p_map, d.keys.orig_height) catch return failFrame(&zapi, prop_err)) orelse {
            src_owned = false;
            return src.frame;
        };
        const padded_w = (readIntProp(&zapi, p_map, d.keys.padded_width) catch return failFrame(&zapi, prop_err)) orelse {
            src_owned = false;
            return src.frame;
        };
        const padded_h = (readIntProp(&zapi, p_map, d.keys.padded_height) catch return failFrame(&zapi, prop_err)) orelse {
            src_owned = false;
            return src.frame;
        };
        const pad_l = (readIntProp(&zapi, p_map, d.keys.pad_left) catch return failFrame(&zapi, prop_err)) orelse {
            src_owned = false;
            return src.frame;
        };
        const pad_t = (readIntProp(&zapi, p_map, d.keys.pad_top) catch return failFrame(&zapi, prop_err)) orelse {
            src_owned = false;
            return src.frame;
        };

        if (orig_w <= 0 or orig_h <= 0 or padded_w <= 0 or padded_h <= 0) {
            src_owned = false;
            return src.frame;
        }
        if (pad_l < 0 or pad_t < 0) {
            return failFrame(&zapi, "Unpad: PadLeft/PadTop must be non-negative");
        }
        // Validate pre-scale bounds before multiplying by scale_w/scale_h to prevent i64 overflow.
        if (orig_w > padded_w or pad_l > padded_w - orig_w or orig_h > padded_h or pad_t > padded_h - orig_h) {
            return failFrame(&zapi, "Unpad: computed crop region exceeds frame bounds");
        }

        const frame_w: i64 = src.getWidthSigned(0);
        const frame_h: i64 = src.getHeightSigned(0);
        if (@rem(frame_w, padded_w) != 0 or @rem(frame_h, padded_h) != 0) {
            return failFrame(&zapi, "Unpad: frame dimensions must be an integer multiple of PaddedWidth/PaddedHeight");
        }

        const scale_w = @divExact(frame_w, padded_w);
        const scale_h = @divExact(frame_h, padded_h);
        const crop_x = pad_l * scale_w;
        const crop_y = pad_t * scale_h;
        const out_w = orig_w * scale_w;
        const out_h = orig_h * scale_h;

        const fmt = zapi.getVideoFrameFormat(src.frame);
        const step_w: i64 = @as(i64, 1) << @intCast(fmt.subSamplingW);
        const step_h: i64 = @as(i64, 1) << @intCast(fmt.subSamplingH);
        if (@rem(crop_x, step_w) != 0 or @rem(crop_y, step_h) != 0 or
            @rem(out_w, step_w) != 0 or @rem(out_h, step_h) != 0)
        {
            return failFrame(&zapi, "Unpad: crop coordinates are not aligned to chroma subsampling");
        }

        if (crop_x == 0 and crop_y == 0 and out_w == frame_w and out_h == frame_h) {
            src_owned = false;
            return src.frame;
        }

        const dst = src.newVideoFrame3(.{ .format = fmt, .width = @intCast(out_w), .height = @intCast(out_h) });
        const bps: usize = @intCast(fmt.bytesPerSample);
        const sub_w_chroma: u6 = @intCast(fmt.subSamplingW);
        const sub_h_chroma: u6 = @intCast(fmt.subSamplingH);

        for (0..@intCast(fmt.numPlanes)) |p| {
            const pi: i32 = @intCast(p);
            const sub_w: u6 = if (p > 0) sub_w_chroma else 0;
            const sub_h: u6 = if (p > 0) sub_h_chroma else 0;
            const p_crop_x: usize = @intCast(crop_x >> sub_w);
            const p_crop_y: usize = @intCast(crop_y >> sub_h);
            const p_out_w: usize = @intCast(out_w >> sub_w);
            const p_out_h: usize = @intCast(out_h >> sub_h);

            pad.cropPlane(
                zapi.getReadPtr(src.frame, pi),
                src.getStride(p),
                zapi.getWritePtr(dst.frame, pi),
                dst.getStride(p),
                p_crop_x * bps,
                p_crop_y,
                p_out_w * bps,
                p_out_h,
            );
        }
        return dst.frame;
    }

    return null;
}

fn createImpl(zapi: *const ZAPI, map_in: *const ZAPI.ZMap(?*const vs.Map), map_out: *const ZAPI.ZMap(?*vs.Map)) util.CreateError!void {
    const clip, const src_vi = map_in.getNodeVi("clip") orelse {
        return util.fail(map_out, "Unpad: failed to retrieve input clip");
    };
    errdefer zapi.freeNode(clip);

    if (!util.isValidFloatFormat(&src_vi.format)) {
        return util.fail(map_out, "Unpad: only 16-bit and 32-bit float formats are supported");
    }

    const prefix = util.getMapData(zapi, map_in.map, "prop_prefix", "RB_");
    const keys = UnpadKeys.init(prefix) catch |err| switch (err) {
        error.InvalidPropName => return util.fail(map_out, "Unpad: invalid property name from 'prop_prefix'"),
        error.OutOfMemory => return error.OutOfMemory,
    };
    errdefer keys.deinit();

    const data = try allocator.create(UnpadData);
    var out_vi = src_vi.*;
    out_vi.width = 0;
    out_vi.height = 0;

    data.* = .{
        .vi = out_vi,
        .clip = clip,
        .keys = keys,
    };

    const deps = [_]vs.FilterDependency{
        .{ .source = clip, .requestPattern = .StrictSpatial },
    };

    zapi.createVideoFilter(map_out.map, "Unpad", &data.vi, unpadGetFrame, util.makeFree(UnpadData), .Parallel, &deps, data);
}

pub const create = util.makeCreate("Unpad", createImpl);
