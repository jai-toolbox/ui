#version 450

layout(location = 0) in vec4 rgba_color;
layout(location = 0) out vec4 fragment_color;

void main() {
    fragment_color = rgba_color;
}
