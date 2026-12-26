#scope_file
#import "File";
#import "Math";
#import "Vulkan";

#scope_export

VULKAN_UI_MAX_VERTICES :: UI.UI_RENDER_BATCH_MAX_VERTICES * 2;
VULKAN_UI_MAX_INDICES  :: UI.UI_RENDER_BATCH_MAX_INDICES * 2;

VULKAN_UI_GEOMETRY_VERTEX_SHADER_CODE   :: #run,host -> string {
    #import "Basic";
    #import "File";
    source, success := read_entire_file(tprint("%shaders/ui_geometry.vert.spv", #filepath));
    assert(success);
    return source;
}
VULKAN_UI_GEOMETRY_FRAGMENT_SHADER_CODE :: #run,host -> string {
    #import "Basic";
    #import "File";
    source, success := read_entire_file(tprint("%shaders/ui_geometry.frag.spv", #filepath));
    assert(success);
    return source;
}
VULKAN_UI_IMAGE_VERTEX_SHADER_CODE      :: #run,host -> string {
    #import "Basic";
    #import "File";
    source, success := read_entire_file(tprint("%shaders/ui_image.vert.spv", #filepath));
    assert(success);
    return source;
}
VULKAN_UI_IMAGE_FRAGMENT_SHADER_CODE    :: #run,host -> string {
    #import "Basic";
    #import "File";
    source, success := read_entire_file(tprint("%shaders/ui_image.frag.spv", #filepath));
    assert(success);
    return source;
}

Vulkan_UI_Mapped_Buffer :: struct {
    buffer: VkBuffer;
    allocation: VkDeviceMemory;
    mapped_pointer: *void;
}

Vulkan_UI_Frame_Buffers :: struct {
    geometry_positions: Vulkan_UI_Mapped_Buffer;
    geometry_colors:    Vulkan_UI_Mapped_Buffer;
    geometry_indices:   Vulkan_UI_Mapped_Buffer;


    image_positions:           Vulkan_UI_Mapped_Buffer;
    image_texture_coordinates: Vulkan_UI_Mapped_Buffer;
    image_colors:              Vulkan_UI_Mapped_Buffer;
    image_indices:             Vulkan_UI_Mapped_Buffer;
}

Vulkan_UI_Pipeline_Kind :: enum {
    GEOMETRY;
    IMAGE;
}

Vulkan_UI_Pipeline :: struct {
    renderer: *VK.Renderer;
    glyph_atlas: Vulkan_Glyph_Atlas;

    geometry_pipeline_layout: VkPipelineLayout;
    geometry_pipeline:        VkPipeline;
    image_pipeline_layout:    VkPipelineLayout;
    image_pipeline:           VkPipeline;

    frame_buffers: [VK.FRAMES_IN_FLIGHT] Vulkan_UI_Frame_Buffers;
}

Vulkan_UI_Draw_Buffer_Offsets :: struct {
    geometry_vertex_count: u64;
    geometry_index_count:  u64;
    image_vertex_count:    u64;
    image_index_count:     u64;
}

create_mapped_vulkan_ui_buffer :: (
    pipeline: *Vulkan_UI_Pipeline,
    byte_count: u64,
    usage: VkBufferUsageFlags,
    output: *Vulkan_UI_Mapped_Buffer
) -> success: bool {
    memory_properties := cast(VkMemoryPropertyFlags) (.HOST_VISIBLE_BIT | .HOST_COHERENT_BIT);
    if !VK.create_buffer(pipeline.renderer, byte_count, usage, memory_properties, *output.buffer, *output.allocation) return false;
    return VK.check_vk(
        vkMapMemory(pipeline.renderer.device, output.allocation, 0, byte_count, 0, *output.mapped_pointer),
        "map Vulkan UI streaming buffer"
    );
}

destroy_mapped_vulkan_ui_buffer :: (device: VkDevice, buffer: *Vulkan_UI_Mapped_Buffer) {
    if buffer.mapped_pointer && buffer.allocation vkUnmapMemory(device, buffer.allocation);
    if buffer.buffer     vkDestroyBuffer(device, buffer.buffer, null);
    if buffer.allocation vkFreeMemory(device, buffer.allocation, null);
    buffer.* = .{};
}

create_vulkan_ui_frame_buffers :: (pipeline: *Vulkan_UI_Pipeline) -> success: bool {
    for *buffers: pipeline.frame_buffers {
        if !create_mapped_vulkan_ui_buffer(pipeline, cast(u64) VULKAN_UI_MAX_VERTICES * size_of(Vector3), .VERTEX_BUFFER_BIT, *buffers.geometry_positions) ||
           !create_mapped_vulkan_ui_buffer(pipeline, cast(u64) VULKAN_UI_MAX_VERTICES * size_of(Vector4), .VERTEX_BUFFER_BIT, *buffers.geometry_colors) ||
           !create_mapped_vulkan_ui_buffer(pipeline, cast(u64) VULKAN_UI_MAX_INDICES  * size_of(u32),     .INDEX_BUFFER_BIT,  *buffers.geometry_indices) ||
           !create_mapped_vulkan_ui_buffer(pipeline, cast(u64) VULKAN_UI_MAX_VERTICES * size_of(Vector3), .VERTEX_BUFFER_BIT, *buffers.image_positions) ||
           !create_mapped_vulkan_ui_buffer(pipeline, cast(u64) VULKAN_UI_MAX_VERTICES * size_of(Vector2), .VERTEX_BUFFER_BIT, *buffers.image_texture_coordinates) ||
           !create_mapped_vulkan_ui_buffer(pipeline, cast(u64) VULKAN_UI_MAX_VERTICES * size_of(Vector4), .VERTEX_BUFFER_BIT, *buffers.image_colors) ||
           !create_mapped_vulkan_ui_buffer(pipeline, cast(u64) VULKAN_UI_MAX_INDICES  * size_of(u32),     .INDEX_BUFFER_BIT,  *buffers.image_indices) {
            return false;
        }
    }
    return true;
}

create_vulkan_ui_pipeline_layouts :: (pipeline: *Vulkan_UI_Pipeline) -> success: bool {
    geometry_layout_info: VkPipelineLayoutCreateInfo;
    if !VK.check_vk(
        vkCreatePipelineLayout(pipeline.renderer.device, *geometry_layout_info, null, *pipeline.geometry_pipeline_layout),
        "create Vulkan UI geometry pipeline layout"
    ) return false;

    descriptor_set_layout := pipeline.glyph_atlas.layout;

    image_layout_info: VkPipelineLayoutCreateInfo;
    image_layout_info.setLayoutCount = 1;
    image_layout_info.pSetLayouts = *descriptor_set_layout;
    return VK.check_vk(
        vkCreatePipelineLayout(pipeline.renderer.device, *image_layout_info, null, *pipeline.image_pipeline_layout),
        "create Vulkan UI image pipeline layout"
    );
}

create_vulkan_ui_graphics_pipeline :: (
    pipeline: *Vulkan_UI_Pipeline,
    kind: Vulkan_UI_Pipeline_Kind,
    pipeline_layout: VkPipelineLayout,
    output_pipeline: *VkPipeline
) -> success: bool {
    vertex_shader_code: string;
    fragment_shader_code: string;
    if kind == {
        case .GEOMETRY;
            vertex_shader_code = VULKAN_UI_GEOMETRY_VERTEX_SHADER_CODE;
            fragment_shader_code = VULKAN_UI_GEOMETRY_FRAGMENT_SHADER_CODE;
        case .IMAGE;
            vertex_shader_code = VULKAN_UI_IMAGE_VERTEX_SHADER_CODE;
            fragment_shader_code = VULKAN_UI_IMAGE_FRAGMENT_SHADER_CODE;
    }

    vertex_module, vertex_ok := VK.create_shader_module(pipeline.renderer.device, vertex_shader_code, "Vulkan UI vertex");
    fragment_module, fragment_ok := VK.create_shader_module(pipeline.renderer.device, fragment_shader_code, "Vulkan UI fragment");
    if !vertex_ok || !fragment_ok {
        if vertex_module   vkDestroyShaderModule(pipeline.renderer.device, vertex_module, null);
        if fragment_module vkDestroyShaderModule(pipeline.renderer.device, fragment_module, null);
        return false;
    }
    defer vkDestroyShaderModule(pipeline.renderer.device, fragment_module, null);
    defer vkDestroyShaderModule(pipeline.renderer.device, vertex_module, null);

    gpu_rendering_pipeline_stages: [2] VkPipelineShaderStageCreateInfo;
    gpu_rendering_pipeline_stages[0].stage = .VERTEX_BIT;
    gpu_rendering_pipeline_stages[0].module = vertex_module;
    gpu_rendering_pipeline_stages[0].pName = "main";
    gpu_rendering_pipeline_stages[1].stage = .FRAGMENT_BIT;
    gpu_rendering_pipeline_stages[1].module = fragment_module;
    gpu_rendering_pipeline_stages[1].pName = "main";

    vertex_bindings: [3] VkVertexInputBindingDescription;
    vertex_attributes: [3] VkVertexInputAttributeDescription;
    vertex_binding_count: u32;
    vertex_attribute_count: u32;
    if kind == .GEOMETRY {
        vertex_bindings[0] = .{0, cast(u32) size_of(Vector3), .VERTEX};
        vertex_bindings[1] = .{1, cast(u32) size_of(Vector4), .VERTEX};
        vertex_attributes[0] = .{0, 0, .R32G32B32_SFLOAT, 0};
        vertex_attributes[1] = .{1, 1, .R32G32B32A32_SFLOAT, 0};
        vertex_binding_count = 2;
        vertex_attribute_count = 2;
    } else {
        vertex_bindings[0] = .{0, cast(u32) size_of(Vector3), .VERTEX};
        vertex_bindings[1] = .{1, cast(u32) size_of(Vector2), .VERTEX};
        vertex_bindings[2] = .{2, cast(u32) size_of(Vector4), .VERTEX};
        vertex_attributes[0] = .{0, 0, .R32G32B32_SFLOAT, 0};
        vertex_attributes[1] = .{1, 1, .R32G32_SFLOAT, 0};
        vertex_attributes[2] = .{2, 2, .R32G32B32A32_SFLOAT, 0};
        vertex_binding_count = 3;
        vertex_attribute_count = 3;
    }

    vertex_input: VkPipelineVertexInputStateCreateInfo;
    vertex_input.vertexBindingDescriptionCount = vertex_binding_count;
    vertex_input.pVertexBindingDescriptions = vertex_bindings.data;
    vertex_input.vertexAttributeDescriptionCount = vertex_attribute_count;
    vertex_input.pVertexAttributeDescriptions = vertex_attributes.data;

    input_assembly: VkPipelineInputAssemblyStateCreateInfo;
    input_assembly.topology = .TRIANGLE_LIST;

    viewport_state: VkPipelineViewportStateCreateInfo;
    viewport_state.viewportCount = 1;
    viewport_state.scissorCount = 1;

    rasterizer: VkPipelineRasterizationStateCreateInfo;
    rasterizer.polygonMode = .FILL;
    rasterizer.cullMode = .NONE;
    rasterizer.frontFace = .CLOCKWISE;
    rasterizer.lineWidth = 1.0;

    multisampling: VkPipelineMultisampleStateCreateInfo;
    multisampling.rasterizationSamples = ._1_BIT;

    depth_stencil: VkPipelineDepthStencilStateCreateInfo;
    depth_stencil.depthTestEnable = VK_FALSE;
    depth_stencil.depthWriteEnable = VK_FALSE;

    blend_attachment: VkPipelineColorBlendAttachmentState;
    blend_attachment.blendEnable = VK_TRUE;
    blend_attachment.srcColorBlendFactor = .SRC_ALPHA;
    blend_attachment.dstColorBlendFactor = .ONE_MINUS_SRC_ALPHA;
    blend_attachment.colorBlendOp = .ADD;
    blend_attachment.srcAlphaBlendFactor = .ONE;
    blend_attachment.dstAlphaBlendFactor = .ONE_MINUS_SRC_ALPHA;
    blend_attachment.alphaBlendOp = .ADD;
    blend_attachment.colorWriteMask = .R_BIT | .G_BIT | .B_BIT | .A_BIT;

    color_blending: VkPipelineColorBlendStateCreateInfo;
    color_blending.attachmentCount = 1;
    color_blending.pAttachments = *blend_attachment;

    dynamic_states := VkDynamicState.[.VIEWPORT, .SCISSOR];
    dynamic_state: VkPipelineDynamicStateCreateInfo;
    dynamic_state.dynamicStateCount = dynamic_states.count;
    dynamic_state.pDynamicStates = dynamic_states.data;

    pipeline_info: VkGraphicsPipelineCreateInfo;
    pipeline_info.stageCount = gpu_rendering_pipeline_stages.count;
    pipeline_info.pStages = gpu_rendering_pipeline_stages.data;
    pipeline_info.pVertexInputState = *vertex_input;
    pipeline_info.pInputAssemblyState = *input_assembly;
    pipeline_info.pViewportState = *viewport_state;
    pipeline_info.pRasterizationState = *rasterizer;
    pipeline_info.pMultisampleState = *multisampling;
    pipeline_info.pDepthStencilState = *depth_stencil;
    pipeline_info.pColorBlendState = *color_blending;
    pipeline_info.pDynamicState = *dynamic_state;
    pipeline_info.layout = pipeline_layout;
    pipeline_info.renderPass = pipeline.renderer.render_pass;
    pipeline_info.subpass = 0;

    return VK.check_vk(
        vkCreateGraphicsPipelines(pipeline.renderer.device, VK_NULL_HANDLE, 1, *pipeline_info, null, output_pipeline),
        "create Vulkan UI graphics pipeline"
    );
}

create_vulkan_ui_graphics_pipelines :: (pipeline: *Vulkan_UI_Pipeline) -> success: bool {
    return create_vulkan_ui_graphics_pipeline(pipeline, .GEOMETRY, pipeline.geometry_pipeline_layout, *pipeline.geometry_pipeline) &&
           create_vulkan_ui_graphics_pipeline(pipeline, .IMAGE, pipeline.image_pipeline_layout, *pipeline.image_pipeline);
}

init :: (
    pipeline: *Vulkan_UI_Pipeline,
    renderer: *VK.Renderer
) -> success: bool {
    pipeline.renderer = renderer;
    if !init(*pipeline.glyph_atlas, renderer) ||
       !create_vulkan_ui_pipeline_layouts(pipeline) ||
       !create_vulkan_ui_graphics_pipelines(pipeline) ||
       !create_vulkan_ui_frame_buffers(pipeline) {
        deinit(pipeline);
        return false;
    }

    return true;
}

vulkan_ui_draw_buffer_counts_fit :: (
    draw_buffers: *UI.UI_Frame_Draw_Buffers,
    overlay_draw_buffers: *UI.UI_Frame_Draw_Buffers
) -> (fit: bool) {
    fit := draw_buffers.geometry_positions.count + overlay_draw_buffers.geometry_positions.count <= VULKAN_UI_MAX_VERTICES &&
          draw_buffers.geometry_indices.count + overlay_draw_buffers.geometry_indices.count <= VULKAN_UI_MAX_INDICES &&
          draw_buffers.image_positions.count + overlay_draw_buffers.image_positions.count <= VULKAN_UI_MAX_VERTICES &&
          draw_buffers.image_indices.count + overlay_draw_buffers.image_indices.count <= VULKAN_UI_MAX_INDICES;
    if !fit print("Vulkan UI draw data exceeded its per-frame streaming-buffer capacity.\n");
    return fit;
}

copy_ui_arrays_to_mapped_vulkan_buffer :: (
    mapped_destination: *void,
    first: [] $T,
    second: [] T
) {
    first_bytes := first.count * size_of(T);
    second_bytes := second.count * size_of(T);
    if first_bytes > 0 memcpy(mapped_destination, first.data, first_bytes);
    if second_bytes > 0 memcpy(cast(*u8) mapped_destination + first_bytes, second.data, second_bytes);
}

copy_vulkan_ui_draw_data_to_mapped_buffers :: (
    pipeline: *Vulkan_UI_Pipeline,
    frame_index: u32,
    draw_buffers: *UI.UI_Frame_Draw_Buffers,
    overlay_draw_buffers: *UI.UI_Frame_Draw_Buffers
) -> success: bool {
    if !vulkan_ui_draw_buffer_counts_fit(draw_buffers, overlay_draw_buffers) return false;
    buffers := *pipeline.frame_buffers[frame_index];

    copy_ui_arrays_to_mapped_vulkan_buffer(buffers.geometry_positions.mapped_pointer, draw_buffers.geometry_positions, overlay_draw_buffers.geometry_positions);
    copy_ui_arrays_to_mapped_vulkan_buffer(buffers.geometry_colors.mapped_pointer, draw_buffers.geometry_rgba_colors, overlay_draw_buffers.geometry_rgba_colors);
    copy_ui_arrays_to_mapped_vulkan_buffer(buffers.geometry_indices.mapped_pointer, draw_buffers.geometry_indices, overlay_draw_buffers.geometry_indices);
    copy_ui_arrays_to_mapped_vulkan_buffer(buffers.image_positions.mapped_pointer, draw_buffers.image_positions, overlay_draw_buffers.image_positions);
    copy_ui_arrays_to_mapped_vulkan_buffer(buffers.image_texture_coordinates.mapped_pointer, draw_buffers.image_texture_coordinates, overlay_draw_buffers.image_texture_coordinates);
    copy_ui_arrays_to_mapped_vulkan_buffer(buffers.image_colors.mapped_pointer, draw_buffers.image_rgba_colors, overlay_draw_buffers.image_rgba_colors);
    copy_ui_arrays_to_mapped_vulkan_buffer(buffers.image_indices.mapped_pointer, draw_buffers.image_indices, overlay_draw_buffers.image_indices);
    return true;
}

set_vulkan_ui_full_viewport_and_scissor :: (pipeline: *Vulkan_UI_Pipeline, command_buffer: VkCommandBuffer) {
    viewport: VkViewport;
    viewport.width = cast(float32) pipeline.renderer.swapchain_extent.width;
    viewport.height = cast(float32) pipeline.renderer.swapchain_extent.height;
    viewport.minDepth = 0.0;
    viewport.maxDepth = 1.0;
    vkCmdSetViewport(command_buffer, 0, 1, *viewport);

    scissor: VkRect2D;
    scissor.extent = pipeline.renderer.swapchain_extent;
    vkCmdSetScissor(command_buffer, 0, 1, *scissor);
}

record_vulkan_ui_command_list :: (
    pipeline: *Vulkan_UI_Pipeline,
    frame: VK.Frame,
    draw_buffers: *UI.UI_Frame_Draw_Buffers,
    offsets: Vulkan_UI_Draw_Buffer_Offsets
) -> success: bool {
    command_buffer := frame.command_buffer;
    gpu_buffers := *pipeline.frame_buffers[frame.index];
    active_kind: Vulkan_UI_Pipeline_Kind;
    active_kind_is_set := false;
    active_texture_handle := UI.UI_TEXTURE_HANDLE_NONE;

    for command: draw_buffers.commands {
        if command.type == {
            case .GEOMETRY;
                if command.index_count == 0 continue;
                if !active_kind_is_set || active_kind != .GEOMETRY {
                    vkCmdBindPipeline(command_buffer, .GRAPHICS, pipeline.geometry_pipeline);
                    vertex_buffers := VkBuffer.[gpu_buffers.geometry_positions.buffer, gpu_buffers.geometry_colors.buffer];
                    vertex_offsets := VkDeviceSize.[
                        offsets.geometry_vertex_count * size_of(Vector3),
                        offsets.geometry_vertex_count * size_of(Vector4)
                    ];
                    vkCmdBindVertexBuffers(command_buffer, 0, vertex_buffers.count, vertex_buffers.data, vertex_offsets.data);
                    vkCmdBindIndexBuffer(
                        command_buffer,
                        gpu_buffers.geometry_indices.buffer,
                        offsets.geometry_index_count * size_of(u32),
                        .UINT32
                    );
                    active_kind = .GEOMETRY;
                    active_kind_is_set = true;
                }
                vkCmdDrawIndexed(command_buffer, cast(u32) command.index_count, 1, cast(u32) command.index_offset, 0, 0);

            case .IMAGE;
                if command.index_count == 0 || command.texture_handle == UI.UI_TEXTURE_HANDLE_NONE continue;
                if !active_kind_is_set || active_kind != .IMAGE {
                    vkCmdBindPipeline(command_buffer, .GRAPHICS, pipeline.image_pipeline);
                    vertex_buffers := VkBuffer.[
                        gpu_buffers.image_positions.buffer,
                        gpu_buffers.image_texture_coordinates.buffer,
                        gpu_buffers.image_colors.buffer
                    ];
                    vertex_offsets := VkDeviceSize.[
                        offsets.image_vertex_count * size_of(Vector3),
                        offsets.image_vertex_count * size_of(Vector2),
                        offsets.image_vertex_count * size_of(Vector4)
                    ];
                    vkCmdBindVertexBuffers(command_buffer, 0, vertex_buffers.count, vertex_buffers.data, vertex_offsets.data);
                    vkCmdBindIndexBuffer(
                        command_buffer,
                        gpu_buffers.image_indices.buffer,
                        offsets.image_index_count * size_of(u32),
                        .UINT32
                    );
                    active_kind = .IMAGE;
                    active_kind_is_set = true;
                    active_texture_handle = UI.UI_TEXTURE_HANDLE_NONE;
                }
                if active_texture_handle != command.texture_handle {
                    descriptor_set := cast(VkDescriptorSet) command.texture_handle;
                    vkCmdBindDescriptorSets(command_buffer, .GRAPHICS, pipeline.image_pipeline_layout, 0, 1, *descriptor_set, 0, null);
                    active_texture_handle = command.texture_handle;
                }
                vkCmdDrawIndexed(command_buffer, cast(u32) command.index_count, 1, cast(u32) command.index_offset, 0, 0);

            case .SCISSOR_PUSH;
                left := clamp(cast(s32) command.scissor_rect.x, 0, cast(s32) pipeline.renderer.swapchain_extent.width);
                top := clamp(cast(s32) command.scissor_rect.y, 0, cast(s32) pipeline.renderer.swapchain_extent.height);
                right := clamp(cast(s32) (command.scissor_rect.x + command.scissor_rect.w), left, cast(s32) pipeline.renderer.swapchain_extent.width);
                bottom := clamp(cast(s32) (command.scissor_rect.y + command.scissor_rect.h), top, cast(s32) pipeline.renderer.swapchain_extent.height);
                scissor: VkRect2D;
                scissor.offset = .{left, top};
                scissor.extent = .{cast(u32) (right - left), cast(u32) (bottom - top)};
                vkCmdSetScissor(command_buffer, 0, 1, *scissor);

            case .SCISSOR_POP;
                set_vulkan_ui_full_viewport_and_scissor(pipeline, command_buffer);
        }
    }
    return true;
}

record_ui_draw_data_with_vulkan :: (
    pipeline: *Vulkan_UI_Pipeline,
    frame: VK.Frame,
    draw_buffers: *UI.UI_Frame_Draw_Buffers,
    overlay_draw_buffers: *UI.UI_Frame_Draw_Buffers
) -> success: bool {
    if !copy_vulkan_ui_draw_data_to_mapped_buffers(pipeline, frame.index, draw_buffers, overlay_draw_buffers) return false;
    set_vulkan_ui_full_viewport_and_scissor(pipeline, frame.command_buffer);

    if !record_vulkan_ui_command_list(pipeline, frame, draw_buffers, .{}) return false;
    overlay_offsets := Vulkan_UI_Draw_Buffer_Offsets.{
        cast(u64) draw_buffers.geometry_positions.count,
        cast(u64) draw_buffers.geometry_indices.count,
        cast(u64) draw_buffers.image_positions.count,
        cast(u64) draw_buffers.image_indices.count
    };
    set_vulkan_ui_full_viewport_and_scissor(pipeline, frame.command_buffer);
    return record_vulkan_ui_command_list(pipeline, frame, overlay_draw_buffers, overlay_offsets);
}

record_ui_draw_data_before_readback :: (
    pipeline: *Vulkan_UI_Pipeline,
    frame: VK.Frame,
    draw_buffers: *UI.UI_Frame_Draw_Buffers,
    overlay_draw_buffers: *UI.UI_Frame_Draw_Buffers
) -> bool {
    if !copy_vulkan_ui_draw_data_to_mapped_buffers(pipeline, frame.index, draw_buffers, overlay_draw_buffers) return false;
    set_vulkan_ui_full_viewport_and_scissor(pipeline, frame.command_buffer);
    return record_vulkan_ui_command_list(pipeline, frame, draw_buffers, .{});
}

record_ui_overlay_after_readback :: (
    pipeline: *Vulkan_UI_Pipeline,
    frame: VK.Frame,
    draw_buffers: *UI.UI_Frame_Draw_Buffers,
    overlay_draw_buffers: *UI.UI_Frame_Draw_Buffers
) -> bool {
    offsets := Vulkan_UI_Draw_Buffer_Offsets.{
        cast(u64) draw_buffers.geometry_positions.count,
        cast(u64) draw_buffers.geometry_indices.count,
        cast(u64) draw_buffers.image_positions.count,
        cast(u64) draw_buffers.image_indices.count
    };
    set_vulkan_ui_full_viewport_and_scissor(pipeline, frame.command_buffer);
    return record_vulkan_ui_command_list(pipeline, frame, overlay_draw_buffers, offsets);
}

recreate_vulkan_ui_graphics_pipelines_for_current_render_pass :: (pipeline: *Vulkan_UI_Pipeline) -> success: bool {
    device := pipeline.renderer.device;
    if pipeline.geometry_pipeline vkDestroyPipeline(device, pipeline.geometry_pipeline, null);
    if pipeline.image_pipeline    vkDestroyPipeline(device, pipeline.image_pipeline, null);
    pipeline.geometry_pipeline = VK_NULL_HANDLE;
    pipeline.image_pipeline = VK_NULL_HANDLE;
    return create_vulkan_ui_graphics_pipelines(pipeline);
}

deinit :: (pipeline: *Vulkan_UI_Pipeline) {
    if !pipeline.renderer return;
    device := pipeline.renderer.device;
    if !device return;
    vkDeviceWaitIdle(device);

    for *buffers: pipeline.frame_buffers {
        destroy_mapped_vulkan_ui_buffer(device, *buffers.geometry_positions);
        destroy_mapped_vulkan_ui_buffer(device, *buffers.geometry_colors);
        destroy_mapped_vulkan_ui_buffer(device, *buffers.geometry_indices);
        destroy_mapped_vulkan_ui_buffer(device, *buffers.image_positions);
        destroy_mapped_vulkan_ui_buffer(device, *buffers.image_texture_coordinates);
        destroy_mapped_vulkan_ui_buffer(device, *buffers.image_colors);
        destroy_mapped_vulkan_ui_buffer(device, *buffers.image_indices);
    }

    if device {
        if pipeline.geometry_pipeline vkDestroyPipeline(device, pipeline.geometry_pipeline, null);
        if pipeline.image_pipeline    vkDestroyPipeline(device, pipeline.image_pipeline, null);
        if pipeline.geometry_pipeline_layout vkDestroyPipelineLayout(device, pipeline.geometry_pipeline_layout, null);
        if pipeline.image_pipeline_layout    vkDestroyPipelineLayout(device, pipeline.image_pipeline_layout, null);
    }
    deinit(*pipeline.glyph_atlas);
    pipeline.* = .{};
}
