#version 450

layout(location = 0) in vec3 in_position;
layout(location = 1) in vec2 in_texture_coordinate;
layout(location = 2) in vec4 in_rgba_color;

layout(location = 0) out vec2 texture_coordinate;
layout(location = 1) out vec4 rgba_color;

void main() {
    // UI image geometry shares the OpenGL-oriented coordinate convention.
    gl_Position = vec4(in_position.x, -in_position.y, in_position.z, 1.0);
    texture_coordinate = vec2(in_texture_coordinate.x, 1.0 - in_texture_coordinate.y);
    rgba_color = in_rgba_color;
}
