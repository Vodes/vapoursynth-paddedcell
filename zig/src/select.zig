const std = @import("std");
const vapoursynth = @import("vapoursynth");

const vs = vapoursynth.vapoursynth4;
const vsh = vapoursynth.vshelper;
const ZAPI = vapoursynth.ZAPI;

const util = @import("util.zig");
const ranges_mod = @import("ranges.zig");

const allocator = std.heap.c_allocator;

pub const args =
    "clips:vnode[]:empty;default:vnode:opt;ranges:int[]:opt:empty;prop_src:vnode:opt;" ++
    "prop:data:opt;set_prop:int:opt;";

pub const return_type = "clip:vnode;";

const SelectData = struct {
    vi: vs.VideoInfo,
    clips: []*vs.Node,
    default_clip: ?*vs.Node,
    source: util.TargetSource,
    // Allocated only when set_prop is true in ranges mode; prop mode reuses source.prop.prop_name.
    out_prop: ?[:0]u8,
    set_prop: bool,

    fn setPropName(self: *const SelectData) ?[:0]const u8 {
        if (!self.set_prop) return null;
        return switch (self.source) {
            .prop => |p| p.prop_name,
            .ranges => self.out_prop.?,
        };
    }

    pub fn deinit(self: *SelectData, zapi: *const ZAPI) void {
        for (self.clips) |c| zapi.freeNode(c);
        allocator.free(self.clips);
        if (self.default_clip) |dc| zapi.freeNode(dc);
        self.source.deinit(allocator, zapi);
        if (self.out_prop) |p| allocator.free(p);
        allocator.destroy(self);
    }
};

inline fn chooseNode(d: *const SelectData, target: usize) ?*vs.Node {
    if (target == 0) return d.default_clip;
    return d.clips[target - 1];
}

// Takes ownership of src: transfers it directly on zero-copy passthrough or frees after copy.
fn finalizeFrame(d: *const SelectData, src: ZAPI.ZFrame(*const vs.Frame), target: usize) *const vs.Frame {
    const prop_name = d.setPropName() orelse return src.frame;
    defer src.deinit();
    const dst = src.copyFrame();
    dst.getPropertiesRW().setInt(prop_name, @intCast(target), .Replace);
    return dst.frame;
}

fn selectGetFrame(
    n: c_int,
    activation_reason: vs.ActivationReason,
    instance_data: ?*anyopaque,
    frame_data: *?*anyopaque,
    frame_ctx: ?*vs.FrameContext,
    core: ?*vs.Core,
    vsapi: *const vs.API,
) callconv(.c) ?*const vs.Frame {
    const d: *const SelectData = @ptrCast(@alignCast(instance_data.?));
    const zapi = ZAPI.init(vsapi, core, frame_ctx);

    if (activation_reason == .Initial) {
        switch (d.source) {
            .prop => |ps| {
                frame_data.* = null;
                zapi.requestFrameFilter(n, ps.node);
            },
            .ranges => |r| {
                const target = ranges_mod.lookup(r, n);
                const node = chooseNode(d, target) orelse {
                    zapi.setFilterError("Select: target is 0 (unassigned) and no default clip was provided");
                    return null;
                };
                zapi.requestFrameFilter(n, node);
            },
        }
        return null;
    }

    if (activation_reason == .AllFramesReady) {
        const target: usize = switch (d.source) {
            .prop => |ps| blk: {
                if (frame_data.* == null) {
                    const pf_raw = zapi.getFrameFilter(n, ps.node) orelse {
                        zapi.setFilterError("Select: failed to fetch prop_src frame");
                        return null;
                    };
                    const pf = ZAPI.ZFrame(*const vs.Frame).init(&zapi, pf_raw);
                    var pf_owned = true;
                    defer if (pf_owned) pf.deinit();

                    const t = util.readTargetProp(&zapi, pf.getPropertiesRO().map, ps.prop_name, d.clips.len) catch |err| {
                        zapi.setFilterError(util.targetErrorMessage("Select", err));
                        return null;
                    };
                    const node = chooseNode(d, t) orelse {
                        zapi.setFilterError("Select: target is 0 (unassigned) and no default clip was provided");
                        return null;
                    };
                    if (node == ps.node) {
                        pf_owned = false;
                        return finalizeFrame(d, pf, t);
                    }

                    frame_data.* = @ptrFromInt(t + 1);
                    zapi.requestFrameFilter(n, node);
                    return null;
                }
                break :blk @intFromPtr(frame_data.*) - 1;
            },
            .ranges => |r| ranges_mod.lookup(r, n),
        };

        const node = chooseNode(d, target).?;
        const src_raw = zapi.getFrameFilter(n, node) orelse {
            zapi.setFilterError("Select: failed to fetch selected frame");
            return null;
        };
        return finalizeFrame(d, ZAPI.ZFrame(*const vs.Frame).init(&zapi, src_raw), target);
    }

    return null;
}

fn createImpl(zapi: *const ZAPI, map_in: *const ZAPI.ZMap(?*const vs.Map), map_out: *const ZAPI.ZMap(?*vs.Map)) util.CreateError!void {
    const num_clips_raw = zapi.mapNumElements(map_in.map, "clips");
    const num_clips: usize = if (num_clips_raw > 0) @intCast(num_clips_raw) else 0;

    const default_clip = map_in.getNode("default");
    errdefer if (default_clip) |dc| zapi.freeNode(dc);

    if (num_clips == 0 and default_clip == null) {
        return util.fail(map_out, "Select: at least one clip across 'clips' and 'default' is required");
    }

    const set_prop = map_in.getBool("set_prop") orelse false;

    const clips = try allocator.alloc(*vs.Node, num_clips);
    var acquired_clips: usize = 0;
    errdefer {
        for (0..acquired_clips) |j| zapi.freeNode(clips[j]);
        allocator.free(clips);
    }

    for (0..num_clips) |i| {
        var err: vs.MapPropertyError = .Success;
        clips[i] = zapi.mapGetNode(map_in.map, "clips", @intCast(i), &err) orelse {
            return util.fail(map_out, "Select: failed to retrieve clip");
        };
        acquired_clips = i + 1;
    }

    const ref_vi = (if (num_clips > 0) zapi.getVideoInfo(clips[0]) else zapi.getVideoInfo(default_clip.?)).*;
    if (ref_vi.numFrames <= 0) {
        return util.fail(map_out, "Select: clips must have numFrames > 0");
    }

    for (clips) |c| {
        const vi = zapi.getVideoInfo(c);
        if (!vsh.isSameVideoInfo(&ref_vi, vi) or vi.numFrames != ref_vi.numFrames) {
            return util.fail(map_out, "Select: all clips must have identical format, dimensions, and numFrames");
        }
    }

    if (default_clip) |dc| {
        const vi = zapi.getVideoInfo(dc);
        if (!vsh.isSameVideoInfo(&ref_vi, vi) or vi.numFrames != ref_vi.numFrames) {
            return util.fail(map_out, "Select: default clip must match format, dimensions, and numFrames");
        }
    }

    const source = try util.TargetSource.init("Select", allocator, zapi, map_in, map_out, num_clips, ref_vi.numFrames);
    errdefer source.deinit(allocator, zapi);

    const out_prop: ?[:0]u8 = if (set_prop and source == .ranges)
        try util.dupePropName(allocator, zapi, map_in.map, map_out, "prop", "RB_Target", "Select: invalid property name for 'prop'")
    else blk: {
        if (source == .ranges and !util.isValidPropName(util.getMapData(zapi, map_in.map, "prop", "RB_Target"))) {
            return util.fail(map_out, "Select: invalid property name for 'prop'");
        }
        break :blk null;
    };
    errdefer if (out_prop) |p| allocator.free(p);

    const deps = try util.buildDeps(allocator, zapi, clips, .{
        .source = source,
        .ref_num_frames = ref_vi.numFrames,
        .default_clip = default_clip,
        .clip_pattern = .NoFrameReuse,
    });
    defer allocator.free(deps);

    const data = try allocator.create(SelectData);
    data.* = .{
        .vi = ref_vi,
        .clips = clips,
        .default_clip = default_clip,
        .source = source,
        .out_prop = out_prop,
        .set_prop = set_prop,
    };

    zapi.createVideoFilter(map_out.map, "Select", &data.vi, selectGetFrame, util.makeFree(SelectData), .Parallel, deps, data);
}

pub const create = util.makeCreate("Select", createImpl);
