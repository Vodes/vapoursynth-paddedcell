from __future__ import annotations

import vapoursynth as vs


def main() -> None:
    core = vs.core
    assert hasattr(core, "paddedcell"), "paddedcell plugin was not auto-loaded"

    c1 = core.std.BlankClip(width=64, height=64, format=vs.GRAYS, length=4, color=0.25)
    c2 = core.std.BlankClip(width=96, height=48, format=vs.GRAYS, length=4, color=0.75)

    mux = core.paddedcell.MuxPad([c1, c2], ranges=[1, 0, 1, 2, 2, 3])
    assert (mux.width, mux.height) == (96, 64)
    assert mux.get_frame(0).props["RB_Target"] == 1

    sel = core.paddedcell.Select([c1], default=c1, ranges=[1, 0, 1], set_prop=True)
    assert sel.get_frame(0).props["RB_Target"] == 1

    arg = core.paddedcell.ArgMin([c1.std.PlaneStats(), c2.std.PlaneStats()])
    assert arg.get_frame(0).props["RB_Target"] == 1

    unp = core.paddedcell.Unpad(mux)
    f0 = unp.get_frame(0)
    assert (f0.width, f0.height) == (64, 64)

    print(f"Smoke test passed! (paddedcell {core.paddedcell.version})")


if __name__ == "__main__":
    main()
