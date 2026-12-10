from __future__ import annotations

import importlib.util
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

from hatchling.builders.hooks.plugin.interface import BuildHookInterface
from packaging import tags
from packaging.version import Version

ZIG_TARGETS: dict[str, tuple[str, str, str]] = {
    "aarch64-linux-gnu": ("aarch64-linux-gnu.2.17", "manylinux_2_17_aarch64", "libpaddedcell.so"),
    "aarch64-linux-musl": ("aarch64-linux-musl", "musllinux_1_2_aarch64", "libpaddedcell.so"),
    "x86_64-linux-gnu": ("x86_64-linux-gnu.2.17", "manylinux_2_17_x86_64", "libpaddedcell.so"),
    "x86_64-linux-musl": ("x86_64-linux-musl", "musllinux_1_2_x86_64", "libpaddedcell.so"),
    "aarch64-macos": ("aarch64-macos.13.0", "macosx_13_0_arm64", "libpaddedcell.dylib"),
    "x86_64-macos": ("x86_64-macos.13.0", "macosx_13_0_x86_64", "libpaddedcell.dylib"),
    "x86_64-windows": ("x86_64-windows", "win_amd64", "paddedcell.dll"),
}


def _host_lib_name() -> str:
    system = platform.system().lower()
    if system == "windows":
        return "paddedcell.dll"
    if system == "darwin":
        return "libpaddedcell.dylib"
    return "libpaddedcell.so"


def _zig_cmd() -> list[str]:
    if importlib.util.find_spec("ziglang") is not None:
        return [sys.executable, "-m", "ziglang"]
    if zig := shutil.which("zig"):
        return [zig]
    raise FileNotFoundError("Neither the 'ziglang' Python package nor a 'zig' executable on PATH was found.")


def _parse_version_tuple(version_str: str) -> tuple[int, int, int]:
    rel = Version(version_str).release
    major = rel[0] if len(rel) > 0 else 0
    minor = rel[1] if len(rel) > 1 else 0
    patch = rel[2] if len(rel) > 2 else 0
    return (major, minor, patch)


def _build_zig(zig_dir: Path, lib_name: str, plugin_version: tuple[int, int, int], zig_target: str | None = None) -> Path:
    major, minor, patch = plugin_version
    cmd = [
        *_zig_cmd(),
        "build",
        "-Doptimize=fast",
        f"-Dversion_major={major}",
        f"-Dversion_minor={minor}",
        f"-Dversion_patch={patch}",
    ]
    if zig_target:
        cmd.append(f"-Dtarget={zig_target}")
    subprocess.run(cmd, cwd=zig_dir, check=True)
    for subdir in ("bin", "lib"):
        candidate = zig_dir / "zig-out" / subdir / lib_name
        if candidate.exists():
            return candidate
    raise FileNotFoundError(f"Built Zig library {lib_name!r} not found under {zig_dir / 'zig-out'}")


def _host_platform_tag() -> str:
    system = platform.system().lower()
    if system == "darwin":
        deploy = os.environ.get("MACOSX_DEPLOYMENT_TARGET", "13.0").strip()
        major, _, minor = deploy.partition(".")
        arch = platform.machine().lower()
        if arch in ("aarch64", "arm64"):
            arch = "arm64"
        elif arch in ("amd64", "x86_64"):
            arch = "x86_64"
        return f"macosx_{major}_{minor or '0'}_{arch}"
    if system == "linux":
        return f"linux_{platform.machine().lower()}"
    return str(next(tags.platform_tags()))


def _build_odin(odin_dir: Path, lib_name: str, plugin_version: tuple[int, int, int]) -> Path:
    major, minor, _ = plugin_version
    out_dir = odin_dir / "out"
    out_dir.mkdir(parents=True, exist_ok=True)
    built = out_dir / lib_name
    cmd = [
        "odin",
        "build",
        "src",
        "-build-mode:shared",
        "-o:speed",
        f"-define:PLUGIN_VERSION_MAJOR={major}",
        f"-define:PLUGIN_VERSION_MINOR={minor}",
        f"-out:{built}",
    ]
    if platform.system().lower() == "darwin":
        deploy = os.environ.get("MACOSX_DEPLOYMENT_TARGET", "13.0").strip()
        dep_major, _, dep_minor = deploy.partition(".")
        cmd.append(f"-minimum-os-version:{dep_major}.{dep_minor or '0'}.0")
    subprocess.run(cmd, cwd=odin_dir, check=True)
    return built


class CustomBuildHook(BuildHookInterface[Any]):
    """Compile Zig or Odin paddedcell and package it into vapoursynth/plugins/."""

    def initialize(self, version: str, build_data: dict[str, Any]) -> None:
        root = Path(self.root)
        plugin_version = _parse_version_tuple(self.metadata.version)
        backend = os.environ.get("PADDEDCELL_BACKEND", "").strip().lower()
        ztarget = os.environ.get("ZTARGET", "").strip()

        if not backend:
            backend = "zig" if ztarget or shutil.which("odin") is None else "odin"

        build_data["pure_python"] = False

        if ztarget:
            if backend != "zig":
                raise ValueError("ZTARGET cross-compilation is only supported with PADDEDCELL_BACKEND=zig.")
            if ztarget not in ZIG_TARGETS:
                raise ValueError(f"Unsupported ZTARGET={ztarget!r}; expected one of {sorted(ZIG_TARGETS)}")
            zig_target, plat_tag, lib_name = ZIG_TARGETS[ztarget]
            build_data["tag"] = f"py3-none-{plat_tag}"
            built = _build_zig(root / "zig", lib_name, plugin_version, zig_target)
        else:
            lib_name = _host_lib_name()
            build_data["tag"] = f"py3-none-{_host_platform_tag()}"
            if backend == "odin":
                built = _build_odin(root / "odin", lib_name, plugin_version)
            elif backend == "zig":
                built = _build_zig(root / "zig", lib_name, plugin_version)
            else:
                raise ValueError(f"Unsupported PADDEDCELL_BACKEND={backend!r}; expected 'odin' or 'zig'.")

        build_data["force_include"][str(built)] = f"vapoursynth/plugins/{lib_name}"
