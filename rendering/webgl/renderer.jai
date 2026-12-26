#scope_module

GL :: #import "tbx/web/webgl_gl";
using GL;


#scope_export

WebGL_UI_Geometry_Pipeline :: struct {
    program: GLuint;
    vertex_array: GLuint;
    index_buffer: GLuint;
    position_buffer: GLuint;
    color_buffer: GLuint;
}

WebGL_UI_Image_Pipeline :: struct {
    program: GLuint;
    vertex_array: GLuint;
    index_buffer: GLuint;
    position_buffer: GLuint;
    texture_coordinate_buffer: GLuint;
    color_buffer: GLuint;
    texture_sampler_uniform: GLint = -1;
}

WebGL_UI_Renderer :: struct {
    geometry: WebGL_UI_Geometry_Pipeline;
    image: WebGL_UI_Image_Pipeline;
}

init :: (renderer: *WebGL_UI_Renderer) {
    init_geometry_pipeline(*renderer.geometry);
    init_image_pipeline(*renderer.image);
}

render_ui :: (renderer: *WebGL_UI_Renderer, ui_context: *UI.UI_Context) {
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);

    upload_geometry(*renderer.geometry, *ui_context.draw_buffers);
    upload_image(*renderer.image, *ui_context.draw_buffers);
    render_commands(renderer, ui_context, *ui_context.draw_buffers);

    if ui_context.overlay_draw_buffers.commands.count > 0 {
        glDisable(GL_SCISSOR_TEST);
        upload_geometry(*renderer.geometry, *ui_context.overlay_draw_buffers);
        upload_image(*renderer.image, *ui_context.overlay_draw_buffers);
        render_commands(renderer, ui_context, *ui_context.overlay_draw_buffers);
    }

    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_BLEND);
    glEnable(GL_CULL_FACE);
    glEnable(GL_DEPTH_TEST);
}

#scope_file

GEOMETRY_VERTEX_SHADER :: #string END
#version 300 es
precision highp float;
layout(location = 0) in vec3 position;
layout(location = 1) in vec4 rgba_color_in;
out vec4 rgba_color;
void main() {
    gl_Position = vec4(position, 1.0);
    rgba_color = rgba_color_in;
}
END;

GEOMETRY_FRAGMENT_SHADER :: #string END
#version 300 es
precision highp float;
in vec4 rgba_color;
out vec4 fragment_color;
void main() {
    fragment_color = rgba_color;
}
END;

IMAGE_VERTEX_SHADER :: #string END
#version 300 es
precision highp float;
layout(location = 0) in vec3 position;
layout(location = 1) in vec2 texture_coordinate_in;
layout(location = 2) in vec4 rgba_color_in;
out vec2 texture_coordinate;
out vec4 rgba_color;
void main() {
    gl_Position = vec4(position, 1.0);
    texture_coordinate = texture_coordinate_in;
    rgba_color = rgba_color_in;
}
END;

IMAGE_FRAGMENT_SHADER :: #string END
#version 300 es
precision highp float;
in vec2 texture_coordinate;
in vec4 rgba_color;
uniform sampler2D texture_sampler;
out vec4 fragment_color;
void main() {
    fragment_color = texture(texture_sampler, texture_coordinate) * rgba_color;
}
END;

create_program :: (vertex_source: string, fragment_source: string) -> GLuint {
    vertex_shader := glCreateShader(GL_VERTEX_SHADER);
    glShaderSource(vertex_shader, vertex_source);
    glCompileShader(vertex_shader);

    fragment_shader := glCreateShader(GL_FRAGMENT_SHADER);
    glShaderSource(fragment_shader, fragment_source);
    glCompileShader(fragment_shader);

    program := glCreateProgram();
    glAttachShader(program, vertex_shader);
    glAttachShader(program, fragment_shader);
    glLinkProgram(program);
    return program;
}

init_buffer :: (buffer: *GLuint) {
    glGenBuffers(1, buffer);
    glBindBuffer(GL_ARRAY_BUFFER, buffer.*);
    glBufferData(GL_ARRAY_BUFFER, 0, null, GL_STREAM_DRAW);
}

init_geometry_pipeline :: (pipeline: *WebGL_UI_Geometry_Pipeline) {
    pipeline.program = create_program(GEOMETRY_VERTEX_SHADER, GEOMETRY_FRAGMENT_SHADER);
    glGenVertexArrays(1, *pipeline.vertex_array);
    glBindVertexArray(pipeline.vertex_array);

    glGenBuffers(1, *pipeline.index_buffer);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, pipeline.index_buffer);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, 0, null, GL_STREAM_DRAW);

    init_buffer(*pipeline.position_buffer);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 0, null);
    glEnableVertexAttribArray(0);

    init_buffer(*pipeline.color_buffer);
    glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, 0, null);
    glEnableVertexAttribArray(1);
    glBindVertexArray(0);
}

init_image_pipeline :: (pipeline: *WebGL_UI_Image_Pipeline) {
    pipeline.program = create_program(IMAGE_VERTEX_SHADER, IMAGE_FRAGMENT_SHADER);
    pipeline.texture_sampler_uniform = glGetUniformLocation(pipeline.program, "texture_sampler");
    glGenVertexArrays(1, *pipeline.vertex_array);
    glBindVertexArray(pipeline.vertex_array);

    glGenBuffers(1, *pipeline.index_buffer);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, pipeline.index_buffer);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, 0, null, GL_STREAM_DRAW);

    init_buffer(*pipeline.position_buffer);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 0, null);
    glEnableVertexAttribArray(0);

    init_buffer(*pipeline.texture_coordinate_buffer);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 0, null);
    glEnableVertexAttribArray(1);

    init_buffer(*pipeline.color_buffer);
    glVertexAttribPointer(2, 4, GL_FLOAT, GL_FALSE, 0, null);
    glEnableVertexAttribArray(2);
    glBindVertexArray(0);
}

upload_buffer :: (buffer: GLuint, data: *void, byte_count: s64) {
    glBindBuffer(GL_ARRAY_BUFFER, buffer);
    glBufferData(GL_ARRAY_BUFFER, byte_count, data, GL_STREAM_DRAW);
}

upload_index_buffer :: (buffer: GLuint, indices: [..] u32) {
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, buffer);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, indices.count * size_of(u32), indices.data, GL_STREAM_DRAW);
}

upload_geometry :: (pipeline: *WebGL_UI_Geometry_Pipeline, buffers: *UI.UI_Frame_Draw_Buffers) {
    if buffers.geometry_indices.count == 0 return;
    glBindVertexArray(pipeline.vertex_array);
    upload_buffer(pipeline.position_buffer, buffers.geometry_positions.data, buffers.geometry_positions.count * size_of(Vector3));
    upload_buffer(pipeline.color_buffer, buffers.geometry_rgba_colors.data, buffers.geometry_rgba_colors.count * size_of(Vector4));
    upload_index_buffer(pipeline.index_buffer, buffers.geometry_indices);
}

upload_image :: (pipeline: *WebGL_UI_Image_Pipeline, buffers: *UI.UI_Frame_Draw_Buffers) {
    if buffers.image_indices.count == 0 return;
    glBindVertexArray(pipeline.vertex_array);
    upload_buffer(pipeline.position_buffer, buffers.image_positions.data, buffers.image_positions.count * size_of(Vector3));
    upload_buffer(pipeline.texture_coordinate_buffer, buffers.image_texture_coordinates.data, buffers.image_texture_coordinates.count * size_of(Vector2));
    upload_buffer(pipeline.color_buffer, buffers.image_rgba_colors.data, buffers.image_rgba_colors.count * size_of(Vector4));
    upload_index_buffer(pipeline.index_buffer, buffers.image_indices);
}

render_commands :: (
    renderer: *WebGL_UI_Renderer,
    ui_context: *UI.UI_Context,
    buffers: *UI.UI_Frame_Draw_Buffers
) {
    for command: buffers.commands {
        if command.type == {
            case .GEOMETRY;
                if command.index_count == 0 continue;
                glUseProgram(renderer.geometry.program);
                glBindVertexArray(renderer.geometry.vertex_array);
                glDrawElements(GL_TRIANGLES, cast(GLsizei) command.index_count, GL_UNSIGNED_INT,
                               cast(*void) (command.index_offset * size_of(u32)));

            case .IMAGE;
                if command.index_count == 0 || command.texture_handle == UI.UI_TEXTURE_HANDLE_NONE continue;
                glUseProgram(renderer.image.program);
                glBindVertexArray(renderer.image.vertex_array);
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_2D, cast(GLuint) command.texture_handle);
                glUniform1i(renderer.image.texture_sampler_uniform, 0);
                glDrawElements(GL_TRIANGLES, cast(GLsizei) command.index_count, GL_UNSIGNED_INT,
                               cast(*void) (command.index_offset * size_of(u32)));

            case .SCISSOR_PUSH;
                glEnable(GL_SCISSOR_TEST);
                gl_y := ui_context.window_h - (command.scissor_rect.y + command.scissor_rect.h);
                glScissor(
                    cast(GLint) command.scissor_rect.x,
                    cast(GLint) gl_y,
                    cast(GLsizei) max(command.scissor_rect.w, 0),
                    cast(GLsizei) max(command.scissor_rect.h, 0)
                );

            case .SCISSOR_POP;
                glDisable(GL_SCISSOR_TEST);
        }
    }
}

#import "Basic";
#import "Math";
