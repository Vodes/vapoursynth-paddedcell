package paddedcell

import "core:strings"
import "core:testing"
import vs "../vs"

PLUGIN_VERSION_MAJOR :: #config(PLUGIN_VERSION_MAJOR, 0)
PLUGIN_VERSION_MINOR :: #config(PLUGIN_VERSION_MINOR, 1)

@(export)
VapourSynthPluginInit2 :: proc "c" (plugin: ^vs.Plugin, vspapi: ^vs.Plugin_API) {
	if !vs.plugin_config(
		vspapi,
		plugin,
		"pw.vodes.paddedcell",
		"paddedcell",
		"PaddedCell Multi-Rescale Mux & Pad",
		PLUGIN_VERSION_MAJOR,
		PLUGIN_VERSION_MINOR,
	) {
		return
	}

	vs.plugin_function(
		vspapi,
		plugin,
		"MuxPad",
		"clips:vnode[];ranges:int[]:opt:empty;prop_src:vnode:opt;prop:data:opt;width:int:opt;height:int:opt;mod:int:opt;mod_w:int:opt;mod_h:int:opt;mode:int:opt;align:int:opt;fill:float:opt;src_left:float[]:opt;src_top:float[]:opt;src_width:float[]:opt;src_height:float[]:opt;prop_prefix:data:opt;",
		"clip:vnode;",
		muxpad_create,
	)

	vs.plugin_function(
		vspapi,
		plugin,
		"Select",
		"clips:vnode[]:empty;default:vnode:opt;ranges:int[]:opt:empty;prop_src:vnode:opt;prop:data:opt;set_prop:int:opt;",
		"clip:vnode;",
		select_create,
	)

	vs.plugin_function(
		vspapi,
		plugin,
		"ArgMin",
		"clips:vnode[];prop:data:opt;out_prop:data:opt;thr:float:opt;strict_tie:int:opt;",
		"clip:vnode;",
		argmin_create,
	)

	vs.plugin_function(
		vspapi,
		plugin,
		"Unpad",
		"clip:vnode;prop_prefix:data:opt;",
		"clip:vnode;",
		unpad_create,
	)
}

is_float_format :: proc "contextless" (fmt: vs.Video_Format) -> bool {
	return fmt.color_family != .Undefined &&
		fmt.sample_type == .Float &&
		((fmt.bits_per_sample == 16 && fmt.bytes_per_sample == 2) ||
			(fmt.bits_per_sample == 32 && fmt.bytes_per_sample == 4))
}

is_valid_prop_name :: proc "contextless" (s: string) -> bool {
	if len(s) == 0 {
		return false
	}
	for i in 0 ..< len(s) {
		ch := s[i]
		is_alpha := (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_'
		is_digit := ch >= '0' && ch <= '9'
		if i == 0 ? !is_alpha : (!is_alpha && !is_digit) {
			return false
		}
	}
	return true
}

is_valid_prop_prefix :: proc "contextless" (prefix: string) -> bool {
	return len(prefix) == 0 || is_valid_prop_name(prefix)
}

clone_opt_prop_name :: proc(m: vs.Map, key: cstring, default_val: string) -> (res: cstring, ok: bool) {
	s := vs.map_get_data_opt(m, key, default_val) or_return
	if !is_valid_prop_name(s) {
		return nil, false
	}
	return strings.clone_to_cstring(s), true
}

const_cstr :: #force_inline proc "contextless" ($S: string) -> cstring {
	DATA :: S + "\x00"
	return cstring(raw_data(DATA))
}

make_prefixed_keys :: proc(prefix: string, suffixes: [$E]string, out_keys: ^[E]cstring, allocator := context.allocator) -> []u8 {
	total := 0
	for s in suffixes {
		total += len(prefix) + len(s) + 1
	}
	buf := make([]u8, total, allocator)
	pos := 0
	for s, k in suffixes {
		out_keys[k] = cstring(&buf[pos])
		copy(buf[pos:], prefix)
		pos += len(prefix)
		copy(buf[pos:], s)
		pos += len(s)
		buf[pos] = 0
		pos += 1
	}
	return buf
}

// Deduplicates dependencies in-place by source pointer, keeping the most permissive pattern (.General < .No_Frame_Reuse < .Strict_Spatial).
build_deps :: proc "contextless" (deps: []vs.Filter_Dependency) -> []vs.Filter_Dependency {
	out := 0
	for dep in deps {
		if dep.source == nil {
			continue
		}
		found := false
		for i in 0 ..< out {
			if deps[i].source == dep.source {
				if dep.request_pattern < deps[i].request_pattern {
					deps[i].request_pattern = dep.request_pattern
				}
				found = true
				break
			}
		}
		if !found {
			deps[out] = dep
			out += 1
		}
	}
	return deps[:out]
}

read_target_prop :: proc "contextless" (
	api: vs.Api,
	pf: vs.Frame,
	prop_key: cstring,
	num_clips: int,
	$FILTER: string,
) -> (target: int, ok: bool) {
	val, err := vs.map_get_int(vs.frame_props_ro(pf), prop_key)
	#partial switch err {
	case .Unset:
		return 0, true
	case .Success:
		if val < 0 || val > i64(num_clips) {
			vs.set_filter_error(api, const_cstr(FILTER + ": target property value out of range"))
			return 0, false
		}
		return int(val), true
	case:
		vs.set_filter_error(api, const_cstr(FILTER + ": failed to read target property as int"))
		return 0, false
	}
}

@(test)
test_prop_name_and_keys :: proc(t: ^testing.T) {
	testing.expect(t, is_valid_prop_name("RB_Target"))
	testing.expect(t, is_valid_prop_name("_a0Z"))
	testing.expect(t, !is_valid_prop_name(""))
	testing.expect(t, !is_valid_prop_name("0abc"))
	testing.expect(t, !is_valid_prop_name("RB-Target"))
	testing.expect(t, !is_valid_prop_name("RB\x00Target"))
	testing.expect(t, is_valid_prop_prefix(""))
	testing.expect(t, is_valid_prop_prefix("RB_"))
	testing.expect(t, !is_valid_prop_prefix("1_"))

	Test_Key :: enum { Target, Orig_W }
	suffixes := [Test_Key]string{.Target = "Target", .Orig_W = "OrigWidth"}
	keys: [Test_Key]cstring
	buf := make_prefixed_keys("RB_", suffixes, &keys)
	defer delete(buf)
	testing.expect_value(t, string(keys[.Target]), "RB_Target")
	testing.expect_value(t, string(keys[.Orig_W]), "RB_OrigWidth")

	empty_buf := make_prefixed_keys("", suffixes, &keys)
	defer delete(empty_buf)
	testing.expect_value(t, string(keys[.Target]), "Target")
	testing.expect_value(t, string(keys[.Orig_W]), "OrigWidth")
}

@(test)
test_build_deps_dedup :: proc(t: ^testing.T) {
	n1 := cast(^vs.Node)uintptr(0x1000)
	n2 := cast(^vs.Node)uintptr(0x2000)
	raw := [5]vs.Filter_Dependency{
		{source = nil, request_pattern = .Strict_Spatial},
		{source = n1, request_pattern = .Strict_Spatial},
		{source = n2, request_pattern = .No_Frame_Reuse},
		{source = n1, request_pattern = .No_Frame_Reuse},
		{source = n2, request_pattern = .General},
	}
	deps := build_deps(raw[:])
	testing.expect_value(t, len(deps), 2)
	testing.expect_value(t, deps[0], vs.Filter_Dependency{source = n1, request_pattern = .No_Frame_Reuse})
	testing.expect_value(t, deps[1], vs.Filter_Dependency{source = n2, request_pattern = .General})
}
