#scope_file
#import "Vulkan";

#scope_export
Vulkan_Glyph_Atlas :: struct {
    renderer: *VK.Renderer;
    layout: VkDescriptorSetLayout;
    pool: VkDescriptorPool;
    sampler: VkSampler;
    pages: [..] Vulkan_Glyph_Page;
}

Vulkan_Glyph_Page :: struct {
    descriptor: VkDescriptorSet;
    side: s32;
    pixels: [] u32;
    dirty: bool;
    image: VkImage;
    allocation: VkDeviceMemory;
    view: VkImageView;
}

init :: (atlas: *Vulkan_Glyph_Atlas, renderer: *VK.Renderer) -> bool {
    atlas.renderer = renderer;
    device := renderer.device;
    binding := VkDescriptorSetLayoutBinding.{
        binding = 0, descriptorType = .COMBINED_IMAGE_SAMPLER, descriptorCount = 1, stageFlags = .FRAGMENT_BIT,
    };
    layout_info: VkDescriptorSetLayoutCreateInfo;
    layout_info.bindingCount = 1;
    layout_info.pBindings = *binding;
    if !VK.check_vk(vkCreateDescriptorSetLayout(device, *layout_info, null, *atlas.layout), "create UI image descriptor layout") return false;

    MAX_ATLAS_PAGES :: 64;
    pool_size := VkDescriptorPoolSize.{.COMBINED_IMAGE_SAMPLER, MAX_ATLAS_PAGES};
    pool_info: VkDescriptorPoolCreateInfo;
    pool_info.flags = .FREE_DESCRIPTOR_SET_BIT;
    pool_info.maxSets = MAX_ATLAS_PAGES;
    pool_info.poolSizeCount = 1;
    pool_info.pPoolSizes = *pool_size;
    if !VK.check_vk(vkCreateDescriptorPool(device, *pool_info, null, *atlas.pool), "create glyph atlas descriptor pool") return false;

    sampler_info: VkSamplerCreateInfo;
    sampler_info.magFilter = .NEAREST;
    sampler_info.minFilter = .NEAREST;
    sampler_info.mipmapMode = .NEAREST;
    sampler_info.addressModeU = .CLAMP_TO_EDGE;
    sampler_info.addressModeV = .CLAMP_TO_EDGE;
    sampler_info.addressModeW = .CLAMP_TO_EDGE;
    return VK.check_vk(vkCreateSampler(device, *sampler_info, null, *atlas.sampler), "create glyph atlas sampler");
}

callbacks :: (atlas: *Vulkan_Glyph_Atlas) -> Font.Glyph_Atlas {
    return .{atlas, create_glyph_page, write_glyph_tile, delete_glyph_page};
}

#scope_file
create_glyph_page :: (user_data: *void, side: s32) -> UI.UI_Texture_Handle {
    atlas := cast(*Vulkan_Glyph_Atlas) user_data;
    page := Vulkan_Glyph_Page.{side = side, dirty = true};
    allocate_info: VkDescriptorSetAllocateInfo;
    allocate_info.descriptorPool = atlas.pool;
    allocate_info.descriptorSetCount = 1;
    allocate_info.pSetLayouts = *atlas.layout;
    if !VK.check_vk(vkAllocateDescriptorSets(atlas.renderer.device, *allocate_info, *page.descriptor),
                 "allocate glyph atlas descriptor") return UI.UI_TEXTURE_HANDLE_NONE;
    page.pixels = NewArray(cast(s64) side * side, u32);
    array_add(*atlas.pages, page);
    return cast(UI.UI_Texture_Handle) page.descriptor;
}

write_glyph_tile :: (user_data: *void, texture: UI.UI_Texture_Handle, x: s32, y: s32,
                     width: s32, height: s32, coverage: [] u16) -> bool {
    atlas := cast(*Vulkan_Glyph_Atlas) user_data;
    descriptor := cast(VkDescriptorSet) texture;
    for *page: atlas.pages {
        if page.descriptor != descriptor continue;
        for row: 0..height-1 {
            for column: 0..width-1 {
                alpha := (cast(u32) coverage[row * width + column] + 128) / 257;
                page.pixels[(y + row) * page.side + x + column] = 0x00ff_ffff | (alpha << 24);
            }
        }
        page.dirty = true;
        return true;
    }
    return false;
}

delete_glyph_page :: (user_data: *void, texture: UI.UI_Texture_Handle) {
    atlas := cast(*Vulkan_Glyph_Atlas) user_data;
    descriptor := cast(VkDescriptorSet) texture;
    for *page, index: atlas.pages {
        if page.descriptor != descriptor continue;
        device := atlas.renderer.device;
        if page.image vkDeviceWaitIdle(device);
        release_image(device, page.*);
        vkFreeDescriptorSets(device, atlas.pool, 1, *descriptor);
        free(page.pixels.data);
        array_unordered_remove_by_index(*atlas.pages, index);
        return;
    }
}

release_image :: (device: VkDevice, page: Vulkan_Glyph_Page) {
    if page.view vkDestroyImageView(device, page.view, null);
    if page.image vkDestroyImage(device, page.image, null);
    if page.allocation vkFreeMemory(device, page.allocation, null);
}

#scope_export
upload :: (atlas: *Vulkan_Glyph_Atlas) -> bool {
    device := atlas.renderer.device;
    for *page: atlas.pages {
        if !page.dirty continue;
        replacement: Vulkan_Glyph_Page;
        side := cast(u32) page.side;
        if !VK.upload_rgba8_texture_to_gpu(atlas.renderer, page.pixels.data, side, side,
                                          *replacement.image, *replacement.allocation, *replacement.view) {
            release_image(device, replacement);
            return false;
        }
        // The upload waits on the graphics queue before replacing the descriptor.
        image_info := VkDescriptorImageInfo.{atlas.sampler, replacement.view, .SHADER_READ_ONLY_OPTIMAL};
        write: VkWriteDescriptorSet;
        write.dstSet = page.descriptor;
        write.descriptorCount = 1;
        write.descriptorType = .COMBINED_IMAGE_SAMPLER;
        write.pImageInfo = *image_info;
        vkUpdateDescriptorSets(device, 1, *write, 0, null);
        release_image(device, page.*);
        page.image = replacement.image;
        page.allocation = replacement.allocation;
        page.view = replacement.view;
        page.dirty = false;
    }
    return true;
}

deinit :: (atlas: *Vulkan_Glyph_Atlas) {
    if !atlas.renderer return;
    device := atlas.renderer.device;
    if atlas.pool vkDestroyDescriptorPool(device, atlas.pool, null);
    for page: atlas.pages {
        release_image(device, page);
        free(page.pixels.data);
    }
    array_free(atlas.pages);
    if atlas.sampler vkDestroySampler(device, atlas.sampler, null);
    if atlas.layout vkDestroyDescriptorSetLayout(device, atlas.layout, null);
    atlas.* = .{};
}
