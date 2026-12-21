# hello_sdl3

A minimal "hello triangle" written in [Odin](https://odin-lang.org) using the **SDL3 GPU API**
(`vendor:sdl3`). It opens a 1280x780 window, builds one graphics pipeline, and draws a single
solid red triangle on a dark blue background. Press `Esc` or close the window to quit.

The point of the project is the shader toolchain rather than the triangle: the shaders are
authored once in **GLSL**, compiled to **SPIR-V** with `glslc`, and then translated to
**MSL (Metal Shading Language)** with `spirv-cross`. At runtime the program asks SDL which
shader formats the GPU backend accepts and loads whichever is available, so the same source
works on Metal (macOS) and Vulkan (Linux/Windows).

## Requirements

| Requirement | Tested with | Notes |
| --- | --- | --- |
| macOS on Apple Silicon | macOS 26.5 | The Metal backend is the default here. Other platforms should work via the SPIR-V path but are untested. |
| [Odin](https://odin-lang.org/docs/install/) | `dev-2026-12:709b1cf51` | Needs a recent `dev-` build, since `vendor:sdl3` tracks the SDL3 ABI. |
| [SDL3](https://github.com/libsdl-org/SDL/releases) | 3.4.20 | Development library; the binary links `libSDL3.dylib`. |
| `glslc` (shaderc) | v2026.4 | Compiles GLSL to SPIR-V. Ships with the LunarG Vulkan SDK. |
| `spirv-cross` | vulkan-sdk-1.4.363 | Translates SPIR-V to MSL. Ships with the LunarG Vulkan SDK. |

### Installing the requirements

```sh
# Odin: follow the official install guide, then make sure `odin` is on your PATH.
brew install sdl3

# glslc + spirv-cross: install the LunarG Vulkan SDK, then put its bin/ on your PATH.
# https://vulkan.lunarg.com/sdk/home#mac
# (Alternatively: `brew install glslang shaderc spirv-cross`)
```

Verify everything is reachable:

```sh
odin version
glslc --version
spirv-cross --version
ls "$(brew --prefix sdl3)/lib/libSDL3.dylib"
```

## Build and run

```sh
./build.sh
```

`build.sh` runs the whole pipeline and stops at the first failure (`set -euo pipefail`):

1. `glslc` compiles `shaders/vertex.glsl` and `shaders/fragment.glsl` to `.spv`.
2. `spirv-cross --msl` translates those `.spv` files to `.msl`.
3. `odin build . -debug -out:hello-sdl3` builds the executable.
4. `./hello-sdl3` launches it.

The individual steps, if you want to run them by hand:

```sh
glslc -fshader-stage=vertex   shaders/vertex.glsl   -o shaders/vertex.spv
glslc -fshader-stage=fragment shaders/fragment.glsl -o shaders/fragment.spv
spirv-cross shaders/vertex.spv   --msl --output shaders/vertex.msl
spirv-cross shaders/fragment.spv --msl --output shaders/fragment.msl
odin build . -debug -out:hello-sdl3
./hello-sdl3
```

> **Note:** `main.odin` loads shaders by bare name, so the program looks for `vertex.msl` /
> `fragment.msl` in the *current working directory*, not in `shaders/`. Running `./hello-sdl3`
> from the repository root therefore fails to find them ("Couldn't load shader vertex.msl").
> Either launch it from inside `shaders/` or change the two `load_shader` calls to pass
> `"shaders/vertex"` and `"shaders/fragment"`.

## Project layout

```
main.odin          SDL3 GPU setup, pipeline creation, render loop
build.sh           shader compilation + build + run
shaders/
  vertex.glsl      positions a triangle from gl_VertexIndex
  fragment.glsl    outputs flat red
  *.spv            generated SPIR-V (build artifact)
  *.msl            generated Metal Shading Language (build artifact)
```

## How it works

`main.odin` is a single file and follows the usual SDL3 GPU flow:

- `SDL_Init(VIDEO)`, create the window, then `SDL_CreateGPUDevice({.SPIRV, .MSL}, true, nil)`
  — debug mode on, driver left to SDL's default choice.
- `load_shader` checks `SDL_GetGPUShaderFormats` and prefers MSL when the backend supports it,
  falling back to SPIR-V. Note that `spirv-cross` renames the GLSL `main` to `main0`, so the
  entry point name has to match the format.
- One `GPUGraphicsPipeline` with a triangle list, no vertex buffer at all — the vertex shader
  derives positions from `gl_VertexIndex` — and the swapchain's format as the color target.
- The loop polls events, acquires a command buffer and swapchain texture, does a
  `CLEAR` + `STORE` render pass, draws 3 vertices, and submits.
