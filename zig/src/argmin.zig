const std = @import("std");
const vapoursynth = @import("vapoursynth");

const vs = vapoursynth.vapoursynth4;
const ZAPI = vapoursynth.ZAPI;

const util = @import("util.zig");

const allocator = std.heap.c_allocator;

pub const args = "clips:vnode[];prop:data:opt;out_prop:data:opt;thr:float:opt;strict_tie:int:opt;";
pub const return_type = "clip:vnode;";

const ArgMinData = struct {
    vi: vs.VideoInfo,
    clips: []*vs.Node,
    prop_name: [:0]u8,
    out_prop_name: [:0]u8,
    thr: ?f64,
    strict_tie: bool,

    pub fn deinit(self: *ArgMinData, zapi: *const ZAPI) void {
        for (self.clips) |c| zapi.freeNode(c);
        allocator.free(self.clips);
        allocator.free(self.prop_name);
        allocator.free(self.out_prop_name);
        allocator.destroy(self);
    }
};

fn argminGetFrame(
    n: c_int,
    activation_reason: vs.ActivationReason,
    instance_data: ?*anyopaque,
    _: *?*anyopaque,
    frame_ctx: ?*vs.FrameContext,
    core: ?*vs.Core,
    vsapi: *const vs.API,
) callconv(.c) ?*const vs.Frame {
    const d: *const ArgMinData = @ptrCast(@alignCast(instance_data.?));
    const zapi = ZAPI.init(vsapi, core, frame_ctx);

    if (activation_reason == .Initial) {
        for (d.clips) |c| zapi.requestFrameFilter(n, c);
        return null;
    }

    if (activation_reason == .AllFramesReady) {
        var best_val: f64 = 0.0;
        var best_idx: usize = 0;
        var tie_count: usize = 0;

        for (d.clips, 0..) |c, i| {
            const f_raw = zapi.getFrameFilter(n, c) orelse {
                zapi.setFilterError("ArgMin: failed to fetch input frame");
                return null;
            };
            const f = ZAPI.ZFrame(*const vs.Frame).init(&zapi, f_raw);
            defer f.deinit();

            const p_map = f.getPropertiesRO();
            var err: vs.MapPropertyError = .Success;
            const val: f64 = switch (p_map.getType(d.prop_name)) {
                .Float => zapi.mapGetFloat(p_map.map, d.prop_name, 0, &err),
                .Int => @floatFromInt(zapi.mapGetInt(p_map.map, d.prop_name, 0, &err)),
                else => {
                    zapi.setFilterError("ArgMin: missing or non-numeric property on input frame");
                    return null;
                },
            };

            if (err != .Success or std.math.isNan(val)) {
                zapi.setFilterError("ArgMin: property is missing or NaN");
                return null;
            }

            if (i == 0 or val < best_val) {
                best_val = val;
                best_idx = i + 1;
                tie_count = 1;
            } else if (val == best_val) {
                tie_count += 1;
            }
        }

        const exceeds_thr = if (d.thr) |t| best_val > t else false;
        const winner: i64 = if (exceeds_thr or (d.strict_tie and tie_count > 1)) 0 else @intCast(best_idx);

        const dst = zapi.initZFrameFromVi(&d.vi, null);
        dst.getWriteSlice(0)[0] = 0;
        const dst_props = dst.getPropertiesRW();
        dst_props.setInt(d.out_prop_name, winner, .Replace);
        dst_props.setFloat("RB_MinError", best_val, .Replace);
        return dst.frame;
    }

    return null;
}

fn createImpl(zapi: *const ZAPI, map_in: *const ZAPI.ZMap(?*const vs.Map), map_out: *const ZAPI.ZMap(?*vs.Map)) util.CreateError!void {
    const num_clips_raw = zapi.mapNumElements(map_in.map, "clips");
    if (num_clips_raw <= 0) return util.fail(map_out, "ArgMin: at least one clip is required");
    const num_clips: usize = @intCast(num_clips_raw);

    const thr = map_in.getFloat(f64, "thr");
    if (thr) |t| {
        if (std.math.isNan(t)) return util.fail(map_out, "ArgMin: thr must not be NaN");
    }

    const strict_tie = map_in.getBool("strict_tie") orelse false;

    const clips = try allocator.alloc(*vs.Node, num_clips);
    var acquired_clips: usize = 0;
    errdefer {
        for (0..acquired_clips) |j| zapi.freeNode(clips[j]);
        allocator.free(clips);
    }

    var first_vi: vs.VideoInfo = undefined;
    for (0..num_clips) |i| {
        var err: vs.MapPropertyError = .Success;
        const node = zapi.mapGetNode(map_in.map, "clips", @intCast(i), &err) orelse {
            return util.fail(map_out, "ArgMin: failed to retrieve clip");
        };
        clips[i] = node;
        acquired_clips = i + 1;

        const vi = zapi.getVideoInfo(node);
        if (vi.numFrames <= 0) return util.fail(map_out, "ArgMin: all clips must have numFrames > 0");
        if (i == 0) {
            first_vi = vi.*;
        } else if (vi.numFrames != first_vi.numFrames) {
            return util.fail(map_out, "ArgMin: all clips must have identical numFrames");
        }
    }

    var out_vi: vs.VideoInfo = .{
        .fpsNum = first_vi.fpsNum,
        .fpsDen = first_vi.fpsDen,
        .width = 1,
        .height = 1,
        .numFrames = first_vi.numFrames,
    };
    if (zapi.getVideoFormatByID(&out_vi.format, .Gray8) == 0) {
        return util.fail(map_out, "ArgMin: failed to query Gray8 format");
    }

    const prop_name = try util.dupePropName(
        allocator,
        zapi,
        map_in.map,
        map_out,
        "prop",
        "PlaneStatsAverage",
        "ArgMin: invalid property name for 'prop'",
    );
    errdefer allocator.free(prop_name);

    const out_prop_name = try util.dupePropName(
        allocator,
        zapi,
        map_in.map,
        map_out,
        "out_prop",
        "RB_Target",
        "ArgMin: invalid property name for 'out_prop'",
    );
    errdefer allocator.free(out_prop_name);

    const deps = try util.buildDeps(allocator, zapi, clips, .{
        .clip_pattern = .StrictSpatial,
    });
    defer allocator.free(deps);

    const data = try allocator.create(ArgMinData);
    data.* = .{
        .vi = out_vi,
        .clips = clips,
        .prop_name = prop_name,
        .out_prop_name = out_prop_name,
        .thr = thr,
        .strict_tie = strict_tie,
    };

    zapi.createVideoFilter(map_out.map, "ArgMin", &data.vi, argminGetFrame, util.makeFree(ArgMinData), .Parallel, deps, data);
}

pub const create = util.makeCreate("ArgMin", createImpl);
