from __future__ import annotations

import platform
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _dll_path(backend: str) -> Path:
    ext = ".dll" if platform.system().lower() == "windows" else (".dylib" if platform.system().lower() == "darwin" else ".so")
    prefix = "" if platform.system().lower() == "windows" else "lib"
    if backend == "zig":
        for sub in ("bin", "lib"):
            p = ROOT / "zig" / "zig-out" / sub / f"{prefix}paddedcell{ext}"
            if p.exists():
                return p
    return ROOT / "odin" / "out" / f"{prefix}paddedcell{ext}"


_BENCH_SCRIPT = r"""
import sys, time, vapoursynth as vs

dll_path = sys.argv[1]
num_frames = int(sys.argv[2])

core = vs.core
core.std.LoadPlugin(dll_path)
pc = core.paddedcell

c1 = core.std.BlankClip(width=1280, height=720, format=vs.GRAYS, length=num_frames, color=0.25)
c2 = core.std.BlankClip(width=1500, height=846, format=vs.GRAYS, length=num_frames, color=0.50)
ranges = [1, 0, num_frames // 2 - 1, 2, num_frames // 2, num_frames - 1]

mux_mirror = pc.MuxPad([c1, c2], ranges=ranges, mode=1, mod=4)
mux_repeat = pc.MuxPad([c1, c2], ranges=ranges, mode=2, mod=4)

for label, clip in [("MuxPad(mirror)", mux_mirror), ("MuxPad(repeat)", mux_repeat)]:
    # Warmup
    _ = clip.get_frame(0)
    t0 = time.perf_counter()
    for n in range(num_frames):
        _ = clip.get_frame(n)
    dt = time.perf_counter() - t0
    print(f"  {label:16s}: {num_frames / dt:8.1f} fps ({dt * 1000 / num_frames:.3f} ms/frame)")
"""


def main() -> None:
    num_frames = 300
    for backend in ("zig", "odin"):
        dll = _dll_path(backend)
        size_kb = dll.stat().st_size / 1024.0
        print(f"=== {backend.upper()} ({dll.name}, {size_kb:.1f} KiB) ===", flush=True)
        t0 = time.perf_counter()
        proc = subprocess.run([sys.executable, "-c", _BENCH_SCRIPT, str(dll), str(num_frames)], check=True)
        _ = proc, t0


if __name__ == "__main__":
    main()
