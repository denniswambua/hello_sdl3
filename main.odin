package main

import "base:runtime"
import "core:fmt"
import "core:log"
import sdl "vendor:sdl3"

default_context: runtime.Context

main :: proc() {
	context.logger = log.create_console_logger()
	default_context = context

	sdl.SetLogPriorities(.VERBOSE)
	// sdl.SetLogOutputFunction(
	// 	proc "c" (
	// 		userdata: rawptr,
	// 		category: sdl.LogCategory,
	// 		priority: sdl.LogPriority,
	// 		message: cstring,
	// 	) {
	// 		context = default_context
	// 		log.debugf("SDL {} [{}]: {}", category, priority, message)
	// 	},
	// 	nil,
	// )

	ok := sdl.Init({.VIDEO}); assert(ok)

	window := sdl.CreateWindow("Hello SDL3", 1280, 780, {}); assert(window != nil)

	gpu := sdl.CreateGPUDevice({.SPIRV, .MSL}, true, nil); assert(gpu != nil)

	ok = sdl.ClaimWindowForGPUDevice(gpu, window); assert(ok)

	vert_shader := load_shader(gpu, "shaders/vertex", .VERTEX)
	frag_shader := load_shader(gpu, "shaders/fragment", .FRAGMENT)

	pipeline := sdl.CreateGPUGraphicsPipeline(
		gpu,
		{
			vertex_shader = vert_shader,
			fragment_shader = frag_shader,
			primitive_type = .TRIANGLELIST,
			target_info = {
				num_color_targets = 1,
				color_target_descriptions = &(sdl.GPUColorTargetDescription {
						format = sdl.GetGPUSwapchainTextureFormat(gpu, window),
					}),
			},
		},
	)

	sdl.ReleaseGPUShader(gpu, vert_shader)
	sdl.ReleaseGPUShader(gpu, frag_shader)

	main_loop: for {
		// process events
		ev: sdl.Event
		for sdl.PollEvent(&ev) {
			#partial switch ev.type {
			case .QUIT:
				break main_loop
			case .KEY_DOWN:
				if ev.key.scancode == .ESCAPE do break main_loop
			}
		}

		// update game state

		// render
		cmd_buf := sdl.AcquireGPUCommandBuffer(gpu)
		swapchain_tex: ^sdl.GPUTexture
		ok = sdl.WaitAndAcquireGPUSwapchainTexture(
			cmd_buf,
			window,
			&swapchain_tex,
			nil,
			nil,
		); assert(ok)

		if swapchain_tex != nil {
			color_target := sdl.GPUColorTargetInfo {
				texture     = swapchain_tex,
				load_op     = .CLEAR,
				clear_color = {0, 0.2, 0.4, 1},
				store_op    = .STORE,
			}
			render_pass := sdl.BeginGPURenderPass(cmd_buf, &color_target, 1, nil)
			sdl.BindGPUGraphicsPipeline(render_pass, pipeline)
			sdl.DrawGPUPrimitives(render_pass, 3, 1, 0, 0)
			sdl.EndGPURenderPass(render_pass)
		}

		ok = sdl.SubmitGPUCommandBuffer(cmd_buf); assert(ok)
	}
}

load_shader :: proc(
	device: ^sdl.GPUDevice,
	name: string,
	stage: sdl.GPUShaderStage,
) -> ^sdl.GPUShader {
	formats := sdl.GetGPUShaderFormats(device)

	path: cstring
	format: sdl.GPUShaderFormat
	entrypoint: cstring
	switch {
	case .MSL in formats:
		// spirv-cross renames `main` to `main0` in generated MSL.
		path = fmt.ctprintf("%s.msl", name)
		format = {.MSL}
		entrypoint = "main0"
	case .SPIRV in formats:
		path = fmt.ctprintf("%s.spv", name)
		format = {.SPIRV}
		entrypoint = "main"
	case:
		log.error("GPU backend supports neither MSL nor SPIR-V shaders")
		return nil
	}

	code_size: uint
	code := sdl.LoadFile(path, &code_size)
	if code == nil {
		fmt.eprintln("Couldn't load shader %s: %s", path, sdl.GetError())
		return nil
	}
	defer sdl.free(code)


	return sdl.CreateGPUShader(
		device,
		{
			code_size = code_size,
			code = ([^]u8)(code),
			entrypoint = entrypoint,
			format = format,
			stage = stage,
		},
	)
}
