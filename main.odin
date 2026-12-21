package main

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:math/linalg"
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
	defer sdl.DestroyWindow(window)

	gpu := sdl.CreateGPUDevice({.SPIRV, .MSL}, true, nil); assert(gpu != nil)
	defer sdl.DestroyGPUDevice(gpu)

	ok = sdl.ClaimWindowForGPUDevice(gpu, window); assert(ok)

	vert_shader := load_shader(gpu, "shaders/vertex", .VERTEX, 1); assert(vert_shader != nil)
	frag_shader := load_shader(gpu, "shaders/fragment", .FRAGMENT, 0); assert(frag_shader != nil)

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
	defer sdl.ReleaseGPUGraphicsPipeline(gpu, pipeline)

	sdl.ReleaseGPUShader(gpu, vert_shader)
	sdl.ReleaseGPUShader(gpu, frag_shader)

	win_w, win_h: i32
	ok = sdl.GetWindowSize(window, &win_w, &win_h); assert(ok)


	rotation := f32(0)
	ROTATION_SPD := linalg.to_radians(f32(90))
	aspect := f32(win_w) / f32(win_h)
	projection := linalg.matrix4_perspective_f32(linalg.to_radians(f32(70)), aspect, 0.1, 1000)
	model_mat := linalg.matrix4_rotate_f32(rotation, {0, 1, 0})

	UBO :: struct {
		mvp: matrix[4, 4]f32,
	}

	last_tick := sdl.GetTicks()
	main_loop: for {
		new_tick := sdl.GetTicks()
		delta_time := f32(new_tick - last_tick) / 1000

		last_tick = new_tick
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

		rotation += ROTATION_SPD * delta_time

		model_mat :=
			linalg.matrix4_translate_f32({0, 0, -2}) *
			linalg.matrix4_rotate_f32(rotation, {0, 1, 0})
		ubo := UBO {
			mvp = projection * model_mat,
		}

		if swapchain_tex != nil {
			color_target := sdl.GPUColorTargetInfo {
				texture     = swapchain_tex,
				load_op     = .CLEAR,
				clear_color = {0, 0.2, 0.4, 1},
				store_op    = .STORE,
			}
			render_pass := sdl.BeginGPURenderPass(cmd_buf, &color_target, 1, nil)
			sdl.BindGPUGraphicsPipeline(render_pass, pipeline)
			sdl.PushGPUVertexUniformData(cmd_buf, 0, &ubo, size_of(ubo))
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
	num_uniform_buffers: u32,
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
		log.errorf("Couldn't load shader %s: %s", path, sdl.GetError())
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
			num_uniform_buffers = num_uniform_buffers,
		},
	)
}
