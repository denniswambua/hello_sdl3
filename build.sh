 glslc -fshader-stage=fragment shaders/fragment.glsl -o shaders/fragment.spv
 glslc -fshader-stage=vertex shaders/vertex.glsl -o shader/vertex.spv

 odin build . -debug -out:hello-sdl3
./hello-sdl3
