#version 450

layout(location = 0) in vec3 in_position;
layout(location = 1) in vec4 in_rgba_color;

layout(location = 0) out vec4 rgba_color;

void main() {
    // tbx/ui emits the same OpenGL-style NDC used by its original backend.
    // Vulkan's positive-height viewport maps NDC Y in the opposite direction.
    gl_Position = vec4(in_position.x, -in_position.y, in_position.z, 1.0);
    rgba_color = in_rgba_color;
}
