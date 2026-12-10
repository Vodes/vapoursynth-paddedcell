const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const version_major = b.option(usize, "version_major", "Plugin major version") orelse 0;
    const version_minor = b.option(usize, "version_minor", "Plugin minor version") orelse 1;
    const version_patch = b.option(usize, "version_patch", "Plugin patch version") orelse 0;

    const build_options = b.addOptions();
    build_options.addOption(usize, "version_major", version_major);
    build_options.addOption(usize, "version_minor", version_minor);
    build_options.addOption(usize, "version_patch", version_patch);

    const vapoursynth_dep = b.dependency("vapoursynth", .{
        .target = target,
        .optimize = optimize,
    });

    const root_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "vapoursynth", .module = vapoursynth_dep.module("vapoursynth") },
        },
    });
    root_mod.addOptions("build_options", build_options);

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "paddedcell",
        .root_module = root_mod,
    });

    b.installArtifact(lib);

    const tests = b.addTest(.{
        .root_module = root_mod,
    });
    const run_tests = b.addRunArtifact(tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_tests.step);
}
