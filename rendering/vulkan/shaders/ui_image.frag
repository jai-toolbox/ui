#version 450

layout(location = 0) in vec2 texture_coordinate;
layout(location = 1) in vec4 rgba_color;

layout(set = 0, binding = 0) uniform sampler2D image_texture;

layout(location = 0) out vec4 fragment_color;

void main() {
    fragment_color = texture(image_texture, texture_coordinate) * rgba_color;
}
