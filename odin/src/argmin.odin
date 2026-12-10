package paddedcell

import "base:runtime"
import "core:c"
import vs "../vs"

ArgMinData :: struct {
	vi:           vs.Video_Info,
	clips:        []^vs.Node,
	prop_key:     cstring,
	out_prop_key: cstring,
	has_thr:      bool,
	thr:          f64,
	strict_tie:   bool,
}

argmin_destroy_data :: proc(d: ^ArgMinData, api: vs.Api) {
	if d == nil {
		return
	}
	for node in d.clips {
		vs.free_node(api, node)
	}
	delete(d.clips)
	delete(d.prop_key)
	delete(d.out_prop_key)
	free(d)
}

argmin_get_frame :: proc "c" (
	n: c.int,
	activation_reason: vs.Activation_Reason,
	instance_data: rawptr,
	frame_data: ^rawptr,
	frame_ctx: ^vs.Frame_Context,
	core: ^vs.Core,
	vsapi: ^vs.API,
) -> ^vs.VSFrame {
	d := cast(^ArgMinData)instance_data
	api := vs.api_init(vsapi, core, frame_ctx)

	#partial switch activation_reason {
	case .Initial:
		for node in d.clips {
			vs.request_frame(api, node, n)
		}
	case .All_Frames_Ready:
		best_val: f64 = 0.0
		best_idx := 0
		tie_count := 0
		has_best := false

		for node, i in d.clips {
			f, ok := vs.get_frame(api, node, n)
			if !ok {
				vs.set_filter_error(api, "ArgMin: failed to retrieve input frame")
				return nil
			}
			props := vs.frame_props_ro(f)
			err: vs.Map_Property_Error
			val: f64

			#partial switch vs.map_get_type(props, d.prop_key) {
			case .Float:
				val, err = vs.map_get_float(props, d.prop_key)
			case .Int:
				ival: i64
				ival, err = vs.map_get_int(props, d.prop_key)
				val = f64(ival)
			case:
				vs.frame_free(f)
				vs.set_filter_error(api, "ArgMin: property missing or not numeric")
				return nil
			}
			vs.frame_free(f)

			if err != .Success || val != val {
				vs.set_filter_error(api, "ArgMin: property missing or NaN")
				return nil
			}

			if !has_best || val < best_val {
				best_val = val
				best_idx = i + 1
				tie_count = 1
				has_best = true
			} else if val == best_val {
				tie_count += 1
			}
		}

		winner := best_idx
		if (d.has_thr && best_val > d.thr) || (d.strict_tie && tie_count > 1) {
			winner = 0
		}

		dst, ok := vs.new_video_frame(api, &d.vi.format, 1, 1)
		if !ok {
			vs.set_filter_error(api, "ArgMin: failed to allocate output frame")
			return nil
		}
		vs.frame_write_ptr(dst)[0] = 0

		dst_props := vs.frame_props_rw(dst)
		vs.map_set_int(dst_props, d.out_prop_key, i64(winner))
		vs.map_set_float(dst_props, "RB_MinError", best_val)
		return dst.raw
	}

	return nil
}

argmin_free :: proc "c" (instance_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()
	argmin_destroy_data(cast(^ArgMinData)instance_data, vs.api_init(vsapi, core))
}

argmin_create :: proc "c" (in_raw: ^vs.VSMap, out_raw: ^vs.VSMap, user_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()

	api := vs.api_init(vsapi, core)
	in_map := vs.map_wrap(api, in_raw)
	out_map := vs.map_wrap(api, out_raw)

	num_clips, _ := vs.map_num_elements(in_map, "clips")
	if num_clips <= 0 {
		vs.map_set_error(out_map, "ArgMin: at least one clip must be provided")
		return
	}

	d := new(ArgMinData)
	ok := false
	defer if !ok {
		argmin_destroy_data(d, api)
	}

	d.clips = make([]^vs.Node, num_clips)
	ref_vi: ^vs.Video_Info
	for i in 0 ..< num_clips {
		node, vi, err := vs.map_get_node_vi(in_map, "clips", c.int(i))
		if err != .Success {
			vs.map_set_error(out_map, "ArgMin: failed to retrieve clip")
			return
		}
		d.clips[i] = node
		if i == 0 {
			if vi == nil || vi.num_frames <= 0 {
				vs.map_set_error(out_map, "ArgMin: clips must have numFrames > 0")
				return
			}
			ref_vi = vi
		} else if vi == nil || vi.num_frames != ref_vi.num_frames {
			vs.map_set_error(out_map, "ArgMin: all clips must have identical numFrames")
			return
		}
	}

	prop_key, prop_ok := clone_opt_prop_name(in_map, "prop", "PlaneStatsAverage")
	if !prop_ok {
		vs.map_set_error(out_map, "ArgMin: invalid prop name")
		return
	}
	d.prop_key = prop_key

	out_prop_key, out_prop_ok := clone_opt_prop_name(in_map, "out_prop", "RB_Target")
	if !out_prop_ok {
		vs.map_set_error(out_map, "ArgMin: invalid out_prop name")
		return
	}
	d.out_prop_key = out_prop_key

	if thr_val, err := vs.map_get_float(in_map, "thr"); err == .Success {
		if thr_val != thr_val {
			vs.map_set_error(out_map, "ArgMin: thr must not be NaN")
			return
		}
		d.has_thr = true
		d.thr = thr_val
	} else if err != .Unset {
		vs.map_set_error(out_map, "ArgMin: invalid thr value")
		return
	}

	strict_tie, st_ok := vs.map_get_bool_opt(in_map, "strict_tie", false)
	if !st_ok {
		vs.map_set_error(out_map, "ArgMin: invalid strict_tie value")
		return
	}
	d.strict_tie = strict_tie

	gray_fmt, fmt_ok := vs.get_video_format_by_id(api, .Gray8)
	if !fmt_ok {
		vs.map_set_error(out_map, "ArgMin: failed to resolve pfGray8 format")
		return
	}
	d.vi = {
		format     = gray_fmt,
		fps_num    = ref_vi.fps_num,
		fps_den    = ref_vi.fps_den,
		width      = 1,
		height     = 1,
		num_frames = ref_vi.num_frames,
	}

	raw_deps := make([]vs.Filter_Dependency, num_clips)
	defer delete(raw_deps)
	for node, i in d.clips {
		raw_deps[i] = {source = node, request_pattern = .Strict_Spatial}
	}
	deps := build_deps(raw_deps)

	ok = true
	vs.create_video_filter(api, out_map, "ArgMin", &d.vi, argmin_get_frame, argmin_free, .Parallel, deps, d)
}
