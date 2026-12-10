package paddedcell

import "base:runtime"
import "core:c"
import vs "../vs"

SelectData :: struct {
	vi:           vs.Video_Info,
	clips:        []^vs.Node,
	default_node: ^vs.Node,
	prop_src:     ^vs.Node,
	ranges:       []Range,
	prop_key:     cstring,
	set_prop:     bool,
}

select_destroy_data :: proc(d: ^SelectData, api: vs.Api) {
	if d == nil {
		return
	}
	for node in d.clips {
		vs.free_node(api, node)
	}
	vs.free_node(api, d.default_node)
	vs.free_node(api, d.prop_src)
	delete(d.clips)
	delete(d.ranges)
	delete(d.prop_key)
	free(d)
}

select_emit :: proc "contextless" (d: ^SelectData, src: vs.Frame, target: int, api: vs.Api) -> ^vs.VSFrame {
	if !d.set_prop {
		return vs.frame_add_ref(src)
	}
	dst, ok := vs.frame_copy(src)
	if !ok {
		vs.set_filter_error(api, "Select: failed to copy output frame")
		return nil
	}
	vs.map_set_int(vs.frame_props_rw(dst), d.prop_key, i64(target))
	return dst.raw
}

select_get_frame :: proc "c" (
	n: c.int,
	activation_reason: vs.Activation_Reason,
	instance_data: rawptr,
	frame_data: ^rawptr,
	frame_ctx: ^vs.Frame_Context,
	core: ^vs.Core,
	vsapi: ^vs.API,
) -> ^vs.VSFrame {
	d := cast(^SelectData)instance_data
	api := vs.api_init(vsapi, core, frame_ctx)

	if d.prop_src == nil {
		#partial switch activation_reason {
		case .Initial:
			target := lookup_range(d.ranges, int(n))
			if target == 0 {
				if d.default_node == nil {
					vs.set_filter_error(api, "Select: frame unassigned and no default clip provided")
					return nil
				}
				vs.request_frame(api, d.default_node, n)
			} else {
				vs.request_frame(api, d.clips[target - 1], n)
			}
		case .All_Frames_Ready:
			target := lookup_range(d.ranges, int(n))
			node := target == 0 ? d.default_node : d.clips[target - 1]
			src, ok := vs.get_frame(api, node, n)
			if !ok {
				vs.set_filter_error(api, "Select: failed to retrieve input frame")
				return nil
			}
			defer vs.frame_free(src)
			return select_emit(d, src, target, api)
		}
		return nil
	}

	// Dynamic prop_src 2-stage mode; frame_data^ packs (target + 1) so target == 0 encodes as 1 != nil.
	#partial switch activation_reason {
	case .Initial:
		frame_data^ = nil
		vs.request_frame(api, d.prop_src, n)
	case .All_Frames_Ready:
		if frame_data^ == nil {
			pf, ok := vs.get_frame(api, d.prop_src, n)
			if !ok {
				vs.set_filter_error(api, "Select: failed to retrieve prop_src frame")
				return nil
			}
			defer vs.frame_free(pf)

			target, t_ok := read_target_prop(api, pf, d.prop_key, len(d.clips), "Select")
			if !t_ok {
				return nil
			}

			node: ^vs.Node
			if target == 0 {
				if d.default_node == nil {
					vs.set_filter_error(api, "Select: frame unassigned and no default clip provided")
					return nil
				}
				node = d.default_node
			} else {
				node = d.clips[target - 1]
			}

			if node == d.prop_src {
				return select_emit(d, pf, target, api)
			}

			frame_data^ = rawptr(uintptr(target + 1))
			vs.request_frame(api, node, n)
			return nil
		}

		target := int(uintptr(frame_data^)) - 1
		node := target == 0 ? d.default_node : d.clips[target - 1]
		src, ok := vs.get_frame(api, node, n)
		if !ok {
			vs.set_filter_error(api, "Select: failed to retrieve input frame")
			return nil
		}
		defer vs.frame_free(src)
		return select_emit(d, src, target, api)
	}

	return nil
}

select_free :: proc "c" (instance_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()
	select_destroy_data(cast(^SelectData)instance_data, vs.api_init(vsapi, core))
}

select_create :: proc "c" (in_raw: ^vs.VSMap, out_raw: ^vs.VSMap, user_data: rawptr, core: ^vs.Core, vsapi: ^vs.API) {
	context = runtime.default_context()

	api := vs.api_init(vsapi, core)
	in_map := vs.map_wrap(api, in_raw)
	out_map := vs.map_wrap(api, out_raw)

	num_clips, _ := vs.map_num_elements(in_map, "clips")
	default_count, _ := vs.map_num_elements(in_map, "default")
	has_default := default_count > 0

	if num_clips == 0 && !has_default {
		vs.map_set_error(out_map, "Select: at least one clip must be provided in clips or default")
		return
	}

	d := new(SelectData)
	ok := false
	defer if !ok {
		select_destroy_data(d, api)
	}

	ref_vi: ^vs.Video_Info
	if num_clips > 0 {
		d.clips = make([]^vs.Node, num_clips)
		for i in 0 ..< num_clips {
			node, vi, err := vs.map_get_node_vi(in_map, "clips", c.int(i))
			if err != .Success {
				vs.map_set_error(out_map, "Select: failed to retrieve clip")
				return
			}
			d.clips[i] = node
			if ref_vi == nil {
				if vi == nil || vi.num_frames <= 0 {
					vs.map_set_error(out_map, "Select: clips must have numFrames > 0")
					return
				}
				ref_vi = vi
			} else if vi == nil || !vs.is_same_video_info(vi^, ref_vi^) || vi.num_frames != ref_vi.num_frames {
				vs.map_set_error(out_map, "Select: all clips must have identical format, width, height, and numFrames")
				return
			}
		}
	}

	if has_default {
		node, vi, err := vs.map_get_node_vi(in_map, "default")
		if err != .Success {
			vs.map_set_error(out_map, "Select: failed to retrieve default clip")
			return
		}
		d.default_node = node
		if ref_vi == nil {
			if vi == nil || vi.num_frames <= 0 {
				vs.map_set_error(out_map, "Select: clips must have numFrames > 0")
				return
			}
			ref_vi = vi
		} else if vi == nil || !vs.is_same_video_info(vi^, ref_vi^) || vi.num_frames != ref_vi.num_frames {
			vs.map_set_error(out_map, "Select: default clip must have identical format, width, height, and numFrames")
			return
		}
	}

	has_ranges := vs.map_has_key(in_map, "ranges")
	has_prop_src := vs.map_has_key(in_map, "prop_src")
	if has_ranges == has_prop_src {
		vs.map_set_error(out_map, "Select: exactly one of ranges or prop_src must be provided")
		return
	}

	if has_prop_src {
		node, pvi, err := vs.map_get_node_vi(in_map, "prop_src")
		if err != .Success {
			vs.map_set_error(out_map, "Select: failed to retrieve prop_src")
			return
		}
		d.prop_src = node
		if pvi == nil || pvi.num_frames < ref_vi.num_frames {
			vs.map_set_error(out_map, "Select: prop_src must have at least as many frames as clips")
			return
		}
	} else {
		raw_ranges, r_err := vs.map_get_int_array(in_map, "ranges")
		if r_err != .Success {
			vs.map_set_error(out_map, "Select: failed to read ranges array")
			return
		}
		parsed, perr := parse_ranges(raw_ranges, num_clips, int(ref_vi.num_frames))
		if perr != .None {
			vs.map_set_error(out_map, range_parse_error_msg(perr, "Select"))
			return
		}
		d.ranges = parsed
	}

	prop_key, prop_ok := clone_opt_prop_name(in_map, "prop", "RB_Target")
	if !prop_ok {
		vs.map_set_error(out_map, "Select: invalid prop name")
		return
	}
	d.prop_key = prop_key

	set_prop, sp_ok := vs.map_get_bool_opt(in_map, "set_prop", false)
	if !sp_ok {
		vs.map_set_error(out_map, "Select: invalid set_prop value")
		return
	}
	d.set_prop = set_prop

	d.vi = ref_vi^

	raw_deps := make([]vs.Filter_Dependency, num_clips + 2)
	defer delete(raw_deps)
	raw_deps[0] = {source = d.prop_src, request_pattern = .Strict_Spatial}
	raw_deps[1] = {source = d.default_node, request_pattern = .No_Frame_Reuse}
	for node, i in d.clips {
		raw_deps[i + 2] = {source = node, request_pattern = .No_Frame_Reuse}
	}
	deps := build_deps(raw_deps)

	ok = true
	vs.create_video_filter(api, out_map, "Select", &d.vi, select_get_frame, select_free, .Parallel, deps, d)
}
