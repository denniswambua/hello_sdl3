#!/usr/bin/env bash
set -euo pipefail

# GLSL -> SPIR-V
glslc -fshader-stage=fragment shaders/fragment.glsl -o shaders/fragment.spv
glslc -fshader-stage=vertex shaders/vertex.glsl -o shaders/vertex.spv

# SPIR-V -> MSL (what the SDL3 GPU Metal backend loads on macOS)
spirv-cross shaders/fragment.spv --msl --output shaders/fragment.msl
spirv-cross shaders/vertex.spv --msl --output shaders/vertex.msl

odin build . -debug -out:hello-sdl3

./hello-sdl3
