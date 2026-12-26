#scope_file
web_glyph_atlas_create :: (side: s32) -> u32 #foreign;
web_glyph_atlas_upload :: (texture: u32, x: s32, y: s32, width: s32, height: s32, coverage: *u16) #foreign;
web_glyph_atlas_delete :: (texture: u32) #foreign;

create_texture :: (_: *void, side: s32) -> UI.UI_Texture_Handle {
    return cast(UI.UI_Texture_Handle) web_glyph_atlas_create(side);
}

upload :: (_: *void, texture: UI.UI_Texture_Handle, x: s32, y: s32,
           width: s32, height: s32, coverage: [] u16) -> bool {
    web_glyph_atlas_upload(xx texture, x, y, width, height, coverage.data);
    return true;
}

destroy :: (_: *void, texture: UI.UI_Texture_Handle) {
    web_glyph_atlas_delete(xx texture);
}

#scope_export
create :: (font_path: string) -> *Font.Glyph_Masks {
    return Font.create_glyph_masks(font_path, .{create = create_texture, upload = upload, destroy = destroy});
}
