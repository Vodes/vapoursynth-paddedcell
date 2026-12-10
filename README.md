# vapoursynth-paddedcell

A small VapourSynth (API v4) plugin made for multi-resolution rescaling pipelines (like `MultiRescaleBuilder` in [vodesfunc](https://github.com/Vodes/vodesfunc)).

Instead of spawning a separate upscaler instance for every native resolution in a show, `paddedcell` pads and muxes differently-sized descaled clips into one constant-resolution stream so you only need a single upscaler.

You can technically already do the same thing in Python by preparing the padded/downscaled branches beforehand and using `FrameEval` / `ModifyFrame` just to pick between them — this plugin mainly simplifies that setup and moves the padding, per-frame routing, and lowest-error selection into native, GIL-free filters.

## Installation

Prebuilt wheels (Odin backend) are on PyPI:

```bash
pip install vapoursynth-paddedcell
```

Or with `uv`:

```bash
uv add vapoursynth-paddedcell
```

Building from the sdist works out of the box without installing a compiler yourself: it uses `odin` if it's on your `PATH`, and falls back to the Zig implementation via the `ziglang` build dependency otherwise. You can also force a backend with `PADDEDCELL_BACKEND=odin` or `PADDEDCELL_BACKEND=zig`.

## Functions

All functions live under the `paddedcell` namespace (`core.paddedcell.*`).

### `MuxPad`

Muxes multiple 16-bit or 32-bit float clips of different resolutions into one constant-resolution clip by padding smaller frames to a shared canvas (mirror-padded by default), routing each frame by either static `ranges` or a per-frame `prop_src` clip. Unassigned frames (target `0`) are emitted as blank/unassigned frames without pulling from any input clip, and padding/crop metadata is written to frame properties.

<details>
<summary>Signature &amp; parameters</summary>

```python
core.paddedcell.MuxPad(
    clips: list[vs.VideoNode],          # 16-bit or 32-bit float clips with matching format and length
    ranges: list[int] | None = None,    # flat [target_id, start, stop, ...] (1-based target_id, inclusive bounds)
    prop_src: vs.VideoNode | None = None,  # control clip whose `prop` selects target_id per frame (0/unset = unassigned)
    prop: str = "RB_Target",            # integer frame prop read from `prop_src`
    width: int | None = None,           # explicit canvas width (>= max input width); auto-computed if omitted
    height: int | None = None,          # explicit canvas height (>= max input height); auto-computed if omitted
    mod: int = 1,                       # alignment modulus for auto-computed canvas width and height
    mod_w: int | None = None,           # horizontal alignment modulus override (defaults to `mod`)
    mod_h: int | None = None,           # vertical alignment modulus override (defaults to `mod`)
    mode: int = 1,                      # padding mode: 0 = constant (`fill`), 1 = mirror, 2 = repeat/clamp
    align: int = 0,                     # placement in canvas: 0 = top-left, 1 = center
    fill: float = 0.0,                  # fill value when `mode=0`
    src_left: list[float] | None = None,    # optional per-clip source crop metadata (stored in frame props)
    src_top: list[float] | None = None,
    src_width: list[float] | None = None,
    src_height: list[float] | None = None,
    prop_prefix: str = "RB_",           # prefix for written metadata props (Target, Orig*, Padded*, Pad*, Src*)
) -> vs.VideoNode
```

Pass **exactly one** of `ranges` or `prop_src`.

</details>

### `Select`

Zero-copy, GIL-free per-frame clip selector. Routes each frame from `clips` (1-based) or `default` (for target `0`) using either static `ranges` or a `prop_src` clip, and only requests the winning input frame.

<details>
<summary>Signature &amp; parameters</summary>

```python
core.paddedcell.Select(
    clips: list[vs.VideoNode],          # candidate clips (1-based target IDs; must match format, size, and length)
    default: vs.VideoNode | None = None,  # fallback clip for target 0 / unassigned frames (defaults to `clips[0]`)
    ranges: list[int] | None = None,    # flat [target_id, start, stop, ...] (1-based target_id, inclusive bounds)
    prop_src: vs.VideoNode | None = None,  # control clip whose `prop` selects target_id per frame
    prop: str = "RB_Target",            # frame prop read from `prop_src` and/or written when `set_prop=True`
    set_prop: bool = False,             # if True, stamps the chosen target_id onto `prop` on each output frame
) -> vs.VideoNode
```

Pass **exactly one** of `ranges` or `prop_src`.

</details>

### `ArgMin`

Compares a numeric frame property (like `PlaneStatsAverage` from descale diffs) across `clips` on every frame and outputs a 1x1 `GRAY8` control clip carrying the 1-based index of the lowest-value clip in `out_prop` (and its value in `RB_MinError`), ready to feed straight into `MuxPad` or `Select`.

<details>
<summary>Signature &amp; parameters</summary>

```python
core.paddedcell.ArgMin(
    clips: list[vs.VideoNode],          # clips to compare (must have matching frame counts)
    prop: str = "PlaneStatsAverage",    # float or int frame prop to minimize
    out_prop: str = "RB_Target",        # output int frame prop storing the 1-based winner (0 if none)
    thr: float | None = None,           # optional max threshold; outputs 0 when the minimum exceeds `thr`
    strict_tie: bool = False,           # if True, ties for the minimum output 0 instead of the first clip
) -> vs.VideoNode
```

</details>

### `Unpad`

Crops the padding back off a `MuxPad` stream (including after integer upscaling such as 2x doubling) using the `{prop_prefix}Orig*`, `Padded*`, and `Pad*` frame properties. Outputs a variable-resolution clip; target `0` frames are passed through untouched.

<details>
<summary>Signature &amp; parameters</summary>

```python
core.paddedcell.Unpad(
    clip: vs.VideoNode,                 # 16-bit or 32-bit float clip with MuxPad metadata props
    prop_prefix: str = "RB_",           # prefix matching the `MuxPad` call
) -> vs.VideoNode
```

</details>
