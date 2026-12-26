// OpenGL texture storage for the shared glyph atlas.
#scope_file

create_atlas_texture :: (_: *void, side: s32) -> UI.UI_Texture_Handle {
    texture := gl_create_texture(.TEXTURE_2D);
    if texture.value == 0 return UI.UI_TEXTURE_HANDLE_NONE;
    changes := gl_start_state_recording();
    defer gl_restore_state_changes(changes);
    gl_bind_texture_to_binding_target_of_active_texture_unit(.TEXTURE_2D, texture);
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    // The existing image shader tints white RGB using the atlas's red coverage as alpha.
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_R, GL_ONE);
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_G, GL_ONE);
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_B, GL_ONE);
    gl_set_integer_parameter_for_texture_bound_to_binding_target_of_active_texture_unit(GL_TEXTURE_2D, GL_TEXTURE_SWIZZLE_A, GL_RED);
    gl_set_integer_pixel_storage_parameter(GL_UNPACK_ALIGNMENT, 1);
    gl_set_integer_pixel_storage_parameter(GL_UNPACK_ROW_LENGTH, 0);
    // Keep corrected intermediate coverage at 16 bits to avoid early 8-bit rounding.
    empty := NewArray(side * side, u16);
    defer free(empty.data);
    gl_define_texture_2d_image_for_active_texture_unit(GL_TEXTURE_2D, 0, .R16,
        xx side, xx side, 0, .RED, .UNSIGNED_SHORT, empty.data);
    return cast(UI.UI_Texture_Handle) texture.value;
}

upload_atlas_tile :: (_: *void, handle: UI.UI_Texture_Handle, x: s32, y: s32,
                      width: s32, height: s32, coverage: [] u16) -> bool {
    texture := GL_Texture_Handle(.TEXTURE_2D).{cast(u32) handle};
    changes := gl_start_state_recording();
    defer gl_restore_state_changes(changes);
    gl_set_integer_pixel_storage_parameter(GL_UNPACK_ALIGNMENT, 1);
    gl_set_integer_pixel_storage_parameter(GL_UNPACK_ROW_LENGTH, 0);
    return gl_update_texture_2d_subimage(texture, 0, x, y, xx width, xx height, .RED, .UNSIGNED_SHORT, coverage.data);
}

delete_atlas_texture :: (_: *void, handle: UI.UI_Texture_Handle) {
    gl_delete_texture(GL_Texture_Handle(.TEXTURE_2D).{cast(u32) handle});
}

#scope_export
create :: (font_path: string) -> *Font.Glyph_Masks {
    return Font.create_glyph_masks(font_path, .{
        create = create_atlas_texture,
        upload = upload_atlas_tile,
        destroy = delete_atlas_texture,
    });
}
