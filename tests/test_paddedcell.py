from __future__ import annotations

import platform
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest

ROOT = Path(__file__).resolve().parent.parent


def _dll_path(backend: str) -> Path:
    ext = ".dll" if platform.system().lower() == "windows" else (".dylib" if platform.system().lower() == "darwin" else ".so")
    prefix = "" if platform.system().lower() == "windows" else "lib"
    if backend == "zig":
        for sub in ("bin", "lib"):
            p = ROOT / "zig" / "zig-out" / sub / f"{prefix}paddedcell{ext}"
            if p.exists():
                return p
        return ROOT / "zig" / "zig-out" / "bin" / f"{prefix}paddedcell{ext}"
    return ROOT / "odin" / "out" / f"{prefix}paddedcell{ext}"


# Run each backend in a fresh subprocess so the two DLLs with the same plugin ID never collide in one VSCore.
_BACKEND_RUNNER = r"""
import json, sys, numpy as np, vapoursynth as vs

dll_path = sys.argv[1]
mode_cmd = sys.argv[2]

core = vs.core
core.std.LoadPlugin(dll_path)
pc = core.paddedcell


def make_pattern_clip(w: int, h: int, fmt: int, length: int, offset: float = 0.0) -> vs.VideoNode:
    base = core.std.BlankClip(width=w, height=h, format=fmt, length=length)
    dtype = np.float16 if fmt in (vs.GRAYH, vs.YUV420PH, vs.YUV444PH, vs.RGBH) else np.float32
    def fill(n, f):
        fout = f.copy()
        for p in range(fout.format.num_planes):
            arr = np.asarray(fout[p])
            yy, xx = np.mgrid[0:arr.shape[0], 0:arr.shape[1]]
            vals = (offset + n * 0.01 + p * 0.1 + (yy * 0.003) + (xx * 0.001)).astype(dtype)
            arr[:] = vals
        return fout
    return base.std.ModifyFrame(base, fill)


def ref_mirror_idx(idx: int, length: int) -> int:
    if length <= 1:
        return 0
    period = 2 * length
    m = idx % period
    return m if m < length else period - 1 - m


def ref_pad_plane(src: np.ndarray, dst_w: int, dst_h: int, pad_l: int, pad_t: int, mode: int, fill: float) -> np.ndarray:
    src_h, src_w = src.shape
    out = np.empty((dst_h, dst_w), dtype=src.dtype)
    fill_val = src.dtype.type(fill)
    for y in range(dst_h):
        sy = y - pad_t
        if 0 <= sy < src_h:
            for x in range(dst_w):
                sx = x - pad_l
                if 0 <= sx < src_w:
                    out[y, x] = src[sy, sx]
                elif mode == 0:
                    out[y, x] = fill_val
                elif mode == 1:
                    out[y, x] = src[sy, ref_mirror_idx(sx, src_w)]
                else:
                    out[y, x] = src[sy, min(max(sx, 0), src_w - 1)]
        elif mode == 0:
            out[y, :] = fill_val
        elif mode == 1:
            ry = ref_mirror_idx(sy, src_h)
            for x in range(dst_w):
                sx = x - pad_l
                out[y, x] = src[ry, ref_mirror_idx(sx, src_w)]
        else:
            ry = min(max(sy, 0), src_h - 1)
            for x in range(dst_w):
                sx = x - pad_l
                out[y, x] = src[ry, min(max(sx, 0), src_w - 1)]
    return out


if mode_cmd == "functional":
    # 1. MuxPad: static ranges, f32 & f16, modes 0/1/2, aligns 0/1, pad > src_dim, YUV420PS, unassigned frames
    for fmt in (vs.GRAYS, vs.GRAYH, vs.YUV420PS):
        c1 = make_pattern_clip(8, 6, fmt, 10, offset=0.1)
        c2 = make_pattern_clip(14, 10, fmt, 10, offset=0.5)
        ranges = [1, 0, 2, 2, 4, 6, 1, 8, 9]
        for pad_mode in (0, 1, 2):
            for align in (0, 1):
                mux = pc.MuxPad(
                    [c1, c2],
                    ranges=ranges,
                    mod=4,
                    mode=pad_mode,
                    align=align,
                    fill=0.25,
                    src_left=[0.5, 0.0],
                    src_top=[0.25, 0.0],
                    src_width=[7.5, 14.0],
                    src_height=[5.5, 10.0],
                )
                assert (mux.width, mux.height) == (16, 12), (mux.width, mux.height)
                # Frame 0 -> target 1
                f0 = mux.get_frame(0)
                s0 = c1.get_frame(0)
                assert f0.props["RB_Target"] == 1
                assert f0.props["RB_OrigWidth"] == 8 and f0.props["RB_OrigHeight"] == 6
                assert f0.props["RB_PaddedWidth"] == 16 and f0.props["RB_PaddedHeight"] == 12
                assert np.isclose(f0.props["RB_SrcLeft"], 0.5)
                assert np.isclose(f0.props["RB_SrcHeight"], 5.5)
                pl, pt = int(f0.props["RB_PadLeft"]), int(f0.props["RB_PadTop"])
                for p in range(f0.format.num_planes):
                    sw = f0.format.subsampling_w if p > 0 else 0
                    sh = f0.format.subsampling_h if p > 0 else 0
                    expected = ref_pad_plane(
                        np.asarray(s0[p]),
                        f0.width >> sw,
                        f0.height >> sh,
                        pl >> sw,
                        pt >> sh,
                        pad_mode,
                        0.25,
                    )
                    actual = np.asarray(f0[p])
                    assert np.array_equal(actual, expected), f"Mismatch fmt={fmt} mode={pad_mode} align={align} p={p}"

                # Frame 3 -> unassigned (target 0)
                f3 = mux.get_frame(3)
                assert f3.props["RB_Target"] == 0
                assert f3.props["RB_OrigWidth"] == 0 and f3.props["RB_OrigHeight"] == 0
                for p in range(f3.format.num_planes):
                    assert np.all(np.asarray(f3[p]) == 0)

                # Frame 5 -> target 2
                f5 = mux.get_frame(5)
                assert f5.props["RB_Target"] == 2
                assert f5.props["RB_OrigWidth"] == 14 and f5.props["RB_OrigHeight"] == 10

                # Unpad round-trip (1x and 2x upscaled via Point)
                unp = pc.Unpad(mux)
                u0 = unp.get_frame(0)
                assert (u0.width, u0.height) == (8, 6)
                for p in range(u0.format.num_planes):
                    assert np.array_equal(np.asarray(u0[p]), np.asarray(s0[p]))
                # Unassigned frame passes through Unpad cleanly
                u3 = unp.get_frame(3)
                assert (u3.width, u3.height) == (16, 12)

                doubled = mux.resize.Point(mux.width * 2, mux.height * 2)
                unp2 = pc.Unpad(doubled)
                u0_2x = unp2.get_frame(0)
                assert (u0_2x.width, u0_2x.height) == (16, 12)

    # 2. pad > src_dim (mirror ping-pong stress test)
    small = make_pattern_clip(4, 3, vs.GRAYS, 2, offset=0.2)
    big_mux = pc.MuxPad([small], ranges=[1, 0, 1], width=20, height=15, mode=1, align=1)
    fb = big_mux.get_frame(0)
    sb = small.get_frame(0)
    exp = ref_pad_plane(np.asarray(sb[0]), 20, 15, int(fb.props["RB_PadLeft"]), int(fb.props["RB_PadTop"]), 1, 0.0)
    assert np.array_equal(np.asarray(fb[0]), exp)

    # 3. Select: format-agnostic (YUV420P8 & GRAYS), zero-work bypass on unassigned, set_prop
    src8 = core.std.BlankClip(width=16, height=16, format=vs.YUV420P8, length=6, color=[10, 128, 128])
    calls = {"a": 0, "b": 0}
    def count_a(n, f):
        calls["a"] += 1
        return f
    def count_b(n, f):
        calls["b"] += 1
        return f
    ca_base = core.std.BlankClip(width=16, height=16, format=vs.YUV420P8, length=6, color=[100, 128, 128])
    cb_base = core.std.BlankClip(width=16, height=16, format=vs.YUV420P8, length=6, color=[200, 128, 128])
    ca = ca_base.std.ModifyFrame(ca_base, count_a)
    cb = cb_base.std.ModifyFrame(cb_base, count_b)
    sel = pc.Select([ca, cb], default=src8, ranges=[1, 1, 2, 2, 4, 4], set_prop=1)
    assert np.asarray(sel.get_frame(0)[0])[0, 0] == 10 and sel.get_frame(0).props["RB_Target"] == 0
    assert calls["a"] == 0 and calls["b"] == 0
    assert np.asarray(sel.get_frame(1)[0])[0, 0] == 100 and sel.get_frame(1).props["RB_Target"] == 1
    assert calls["a"] == 1 and calls["b"] == 0
    assert np.asarray(sel.get_frame(4)[0])[0, 0] == 200 and sel.get_frame(4).props["RB_Target"] == 2
    assert calls["a"] == 1 and calls["b"] == 1

    # 4. ArgMin + dynamic prop_src MuxPad & Select (2-stage async, inactive clip never requested!)
    d1 = core.std.BlankClip(width=4, height=4, format=vs.GRAYS, length=5)
    d2 = core.std.BlankClip(width=4, height=4, format=vs.GRAYS, length=5)
    vals1 = [0.10, 0.50, 0.90, 0.20, 0.05]
    vals2 = [0.30, 0.20, 0.80, 0.20, 0.06]
    d1 = d1.std.ModifyFrame(d1, lambda n, f: (f2 := f.copy(), f2.props.__setitem__("PlaneStatsAverage", vals1[n]), f2)[2])
    d2 = d2.std.ModifyFrame(d2, lambda n, f: (f2 := f.copy(), f2.props.__setitem__("PlaneStatsAverage", vals2[n]), f2)[2])
    sel_clip = pc.ArgMin([d1, d2], thr=0.60, strict_tie=1)
    expected_targets = [1, 2, 0, 0, 1]
    for n, exp_t in enumerate(expected_targets):
        fr = sel_clip.get_frame(n)
        assert fr.props["RB_Target"] == exp_t, (n, fr.props["RB_Target"], exp_t)
        assert np.isclose(fr.props["RB_MinError"], min(vals1[n], vals2[n]))

    dyn_calls = {"c1": 0, "c2": 0}
    m1_base = make_pattern_clip(8, 6, vs.GRAYS, 5, 0.1)
    m2_base = make_pattern_clip(12, 8, vs.GRAYS, 5, 0.5)
    m1 = m1_base.std.ModifyFrame(m1_base, lambda n, f: (dyn_calls.__setitem__("c1", dyn_calls["c1"] + 1), f)[1])
    m2 = m2_base.std.ModifyFrame(m2_base, lambda n, f: (dyn_calls.__setitem__("c2", dyn_calls["c2"] + 1), f)[1])
    dyn_mux = pc.MuxPad([m1, m2], prop_src=sel_clip, mode=1)
    f_t1 = dyn_mux.get_frame(0)
    assert f_t1.props["RB_Target"] == 1 and dyn_calls == {"c1": 1, "c2": 0}
    f_t2 = dyn_mux.get_frame(1)
    assert f_t2.props["RB_Target"] == 2 and dyn_calls == {"c1": 1, "c2": 1}
    f_t0 = dyn_mux.get_frame(2)
    assert f_t0.props["RB_Target"] == 0 and dyn_calls == {"c1": 1, "c2": 1}

    # 5. Error handling: integer format rejected by MuxPad & Unpad, overlapping ranges rejected
    int_clip = core.std.BlankClip(width=8, height=8, format=vs.GRAY8, length=4)
    try:
        pc.MuxPad([int_clip], ranges=[1, 0, 3])
        raise AssertionError("Expected integer format error in MuxPad")
    except vs.Error:
        pass
    try:
        pc.Unpad(int_clip)
        raise AssertionError("Expected integer format error in Unpad")
    except vs.Error:
        pass
    fclip = core.std.BlankClip(width=8, height=8, format=vs.GRAYS, length=10)
    try:
        pc.MuxPad([fclip, fclip], ranges=[1, 0, 5, 2, 5, 8])
        raise AssertionError("Expected overlap error")
    except vs.Error:
        pass

    # 6. Regression tests from review:
    # 6a. Empty ranges=[] in MuxPad & Select
    empty_mux = pc.MuxPad([fclip], ranges=[])
    assert empty_mux.get_frame(0).props["RB_Target"] == 0
    empty_sel = pc.Select([], default=fclip, ranges=[], set_prop=1)
    assert empty_sel.get_frame(0).props["RB_Target"] == 0

    # 6b. prop_src aliasing clips[0] and default in MuxPad & Select (stage-1 fast path + dep dedup)
    alias_src = make_pattern_clip(8, 8, vs.GRAYS, 4, 0.25)
    alias_src = alias_src.std.ModifyFrame(
        alias_src,
        lambda n, f: (f2 := f.copy(), f2.props.__setitem__("RB_Target", [0, 1, 2, 1][n]), f2)[2],
    )
    alias_other = make_pattern_clip(12, 8, vs.GRAYS, 4, 0.75)
    alias_mux = pc.MuxPad([alias_src, alias_other], prop_src=alias_src, mode=1)
    assert alias_mux.get_frame(0).props["RB_Target"] == 0
    assert alias_mux.get_frame(1).props["RB_Target"] == 1
    assert alias_mux.get_frame(2).props["RB_Target"] == 2
    alias_sel = pc.Select([alias_src, alias_src], default=alias_src, prop_src=alias_src, set_prop=1)
    assert alias_sel.get_frame(0).props["RB_Target"] == 0
    assert alias_sel.get_frame(1).props["RB_Target"] == 1
    assert alias_sel.get_frame(2).props["RB_Target"] == 2

    # 6c. Unpad i64 overflow rejection & ArgMin thr=NaN & invalid prop name & huge mod rejection
    bad_unpad = fclip.std.SetFrameProps(
        RB_Target=1,
        RB_OrigWidth=10,
        RB_OrigHeight=8,
        RB_PaddedWidth=8,
        RB_PaddedHeight=8,
        RB_PadLeft=(1 << 62),
        RB_PadTop=0,
    )
    try:
        _ = pc.Unpad(bad_unpad).get_frame(0)
        raise AssertionError("Expected Unpad overflow/bounds error")
    except vs.Error:
        pass
    try:
        pc.ArgMin([d1, d2], thr=float("nan"))
        raise AssertionError("Expected ArgMin NaN thr error")
    except vs.Error:
        pass
    try:
        pc.Select([fclip], default=fclip, ranges=[1, 0, 1], prop="")
        raise AssertionError("Expected invalid empty prop name error")
    except vs.Error:
        pass
    try:
        pc.MuxPad([fclip], ranges=[1, 0, 1], mod=(1 << 40))
        raise AssertionError("Expected huge mod overflow error")
    except vs.Error:
        pass

    print("OK")

elif mode_cmd == "dump_parity":
    out_path = sys.argv[3]
    c1 = make_pattern_clip(10, 6, vs.GRAYS, 6, 0.125)
    c2 = make_pattern_clip(14, 10, vs.GRAYS, 6, 0.375)
    c1h = make_pattern_clip(10, 6, vs.GRAYH, 6, 0.125)
    c2h = make_pattern_clip(14, 10, vs.GRAYH, 6, 0.375)
    ranges = [1, 0, 1, 2, 3, 4]
    results = {}
    for name, clips, mode, align in [
        ("f32_mirror_tl", [c1, c2], 1, 0),
        ("f32_repeat_center", [c1, c2], 2, 1),
        ("f32_const_center", [c1, c2], 0, 1),
        ("f16_mirror_center", [c1h, c2h], 1, 1),
    ]:
        mux = pc.MuxPad(clips, ranges=ranges, mod=4, mode=mode, align=align, fill=0.5)
        frames = [np.asarray(mux.get_frame(n)[0]).copy() for n in range(6)]
        props = [dict(mux.get_frame(n).props) for n in range(6)]
        results[name] = (np.stack(frames), props)
    np.savez(out_path, **{k: v[0] for k, v in results.items()})
    with open(out_path + ".json", "w", encoding="utf-8") as fh:
        json.dump({k: [{pk: (pv.decode() if isinstance(pv, bytes) else pv) for pk, pv in p.items()} for p in v[1]] for k, v in results.items()}, fh)
    print("OK")
"""


@pytest.mark.parametrize("backend", ["zig", "odin"])
def test_paddedcell_functional(backend: str) -> None:
    dll = _dll_path(backend)
    assert dll.exists(), f"{backend} DLL not found at {dll}"
    proc = subprocess.run([sys.executable, "-c", _BACKEND_RUNNER, str(dll), "functional"], capture_output=True, text=True)
    assert proc.returncode == 0, f"{backend} failed:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"


def test_zig_odin_bit_exact_parity(tmp_path: Path) -> None:
    import json

    zig_dll = _dll_path("zig")
    odin_dll = _dll_path("odin")
    assert zig_dll.exists() and odin_dll.exists()

    zig_out = tmp_path / "zig.npz"
    odin_out = tmp_path / "odin.npz"
    for dll, out in ((zig_dll, zig_out), (odin_dll, odin_out)):
        proc = subprocess.run([sys.executable, "-c", _BACKEND_RUNNER, str(dll), "dump_parity", str(out)], capture_output=True, text=True)
        assert proc.returncode == 0, f"{dll} failed:\n{proc.stderr}"

    z_arrs = np.load(zig_out)
    o_arrs = np.load(odin_out)
    assert set(z_arrs.files) == set(o_arrs.files)
    for key in z_arrs.files:
        assert np.array_equal(z_arrs[key], o_arrs[key]), f"Pixel mismatch between Zig and Odin on {key}"

    z_props = json.loads(Path(str(zig_out) + ".json").read_text(encoding="utf-8"))
    o_props = json.loads(Path(str(odin_out) + ".json").read_text(encoding="utf-8"))
    assert z_props == o_props
