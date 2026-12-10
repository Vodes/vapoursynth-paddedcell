package vs

import "core:c"

Api :: struct {
	vsapi:     ^API,
	core:      ^Core,
	frame_ctx: ^Frame_Context,
}

api_init :: #force_inline proc "contextless" (vsapi: ^API, core: ^Core, frame_ctx: ^Frame_Context = nil) -> Api {
	return Api{
		vsapi     = vsapi,
		core      = core,
		frame_ctx = frame_ctx,
	}
}

plugin_config :: #force_inline proc "contextless" (
	vspapi: ^Plugin_API,
	plugin: ^Plugin,
	id: cstring,
	namespace: cstring,
	name: cstring,
	version_major: c.int,
	version_minor: c.int,
	flags: Plugin_Config_Flags = {},
) -> bool {
	return vspapi.configPlugin(id, namespace, name, make_version(version_major, version_minor), API_VERSION, flags, plugin) != 0
}

plugin_function :: #force_inline proc "contextless" (
	vspapi: ^Plugin_API,
	plugin: ^Plugin,
	name: cstring,
	args: cstring,
	return_type: cstring,
	create: Public_Function,
	user_data: rawptr = nil,
) -> bool {
	return vspapi.registerFunction(name, args, return_type, create, user_data, plugin) != 0
}

map_wrap :: #force_inline proc "contextless" (api: Api, m: ^VSMap) -> Map {
	return Map{raw = m, vsapi = api.vsapi}
}

create_map :: #force_inline proc "contextless" (api: Api) -> Map {
	return Map{raw = api.vsapi.createMap(), vsapi = api.vsapi}
}

frame_wrap :: #force_inline proc "contextless" (api: Api, f: ^VSFrame) -> Frame {
	return Frame{raw = f, vsapi = api.vsapi, core = api.core}
}

create_video_filter :: #force_inline proc "contextless" (
	api: Api,
	out: Map,
	name: cstring,
	vi: ^Video_Info,
	get_frame: Filter_Get_Frame,
	free_fn: Filter_Free,
	mode: Filter_Mode,
	deps: []Filter_Dependency,
	instance_data: rawptr,
) {
	api.vsapi.createVideoFilter(out.raw, name, vi, get_frame, free_fn, mode, raw_data(deps), c.int(len(deps)), instance_data, api.core)
}

create_video_filter2 :: #force_inline proc "contextless" (
	api: Api,
	name: cstring,
	vi: ^Video_Info,
	get_frame: Filter_Get_Frame,
	free_fn: Filter_Free,
	mode: Filter_Mode,
	deps: []Filter_Dependency,
	instance_data: rawptr,
) -> ^Node {
	return api.vsapi.createVideoFilter2(name, vi, get_frame, free_fn, mode, raw_data(deps), c.int(len(deps)), instance_data, api.core)
}

create_audio_filter :: #force_inline proc "contextless" (
	api: Api,
	out: Map,
	name: cstring,
	ai: ^Audio_Info,
	get_frame: Filter_Get_Frame,
	free_fn: Filter_Free,
	mode: Filter_Mode,
	deps: []Filter_Dependency,
	instance_data: rawptr,
) {
	api.vsapi.createAudioFilter(out.raw, name, ai, get_frame, free_fn, mode, raw_data(deps), c.int(len(deps)), instance_data, api.core)
}

create_audio_filter2 :: #force_inline proc "contextless" (
	api: Api,
	name: cstring,
	ai: ^Audio_Info,
	get_frame: Filter_Get_Frame,
	free_fn: Filter_Free,
	mode: Filter_Mode,
	deps: []Filter_Dependency,
	instance_data: rawptr,
) -> ^Node {
	return api.vsapi.createAudioFilter2(name, ai, get_frame, free_fn, mode, raw_data(deps), c.int(len(deps)), instance_data, api.core)
}

set_linear_filter :: #force_inline proc "contextless" (api: Api, node: ^Node) -> c.int {
	return api.vsapi.setLinearFilter(node)
}

set_cache_mode :: #force_inline proc "contextless" (api: Api, node: ^Node, mode: Cache_Mode) {
	api.vsapi.setCacheMode(node, mode)
}

set_cache_options :: #force_inline proc "contextless" (api: Api, node: ^Node, fixed_size, max_size, max_history_size: c.int) {
	api.vsapi.setCacheOptions(node, fixed_size, max_size, max_history_size)
}

free_node :: #force_inline proc "contextless" (api: Api, node: ^Node) {
	if node != nil {
		api.vsapi.freeNode(node)
	}
}

add_node_ref :: #force_inline proc "contextless" (api: Api, node: ^Node) -> ^Node {
	return api.vsapi.addNodeRef(node)
}

get_node_type :: #force_inline proc "contextless" (api: Api, node: ^Node) -> Media_Type {
	return api.vsapi.getNodeType(node)
}

get_video_info :: #force_inline proc "contextless" (api: Api, node: ^Node) -> ^Video_Info {
	return api.vsapi.getVideoInfo(node)
}

get_audio_info :: #force_inline proc "contextless" (api: Api, node: ^Node) -> ^Audio_Info {
	return api.vsapi.getAudioInfo(node)
}

request_frame :: #force_inline proc "contextless" (api: Api, node: ^Node, n: c.int) {
	api.vsapi.requestFrameFilter(n, node, api.frame_ctx)
}

get_frame :: #force_inline proc "contextless" (api: Api, node: ^Node, n: c.int) -> (frame: Frame, ok: bool) {
	raw := api.vsapi.getFrameFilter(n, node, api.frame_ctx)
	return Frame{raw = raw, vsapi = api.vsapi, core = api.core}, raw != nil
}

get_frame_sync :: #force_inline proc "contextless" (api: Api, node: ^Node, n: c.int, err_buf: []u8 = nil) -> (frame: Frame, ok: bool) {
	raw := api.vsapi.getFrame(n, node, raw_data(err_buf), c.int(len(err_buf)))
	return Frame{raw = raw, vsapi = api.vsapi, core = api.core}, raw != nil
}

release_frame_early :: #force_inline proc "contextless" (api: Api, node: ^Node, n: c.int) {
	api.vsapi.releaseFrameEarly(node, n, api.frame_ctx)
}

cache_frame :: #force_inline proc "contextless" (api: Api, f: Frame, n: c.int) {
	api.vsapi.cacheFrame(f.raw, n, api.frame_ctx)
}

set_filter_error :: #force_inline proc "contextless" (api: Api, msg: cstring) {
	api.vsapi.setFilterError(msg, api.frame_ctx)
}

new_video_frame :: #force_inline proc "contextless" (api: Api, format: ^Video_Format, width, height: c.int, prop_src: ^VSFrame = nil) -> (frame: Frame, ok: bool) {
	raw := api.vsapi.newVideoFrame(format, width, height, prop_src, api.core)
	return Frame{raw = raw, vsapi = api.vsapi, core = api.core}, raw != nil
}

new_video_frame2 :: #force_inline proc "contextless" (
	api: Api,
	format: ^Video_Format,
	width, height: c.int,
	plane_src: []^VSFrame,
	planes: []c.int,
	prop_src: ^VSFrame = nil,
) -> (frame: Frame, ok: bool) {
	if format == nil || len(plane_src) < int(format.num_planes) || len(planes) < int(format.num_planes) {
		return {}, false
	}
	raw := api.vsapi.newVideoFrame2(format, width, height, raw_data(plane_src), raw_data(planes), prop_src, api.core)
	return Frame{raw = raw, vsapi = api.vsapi, core = api.core}, raw != nil
}

new_video_frame_from_vi :: #force_inline proc "contextless" (api: Api, vi: ^Video_Info, prop_src: ^VSFrame = nil) -> (frame: Frame, ok: bool) {
	return new_video_frame(api, &vi.format, vi.width, vi.height, prop_src)
}

free_frame_raw :: #force_inline proc "contextless" (api: Api, f: ^VSFrame) {
	if f != nil {
		api.vsapi.freeFrame(f)
	}
}

query_video_format :: #force_inline proc "contextless" (
	api: Api,
	color_family: Color_Family,
	sample_type: Sample_Type,
	bits_per_sample: c.int,
	sub_sampling_w: c.int = 0,
	sub_sampling_h: c.int = 0,
) -> (format: Video_Format, ok: bool) {
	ok = api.vsapi.queryVideoFormat(&format, color_family, sample_type, bits_per_sample, sub_sampling_w, sub_sampling_h, api.core) != 0
	return
}

get_video_format_by_id :: #force_inline proc "contextless" (api: Api, id: Preset_Video_Format) -> (format: Video_Format, ok: bool) {
	ok = api.vsapi.getVideoFormatByID(&format, id, api.core) != 0
	return
}

query_video_format_id :: #force_inline proc "contextless" (api: Api, f: Video_Format) -> Preset_Video_Format {
	return api.vsapi.queryVideoFormatID(f.color_family, f.sample_type, f.bits_per_sample, f.sub_sampling_w, f.sub_sampling_h, api.core)
}

get_plugin_by_id :: #force_inline proc "contextless" (api: Api, id: cstring) -> ^Plugin {
	return api.vsapi.getPluginByID(id, api.core)
}

get_plugin_by_namespace :: #force_inline proc "contextless" (api: Api, ns: cstring) -> ^Plugin {
	return api.vsapi.getPluginByNamespace(ns, api.core)
}

invoke :: #force_inline proc "contextless" (api: Api, plugin: ^Plugin, name: cstring, args: Map) -> Map {
	return Map{raw = api.vsapi.invoke(plugin, name, args.raw), vsapi = api.vsapi}
}

log_message :: #force_inline proc "contextless" (api: Api, msg_type: Message_Type, msg: cstring) {
	api.vsapi.logMessage(msg_type, msg, api.core)
}

get_core_info :: #force_inline proc "contextless" (api: Api) -> (info: Core_Info) {
	api.vsapi.getCoreInfo(api.core, &info)
	return
}

get_api_version :: #force_inline proc "contextless" (api: Api) -> c.int {
	return api.vsapi.getAPIVersion()
}
