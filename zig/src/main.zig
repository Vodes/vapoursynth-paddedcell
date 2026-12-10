const build_options = @import("build_options");
const vapoursynth = @import("vapoursynth");

const vs = vapoursynth.vapoursynth4;
const ZAPI = vapoursynth.ZAPI;

const util = @import("util.zig");
const ranges = @import("ranges.zig");
const pad = @import("pad.zig");
const muxpad = @import("muxpad.zig");
const select = @import("select.zig");
const argmin = @import("argmin.zig");
const unpad = @import("unpad.zig");

export fn VapourSynthPluginInit2(plugin: *vs.Plugin, vspapi: *const vs.PLUGINAPI) void {
    ZAPI.Plugin.config(
        "pw.vodes.paddedcell",
        "paddedcell",
        "PaddedCell Multi-Rescale Mux & Pad",
        .{
            .major = build_options.version_major,
            .minor = build_options.version_minor,
            .patch = build_options.version_patch,
        },
        plugin,
        vspapi,
    );
    ZAPI.Plugin.function("MuxPad", muxpad.args, muxpad.return_type, muxpad.create, plugin, vspapi);
    ZAPI.Plugin.function("Select", select.args, select.return_type, select.create, plugin, vspapi);
    ZAPI.Plugin.function("ArgMin", argmin.args, argmin.return_type, argmin.create, plugin, vspapi);
    ZAPI.Plugin.function("Unpad", unpad.args, unpad.return_type, unpad.create, plugin, vspapi);
}

test {
    _ = util;
    _ = ranges;
    _ = pad;
    _ = muxpad;
    _ = select;
    _ = argmin;
    _ = unpad;
}
