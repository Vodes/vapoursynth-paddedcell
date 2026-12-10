package paddedcell

import "base:runtime"
import "core:c"
import vs "../vs"

Unpad_Prop :: enum {
	Target,
	Orig_W,
	Orig_H,
	Padded_W,
	Padded_H,
	Pad_L,
	Pad_T,
}

UNPAD_PROP_SUFFIXES :: [Unpad_Prop]string{
	.Target   = "Target",
	.Orig_W   = "OrigWidth",
	.Orig_H   = "OrigHeight",
	.Padded_W = "PaddedWidth",
	.Padded_H = "PaddedHeight",
	.Pad_L    = "PadLeft",
	.Pad_T    = "PadTop",
}

UnpadData :: struct {
	vi:       vs.Video_Info,
	clip:     ^vs.Node,
	prop_buf: []u8,
	props:    [Unpad_Prop]cstring,
}

unpad_destroy_data :: proc(d: ^UnpadData, api: vs.Api) {
	if d == nil {
		return
	}
	vs.free_node(api, d.clip)
	delete(d.prop_buf)
	free(d)
}

unpad_get_frame :: proc "c" (
	n: c.int,
	activation_reason: vs.Activation_Reason,
	instance_data: rawptr,
	frame_data: ^rawptr,
	frame_ctx: ^vs.Frame_Context,
	core: ^vs.Core,
	vsapi: ^vs.API,
) -> ^vs.VSFrame {
	d := cast(^UnpadData)instance_data
	api := vs.api_init(vsapi, core, frame_ctx)

	#partial switch activation_reason {
	case .Initial:
		vs.request_frame(api, d.clip, n)
	case .All_Frames_Ready:
		src, ok := vs.get_frame(api, d.clip, n)
		if !ok {
			vs.set_filter_error(api, "Unpad: failed to retrieve input frame")
			return nil
		}
		defer vs.frame_free(src)

		props := vs.frame_props_ro(src)
		if target, e_target := vs.map_get_int(props, d.props[.Target]); e_target == .Success {
			if target == 0 {
				return vs.frame_add_ref(src)
			}
		} else if e_target != .Unset {
			vs.set_filter_error(api, "Unpad: invalid Target property type")
			return nil
		}

		orig_w, e_ow := vs.map_get_int(props, d.props[.Orig_W])
		orig_h, e_oh := vs.map_get_int(props, d.props[.Orig_H])
		padded_w, e_pw := vs.map_get_int(props, d.props[.Padded_W])
		padded_h, e_ph := vs.map_get_int(props, d.props[.Padded_H])
		pad_l, e_pl := vs.map_get_int(props, d.props[.Pad_L])
		pad_t, e_pt := vs.map_get_int(props, d.props[.Pad_T])

		errs := [6]vs.Map_Property_Error{e_ow, e_oh, e_pw, e_ph, e_pl, e_pt}
		any_unset := false
		for e in errs {
			if e == .Unset {
				any_unset = true
			} else if e != .Success {
				vs.set_filter_error(api, "Unpad: invalid padding property type")
				return nil
			}
		}
		if any_unset {
			return vs.frame_add_ref(src)
		}
		if orig_w <= 0 || orig_h <= 0 || padded_w <= 0 || padded_h <= 0 {
			return vs.frame_add_ref(src)
		}
		if pad_l < 0 || pad_t < 0 {
			vs.set_filter_error(api, "Unpad: negative pad offset")
			return nil
		}
		if orig_w > padded_w || pad_l > padded_w - orig_w || orig_h > padded_h || pad_t > padded_h - orig_h {
			vs.set_filter_error(api, "Unpad: crop rectangle exceeds padded dimensions")
			return nil
		}

		frame_w, frame_h, _ := vs.frame_dimensions(src)
		if frame_w <= 0 || frame_h <= 0 || padded_w > i64(frame_w) || padded_h > i64(frame_h) || i64(frame_w) % padded_w != 0 || i64(frame_h) % padded_h != 0 {
			vs.set_filter_error(api, "Unpad: frame dimensions are not integer multiples of PaddedWidth/PaddedHeight")
			return nil
		}

		scale_x := frame_w / int(padded_w)
		scale_y := frame_h / int(padded_h)
		crop_x := int(pad_l) * scale_x
		crop_y := int(pad_t) * scale_y
		out_w := int(orig_w) * scale_x
		out_h := int(orig_h) * scale_y

		if !vs.are_valid_dimensions(d.vi.format, crop_x, crop_y) || !vs.are_valid_dimensions(d.vi.format, out_w, out_h) {
			vs.set_filter_error(api, "Unpad: crop bounds are not aligned to subsampling")
			return nil
		}

		if crop_x == 0 && crop_y == 0 && out_w == frame_w && out_h == frame_h {
			return vs.frame_add_ref(src)
		}

		dst, dst_ok := vs.new_video_frame(api, &d.vi.format, c.int(out_w), c.int(out_h), src.raw)
		if !dst_ok {
			vs.set_filter_error(api, "Unpad: failed to allocate output frame")
			return nil
		}

		sub_w_base := int(d.vi.format.sub_sampling_w)
		sub_h_base := int(d.vi.format.sub_sampling_h)
		num_planes := int(d.vi.format.num_planes)
		bps := int(d.vi.format.bytes_per_sample)
		for p in 0 ..< num_planes {
			sub_w := p > 0 ? sub_w_base : 0
			sub_h := p > 0 ? sub_h_base : 0
			px := crop_x >> uint(sub_w)
			py := crop_y >> uint(sub_h)
			cpw := out_w >> uint(sub_w)
			cph := out_h >> uint(sub_h)
			src_stride := vs.frame_stride(src, p)
			dst_stride := vs.frame_stride(dst, p)
			src_ptr := ptr_add(vs.frame_read_ptr(src, p), py * src_stride + px * bps)
			vs.bitblt(vs.frame_write_ptr(dst, p), dst_stride, src_ptr, src_stride, cpw * bps, cph)
		}

		return dst.raw
	}

	return nil
}

unpad_free :: proc "c" (instance_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()
	unpad_destroy_data(cast(^UnpadData)instance_data, vs.api_init(vsapi, core))
}

unpad_create :: proc "c" (in_raw: ^vs.VSMap, out_raw: ^vs.VSMap, user_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()

	api := vs.api_init(vsapi, core)
	in_map := vs.map_wrap(api, in_raw)
	out_map := vs.map_wrap(api, out_raw)

	d := new(UnpadData)
	ok := false
	defer if !ok {
		unpad_destroy_data(d, api)
	}

	clip, vi, err := vs.map_get_node_vi(in_map, "clip")
	if err != .Success {
		vs.map_set_error(out_map, "Unpad: failed to retrieve clip")
		return
	}
	d.clip = clip

	if vi == nil || vi.num_frames <= 0 {
		vs.map_set_error(out_map, "Unpad: clip must have numFrames > 0")
		return
	}
	if !is_float_format(vi.format) {
		vs.map_set_error(out_map, "Unpad: only 16-bit and 32-bit float formats are supported")
		return
	}

	prefix, prefix_ok := vs.map_get_data_opt(in_map, "prop_prefix", "RB_")
	if !prefix_ok || !is_valid_prop_prefix(prefix) {
		vs.map_set_error(out_map, "Unpad: invalid prop_prefix")
		return
	}
	d.prop_buf = make_prefixed_keys(prefix, UNPAD_PROP_SUFFIXES, &d.props)

	d.vi = vi^
	d.vi.width = 0
	d.vi.height = 0

	deps := [1]vs.Filter_Dependency{{source = d.clip, request_pattern = .Strict_Spatial}}

	ok = true
	vs.create_video_filter(api, out_map, "Unpad", &d.vi, unpad_get_frame, unpad_free, .Parallel, deps[:], d)
}
