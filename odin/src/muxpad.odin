package paddedcell

import "base:runtime"
import "core:c"
import vs "../vs"

Clip_Entry :: struct {
	node:       ^vs.Node,
	orig_w:     int,
	orig_h:     int,
	offsets:    PadOffsets,
	src_left:   f64,
	src_top:    f64,
	src_width:  f64,
	src_height: f64,
}

MuxPad_Prop :: enum {
	Target,
	Orig_W,
	Orig_H,
	Padded_W,
	Padded_H,
	Pad_L,
	Pad_R,
	Pad_T,
	Pad_B,
	Src_L,
	Src_T,
	Src_W,
	Src_H,
}

MUXPAD_PROP_SUFFIXES :: [MuxPad_Prop]string{
	.Target   = "Target",
	.Orig_W   = "OrigWidth",
	.Orig_H   = "OrigHeight",
	.Padded_W = "PaddedWidth",
	.Padded_H = "PaddedHeight",
	.Pad_L    = "PadLeft",
	.Pad_R    = "PadRight",
	.Pad_T    = "PadTop",
	.Pad_B    = "PadBottom",
	.Src_L    = "SrcLeft",
	.Src_T    = "SrcTop",
	.Src_W    = "SrcWidth",
	.Src_H    = "SrcHeight",
}

MuxPadData :: struct {
	vi:       vs.Video_Info,
	clips:    []Clip_Entry,
	prop_src: ^vs.Node,
	ranges:   []Range,
	mode:     PadMode,
	align:    PadAlign,
	fill:     f64,
	prop_key: cstring,
	prop_buf: []u8,
	props:    [MuxPad_Prop]cstring,
}

muxpad_destroy_data :: proc(d: ^MuxPadData, api: vs.Api) {
	if d == nil {
		return
	}
	for entry in d.clips {
		vs.free_node(api, entry.node)
	}
	vs.free_node(api, d.prop_src)
	delete(d.clips)
	delete(d.ranges)
	delete(d.prop_key)
	delete(d.prop_buf)
	free(d)
}

muxpad_make_unassigned :: proc "contextless" (d: ^MuxPadData, api: vs.Api) -> ^vs.VSFrame {
	dst, ok := vs.new_video_frame_from_vi(api, &d.vi)
	if !ok {
		vs.set_filter_error(api, "MuxPad: failed to allocate output frame")
		return nil
	}

	num_planes := int(d.vi.format.num_planes)
	bps := int(d.vi.format.bytes_per_sample)
	for p in 0 ..< num_planes {
		dst_ptr, pw, ph, dst_stride := vs.frame_write_plane(dst, p)
		zero_plane(dst_ptr, dst_stride, pw, ph, bps)
	}

	props := vs.frame_props_rw(dst)
	dst_w := i64(d.vi.width)
	dst_h := i64(d.vi.height)

	vs.map_set_int(props, d.props[.Target], 0)
	vs.map_set_int(props, d.props[.Orig_W], 0)
	vs.map_set_int(props, d.props[.Orig_H], 0)
	vs.map_set_int(props, d.props[.Padded_W], dst_w)
	vs.map_set_int(props, d.props[.Padded_H], dst_h)
	vs.map_set_int(props, d.props[.Pad_L], 0)
	vs.map_set_int(props, d.props[.Pad_R], dst_w)
	vs.map_set_int(props, d.props[.Pad_T], 0)
	vs.map_set_int(props, d.props[.Pad_B], dst_h)
	vs.map_set_float(props, d.props[.Src_L], 0.0)
	vs.map_set_float(props, d.props[.Src_T], 0.0)
	vs.map_set_float(props, d.props[.Src_W], 0.0)
	vs.map_set_float(props, d.props[.Src_H], 0.0)

	return dst.raw
}

muxpad_make_active :: proc "contextless" (d: ^MuxPadData, src: vs.Frame, target: int, api: vs.Api) -> ^vs.VSFrame {
	dst, ok := vs.new_video_frame_from_vi(api, &d.vi, src.raw)
	if !ok {
		vs.set_filter_error(api, "MuxPad: failed to allocate output frame")
		return nil
	}

	entry := d.clips[target - 1]
	off := entry.offsets
	sub_w_base := int(d.vi.format.sub_sampling_w)
	sub_h_base := int(d.vi.format.sub_sampling_h)
	num_planes := int(d.vi.format.num_planes)
	is_f16 := d.vi.format.bytes_per_sample == 2

	for p in 0 ..< num_planes {
		sub_w := p > 0 ? sub_w_base : 0
		sub_h := p > 0 ? sub_h_base : 0
		p_pad_l := off.left >> uint(sub_w)
		p_pad_t := off.top >> uint(sub_h)

		src_ptr, p_src_w, p_src_h, src_stride := vs.frame_read_plane(src, p)
		dst_ptr, p_dst_w, p_dst_h, dst_stride := vs.frame_write_plane(dst, p)

		if is_f16 {
			pad_plane(f16, src_ptr, src_stride, p_src_w, p_src_h, dst_ptr, dst_stride, p_dst_w, p_dst_h, p_pad_l, p_pad_t, d.mode, f16(d.fill))
		} else {
			pad_plane(f32, src_ptr, src_stride, p_src_w, p_src_h, dst_ptr, dst_stride, p_dst_w, p_dst_h, p_pad_l, p_pad_t, d.mode, f32(d.fill))
		}
	}

	props := vs.frame_props_rw(dst)
	vs.map_set_int(props, d.props[.Target], i64(target))
	vs.map_set_int(props, d.props[.Orig_W], i64(entry.orig_w))
	vs.map_set_int(props, d.props[.Orig_H], i64(entry.orig_h))
	vs.map_set_int(props, d.props[.Padded_W], i64(d.vi.width))
	vs.map_set_int(props, d.props[.Padded_H], i64(d.vi.height))
	vs.map_set_int(props, d.props[.Pad_L], i64(off.left))
	vs.map_set_int(props, d.props[.Pad_R], i64(off.right))
	vs.map_set_int(props, d.props[.Pad_T], i64(off.top))
	vs.map_set_int(props, d.props[.Pad_B], i64(off.bottom))
	vs.map_set_float(props, d.props[.Src_L], entry.src_left)
	vs.map_set_float(props, d.props[.Src_T], entry.src_top)
	vs.map_set_float(props, d.props[.Src_W], entry.src_width)
	vs.map_set_float(props, d.props[.Src_H], entry.src_height)

	return dst.raw
}

muxpad_get_frame :: proc "c" (
	n: c.int,
	activation_reason: vs.Activation_Reason,
	instance_data: rawptr,
	frame_data: ^rawptr,
	frame_ctx: ^vs.Frame_Context,
	core: ^vs.Core,
	vsapi: ^vs.API,
) -> ^vs.VSFrame {
	d := cast(^MuxPadData)instance_data
	api := vs.api_init(vsapi, core, frame_ctx)

	if d.prop_src == nil {
		#partial switch activation_reason {
		case .Initial:
			target := lookup_range(d.ranges, int(n))
			if target == 0 {
				return muxpad_make_unassigned(d, api)
			}
			vs.request_frame(api, d.clips[target - 1].node, n)
		case .All_Frames_Ready:
			target := lookup_range(d.ranges, int(n))
			src, ok := vs.get_frame(api, d.clips[target - 1].node, n)
			if !ok {
				vs.set_filter_error(api, "MuxPad: failed to retrieve input frame")
				return nil
			}
			defer vs.frame_free(src)
			return muxpad_make_active(d, src, target, api)
		}
		return nil
	}

	// Dynamic prop_src 2-stage mode; frame_data^ packs (target + 1) to distinguish stage 2 from nil.
	#partial switch activation_reason {
	case .Initial:
		frame_data^ = nil
		vs.request_frame(api, d.prop_src, n)
	case .All_Frames_Ready:
		if frame_data^ == nil {
			pf, ok := vs.get_frame(api, d.prop_src, n)
			if !ok {
				vs.set_filter_error(api, "MuxPad: failed to retrieve prop_src frame")
				return nil
			}
			defer vs.frame_free(pf)

			target, t_ok := read_target_prop(api, pf, d.prop_key, len(d.clips), "MuxPad")
			if !t_ok {
				return nil
			}
			if target == 0 {
				return muxpad_make_unassigned(d, api)
			}

			node := d.clips[target - 1].node
			if node == d.prop_src {
				return muxpad_make_active(d, pf, target, api)
			}

			frame_data^ = rawptr(uintptr(target + 1))
			vs.request_frame(api, node, n)
			return nil
		}

		target := int(uintptr(frame_data^)) - 1
		src, ok := vs.get_frame(api, d.clips[target - 1].node, n)
		if !ok {
			vs.set_filter_error(api, "MuxPad: failed to retrieve input frame")
			return nil
		}
		defer vs.frame_free(src)
		return muxpad_make_active(d, src, target, api)
	}

	return nil
}

muxpad_free :: proc "c" (instance_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()
	muxpad_destroy_data(cast(^MuxPadData)instance_data, vs.api_init(vsapi, core))
}

muxpad_create :: proc "c" (in_raw: ^vs.VSMap, out_raw: ^vs.VSMap, user_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()

	api := vs.api_init(vsapi, core)
	in_map := vs.map_wrap(api, in_raw)
	out_map := vs.map_wrap(api, out_raw)

	num_clips, _ := vs.map_num_elements(in_map, "clips")
	if num_clips <= 0 {
		vs.map_set_error(out_map, "MuxPad: at least one clip must be provided")
		return
	}

	d := new(MuxPadData)
	ok := false
	defer if !ok {
		muxpad_destroy_data(d, api)
	}

	d.clips = make([]Clip_Entry, num_clips)
	ref_vi: ^vs.Video_Info
	max_w, max_h := 0, 0
	for i in 0 ..< num_clips {
		node, vi, err := vs.map_get_node_vi(in_map, "clips", c.int(i))
		if err != .Success {
			vs.map_set_error(out_map, "MuxPad: failed to retrieve clip")
			return
		}
		d.clips[i].node = node
		if vi == nil || !vs.is_constant_video_format(vi^) || vi.num_frames <= 0 {
			vs.map_set_error(out_map, "MuxPad: clips must have constant dimensions and numFrames > 0")
			return
		}
		if i == 0 {
			if !is_float_format(vi.format) {
				vs.map_set_error(out_map, "MuxPad: only 16-bit and 32-bit float formats are supported")
				return
			}
			ref_vi = vi
		} else {
			if !vs.is_same_video_format(vi.format, ref_vi.format) {
				vs.map_set_error(out_map, "MuxPad: all clips must have identical video format")
				return
			}
			if vi.num_frames != ref_vi.num_frames {
				vs.map_set_error(out_map, "MuxPad: all clips must have identical numFrames")
				return
			}
		}
		d.clips[i].orig_w = int(vi.width)
		d.clips[i].orig_h = int(vi.height)
		max_w = max(max_w, int(vi.width))
		max_h = max(max_h, int(vi.height))
	}

	has_ranges := vs.map_has_key(in_map, "ranges")
	has_prop_src := vs.map_has_key(in_map, "prop_src")
	if has_ranges == has_prop_src {
		vs.map_set_error(out_map, "MuxPad: exactly one of ranges or prop_src must be provided")
		return
	}

	if has_prop_src {
		node, pvi, err := vs.map_get_node_vi(in_map, "prop_src")
		if err != .Success {
			vs.map_set_error(out_map, "MuxPad: failed to retrieve prop_src")
			return
		}
		d.prop_src = node
		if pvi == nil || pvi.num_frames < ref_vi.num_frames {
			vs.map_set_error(out_map, "MuxPad: prop_src must have at least as many frames as clips")
			return
		}
	} else {
		raw_ranges, r_err := vs.map_get_int_array(in_map, "ranges")
		if r_err != .Success {
			vs.map_set_error(out_map, "MuxPad: failed to read ranges array")
			return
		}
		parsed, perr := parse_ranges(raw_ranges, num_clips, int(ref_vi.num_frames))
		if perr != .None {
			vs.map_set_error(out_map, range_parse_error_msg(perr, "MuxPad"))
			return
		}
		d.ranges = parsed
	}

	prop_key, prop_ok := clone_opt_prop_name(in_map, "prop", "RB_Target")
	if !prop_ok {
		vs.map_set_error(out_map, "MuxPad: invalid prop name")
		return
	}
	d.prop_key = prop_key

	prefix, prefix_ok := vs.map_get_data_opt(in_map, "prop_prefix", "RB_")
	if !prefix_ok || !is_valid_prop_prefix(prefix) {
		vs.map_set_error(out_map, "MuxPad: invalid prop_prefix")
		return
	}
	d.prop_buf = make_prefixed_keys(prefix, MUXPAD_PROP_SUFFIXES, &d.props)

	max_dim := i64(max(c.int))
	mod_val, mod_ok := vs.map_get_int_opt(in_map, "mod", 1)
	if !mod_ok || mod_val < 1 || mod_val > max_dim {
		vs.map_set_error(out_map, "MuxPad: mod must be between 1 and INT_MAX")
		return
	}
	mod_w, mw_ok := vs.map_get_int_opt(in_map, "mod_w", mod_val)
	if !mw_ok || mod_w < 1 || mod_w > max_dim {
		vs.map_set_error(out_map, "MuxPad: mod_w must be between 1 and INT_MAX")
		return
	}
	mod_h, mh_ok := vs.map_get_int_opt(in_map, "mod_h", mod_val)
	if !mh_ok || mod_h < 1 || mod_h > max_dim {
		vs.map_set_error(out_map, "MuxPad: mod_h must be between 1 and INT_MAX")
		return
	}

	mode_val, mode_ok := vs.map_get_int_opt(in_map, "mode", 1)
	if !mode_ok || mode_val < 0 || mode_val > 2 {
		vs.map_set_error(out_map, "MuxPad: mode must be 0 (constant), 1 (mirror), or 2 (repeat)")
		return
	}
	d.mode = PadMode(mode_val)

	align_val, align_ok := vs.map_get_int_opt(in_map, "align", 0)
	if !align_ok || align_val < 0 || align_val > 1 {
		vs.map_set_error(out_map, "MuxPad: align must be 0 (top_left) or 1 (center)")
		return
	}
	d.align = PadAlign(align_val)

	fill_val, fill_ok := vs.map_get_float_opt(in_map, "fill", 0.0)
	if !fill_ok {
		vs.map_set_error(out_map, "MuxPad: invalid fill value")
		return
	}
	d.fill = fill_val

	sub_w := int(ref_vi.format.sub_sampling_w)
	sub_h := int(ref_vi.format.sub_sampling_h)
	sub_w_step := 1 << uint(sub_w)
	sub_h_step := 1 << uint(sub_h)

	out_w: int
	if w, err := vs.map_get_int(in_map, "width"); err == .Unset {
		dim, dim_ok := align_dim_checked(max_w, int(mod_w), sub_w_step)
		if !dim_ok {
			vs.map_set_error(out_map, "MuxPad: computed output width exceeds INT_MAX")
			return
		}
		out_w = dim
	} else if err != .Success || w < i64(max_w) || w > max_dim || w % i64(sub_w_step) != 0 {
		vs.map_set_error(out_map, "MuxPad: width must be between max clip width and INT_MAX and divisible by subsampling factor")
		return
	} else {
		out_w = int(w)
	}

	out_h: int
	if h, err := vs.map_get_int(in_map, "height"); err == .Unset {
		dim, dim_ok := align_dim_checked(max_h, int(mod_h), sub_h_step)
		if !dim_ok {
			vs.map_set_error(out_map, "MuxPad: computed output height exceeds INT_MAX")
			return
		}
		out_h = dim
	} else if err != .Success || h < i64(max_h) || h > max_dim || h % i64(sub_h_step) != 0 {
		vs.map_set_error(out_map, "MuxPad: height must be between max clip height and INT_MAX and divisible by subsampling factor")
		return
	} else {
		out_h = int(h)
	}

	for &entry in d.clips {
		entry.offsets = compute_pad_offsets(entry.orig_w, entry.orig_h, out_w, out_h, sub_w, sub_h, d.align)
		entry.src_width = f64(entry.orig_w)
		entry.src_height = f64(entry.orig_h)
	}

	get_opt_clip_floats :: proc(m: vs.Map, key: cstring, expected: int) -> (vals: []f64, present: bool, ok: bool) {
		v, err := vs.map_get_float_array(m, key)
		if err == .Unset {
			return nil, false, true
		}
		if err != .Success || len(v) != expected {
			return nil, false, false
		}
		return v, true, true
	}

	if vals, present, ok_f := get_opt_clip_floats(in_map, "src_left", num_clips); !ok_f {
		vs.map_set_error(out_map, "MuxPad: src_left length must match clips length")
		return
	} else if present {
		for v, i in vals {
			d.clips[i].src_left = v
		}
	}
	if vals, present, ok_f := get_opt_clip_floats(in_map, "src_top", num_clips); !ok_f {
		vs.map_set_error(out_map, "MuxPad: src_top length must match clips length")
		return
	} else if present {
		for v, i in vals {
			d.clips[i].src_top = v
		}
	}
	if vals, present, ok_f := get_opt_clip_floats(in_map, "src_width", num_clips); !ok_f {
		vs.map_set_error(out_map, "MuxPad: src_width length must match clips length")
		return
	} else if present {
		for v, i in vals {
			d.clips[i].src_width = v
		}
	}
	if vals, present, ok_f := get_opt_clip_floats(in_map, "src_height", num_clips); !ok_f {
		vs.map_set_error(out_map, "MuxPad: src_height length must match clips length")
		return
	} else if present {
		for v, i in vals {
			d.clips[i].src_height = v
		}
	}

	d.vi = ref_vi^
	d.vi.width = c.int(out_w)
	d.vi.height = c.int(out_h)

	raw_deps := make([]vs.Filter_Dependency, num_clips + 1)
	defer delete(raw_deps)
	raw_deps[0] = {source = d.prop_src, request_pattern = .Strict_Spatial}
	for entry, i in d.clips {
		raw_deps[i + 1] = {source = entry.node, request_pattern = .No_Frame_Reuse}
	}
	deps := build_deps(raw_deps)

	ok = true
	vs.create_video_filter(api, out_map, "MuxPad", &d.vi, muxpad_get_frame, muxpad_free, .Parallel, deps, d)
}
