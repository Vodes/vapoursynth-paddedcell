package vs

import "core:c"

Map :: struct {
	raw:   ^VSMap,
	vsapi: ^API,
}

map_free :: #force_inline proc "contextless" (m: Map) {
	if m.raw != nil {
		m.vsapi.freeMap(m.raw)
	}
}

map_clear :: #force_inline proc "contextless" (m: Map) {
	m.vsapi.clearMap(m.raw)
}

map_copy :: #force_inline proc "contextless" (src, dst: Map) {
	src.vsapi.copyMap(src.raw, dst.raw)
}

map_set_error :: #force_inline proc "contextless" (m: Map, msg: cstring) {
	m.vsapi.mapSetError(m.raw, msg)
}

map_get_error :: #force_inline proc "contextless" (m: Map) -> (msg: cstring, has_error: bool) {
	msg = m.vsapi.mapGetError(m.raw)
	return msg, msg != nil
}

map_num_keys :: #force_inline proc "contextless" (m: Map) -> int {
	return int(m.vsapi.mapNumKeys(m.raw))
}

map_get_key :: #force_inline proc "contextless" (m: Map, index: c.int) -> cstring {
	return m.vsapi.mapGetKey(m.raw, index)
}

map_delete_key :: #force_inline proc "contextless" (m: Map, key: cstring) -> bool {
	return m.vsapi.mapDeleteKey(m.raw, key) != 0
}

map_has_key :: #force_inline proc "contextless" (m: Map, key: cstring) -> bool {
	return m.vsapi.mapNumElements(m.raw, key) >= 0
}

map_num_elements :: #force_inline proc "contextless" (m: Map, key: cstring) -> (count: int, exists: bool) {
	n := int(m.vsapi.mapNumElements(m.raw, key))
	if n < 0 {
		return 0, false
	}
	return n, true
}

map_get_type :: #force_inline proc "contextless" (m: Map, key: cstring) -> Property_Type {
	return m.vsapi.mapGetType(m.raw, key)
}

map_set_empty :: #force_inline proc "contextless" (m: Map, key: cstring, type: Property_Type) -> bool {
	return m.vsapi.mapSetEmpty(m.raw, key, type) == 0
}

map_get_int :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (val: i64, err: Map_Property_Error) {
	val = m.vsapi.mapGetInt(m.raw, key, index, &err)
	return
}

map_get_int_saturated :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (val: c.int, err: Map_Property_Error) {
	val = m.vsapi.mapGetIntSaturated(m.raw, key, index, &err)
	return
}

map_get_int_opt :: #force_inline proc "contextless" (m: Map, key: cstring, default_val: i64, index: c.int = 0) -> (val: i64, ok: bool) {
	v, err := map_get_int(m, key, index)
	if err == .Unset {
		return default_val, true
	}
	return v, err == .Success
}

map_get_int_array :: #force_inline proc "contextless" (m: Map, key: cstring) -> (vals: []i64, err: Map_Property_Error) {
	if _, has_err := map_get_error(m); has_err {
		return nil, .Error
	}
	n, exists := map_num_elements(m, key)
	if !exists {
		return nil, .Unset
	}
	if n == 0 {
		if map_get_type(m, key) != .Int {
			return nil, .Type
		}
		return nil, .Success
	}
	ptr := m.vsapi.mapGetIntArray(m.raw, key, &err)
	if err != .Success || ptr == nil {
		return nil, err == .Success ? .Error : err
	}
	return ptr[:n], .Success
}

map_get_bool :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (val: bool, err: Map_Property_Error) {
	v, e := map_get_int(m, key, index)
	return v != 0, e
}

map_get_bool_opt :: #force_inline proc "contextless" (m: Map, key: cstring, default_val: bool, index: c.int = 0) -> (val: bool, ok: bool) {
	v, err := map_get_int(m, key, index)
	if err == .Unset {
		return default_val, true
	}
	return v != 0, err == .Success
}

map_get_float :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (val: f64, err: Map_Property_Error) {
	val = m.vsapi.mapGetFloat(m.raw, key, index, &err)
	return
}

map_get_float_saturated :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (val: f32, err: Map_Property_Error) {
	val = m.vsapi.mapGetFloatSaturated(m.raw, key, index, &err)
	return
}

map_get_float_opt :: #force_inline proc "contextless" (m: Map, key: cstring, default_val: f64, index: c.int = 0) -> (val: f64, ok: bool) {
	v, err := map_get_float(m, key, index)
	if err == .Unset {
		return default_val, true
	}
	return v, err == .Success
}

map_get_float_array :: #force_inline proc "contextless" (m: Map, key: cstring) -> (vals: []f64, err: Map_Property_Error) {
	if _, has_err := map_get_error(m); has_err {
		return nil, .Error
	}
	n, exists := map_num_elements(m, key)
	if !exists {
		return nil, .Unset
	}
	if n == 0 {
		if map_get_type(m, key) != .Float {
			return nil, .Type
		}
		return nil, .Success
	}
	ptr := m.vsapi.mapGetFloatArray(m.raw, key, &err)
	if err != .Success || ptr == nil {
		return nil, err == .Success ? .Error : err
	}
	return ptr[:n], .Success
}

map_get_data :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (data: string, err: Map_Property_Error) {
	ptr := m.vsapi.mapGetData(m.raw, key, index, &err)
	if err != .Success {
		return "", err
	}
	sz := int(m.vsapi.mapGetDataSize(m.raw, key, index, &err))
	if err != .Success || sz < 0 {
		return "", err == .Success ? .Error : err
	}
	if sz == 0 {
		return "", .Success
	}
	if ptr == nil {
		return "", .Error
	}
	return string(ptr[:sz]), .Success
}

map_get_data_opt :: #force_inline proc "contextless" (m: Map, key: cstring, default_val: string, index: c.int = 0) -> (data: string, ok: bool) {
	s, err := map_get_data(m, key, index)
	if err == .Unset {
		return default_val, true
	}
	return s, err == .Success
}

map_get_data_type_hint :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (hint: Data_Type_Hint, err: Map_Property_Error) {
	hint = m.vsapi.mapGetDataTypeHint(m.raw, key, index, &err)
	return
}

map_get_node :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (node: ^Node, err: Map_Property_Error) {
	node = m.vsapi.mapGetNode(m.raw, key, index, &err)
	if err == .Success && node == nil {
		return nil, .Error
	}
	return
}

map_get_node_vi :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (node: ^Node, vi: ^Video_Info, err: Map_Property_Error) {
	node, err = map_get_node(m, key, index)
	if err != .Success {
		return nil, nil, err
	}
	if m.vsapi.getNodeType(node) != .Video {
		m.vsapi.freeNode(node)
		return nil, nil, .Type
	}
	vi = m.vsapi.getVideoInfo(node)
	return node, vi, .Success
}

map_get_frame :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (frame: ^VSFrame, err: Map_Property_Error) {
	frame = m.vsapi.mapGetFrame(m.raw, key, index, &err)
	if err == .Success && frame == nil {
		return nil, .Error
	}
	return
}

map_get_function :: #force_inline proc "contextless" (m: Map, key: cstring, index: c.int = 0) -> (fn: ^Function, err: Map_Property_Error) {
	fn = m.vsapi.mapGetFunction(m.raw, key, index, &err)
	if err == .Success && fn == nil {
		return nil, .Error
	}
	return
}

map_set_int :: #force_inline proc "contextless" (m: Map, key: cstring, val: i64, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapSetInt(m.raw, key, val, mode) == 0
}

map_set_int_array :: #force_inline proc "contextless" (m: Map, key: cstring, vals: []i64) -> bool {
	dummy: i64
	ptr := len(vals) > 0 ? raw_data(vals) : cast([^]i64)&dummy
	return m.vsapi.mapSetIntArray(m.raw, key, ptr, c.int(len(vals))) == 0
}

map_set_bool :: #force_inline proc "contextless" (m: Map, key: cstring, val: bool, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapSetInt(m.raw, key, val ? 1 : 0, mode) == 0
}

map_set_float :: #force_inline proc "contextless" (m: Map, key: cstring, val: f64, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapSetFloat(m.raw, key, val, mode) == 0
}

map_set_float_array :: #force_inline proc "contextless" (m: Map, key: cstring, vals: []f64) -> bool {
	dummy: f64
	ptr := len(vals) > 0 ? raw_data(vals) : cast([^]f64)&dummy
	return m.vsapi.mapSetFloatArray(m.raw, key, ptr, c.int(len(vals))) == 0
}

map_set_data :: #force_inline proc "contextless" (m: Map, key: cstring, data: string, hint: Data_Type_Hint = .Utf8, mode: Map_Append_Mode = .Replace) -> bool {
	dummy: u8
	ptr := len(data) > 0 ? raw_data(data) : cast([^]u8)&dummy
	return m.vsapi.mapSetData(m.raw, key, ptr, c.int(len(data)), hint, mode) == 0
}

map_set_node :: #force_inline proc "contextless" (m: Map, key: cstring, node: ^Node, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapSetNode(m.raw, key, node, mode) == 0
}

map_consume_node :: #force_inline proc "contextless" (m: Map, key: cstring, node: ^Node, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapConsumeNode(m.raw, key, node, mode) == 0
}

map_set_frame :: #force_inline proc "contextless" (m: Map, key: cstring, f: ^VSFrame, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapSetFrame(m.raw, key, f, mode) == 0
}

map_consume_frame :: #force_inline proc "contextless" (m: Map, key: cstring, f: ^VSFrame, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapConsumeFrame(m.raw, key, f, mode) == 0
}

map_set_function :: #force_inline proc "contextless" (m: Map, key: cstring, fn: ^Function, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapSetFunction(m.raw, key, fn, mode) == 0
}

map_consume_function :: #force_inline proc "contextless" (m: Map, key: cstring, fn: ^Function, mode: Map_Append_Mode = .Replace) -> bool {
	return m.vsapi.mapConsumeFunction(m.raw, key, fn, mode) == 0
}
