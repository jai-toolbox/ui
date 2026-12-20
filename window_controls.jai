// Shared Jaide window controls: native-size layout, hit testing and drawn icons.
// Keep this file identical in consumers; window actions stay with each application.

UI_Window_Frame_Layout :: struct {
    client, title: UI_Rect;
    buttons: [3] UI_Rect;
}

ui_window_frame_layout :: (w: float32, h: float32, scale: float32, maximized: bool) -> UI_Window_Frame_Layout {
    layout: UI_Window_Frame_Layout;
    edge := ifx maximized then 0.0 else min(4.0 * scale, min(w,h) / 8);
    inner := w - 2 * edge;
    bar := min(30.0 * scale, h - 2 * edge);
    // Leave room for the compact menu before reducing the button widths.
    button := min(44.0 * scale, max(inner - 96 * scale, min(inner, 72 * scale)) / 3);
    layout.client = .{edge, edge + bar, inner, h - 2 * edge - bar};
    layout.title = .{edge, edge, max(0.0, inner - 3 * button), bar};
    for *rect, i: layout.buttons rect.* = .{edge + inner - (3-i)*button, edge, button, bar};
    return layout;
}

ui_window_control :: (rect: UI_Rect, button: int, maximized: bool, scale: float32 = 1) -> bool {
    id := ui_hash_fnv1a(tprint("native_frame_%", button), ui_current_id_seed());
    // Shared widget bounds include the right and bottom edges. Give each
    // frame pixel to exactly one control, including at the resize border.
    if ui_ctx.mouse.x < rect.x + rect.w && ui_ctx.mouse.y < rect.y + rect.h ui_try_hot(id, rect);
    ui_try_active(id);
    clicked := ui_was_clicked(id);
    if ui_is_hot(id) {
        bg := ui_ctx.style.color_bg_hover;
        if button == 2 bg = .{0.78,0.16,0.20,1};
        if ui_is_active(id) bg = bg * 0.8;
        ui_cmd_rect(rect, bg);
    }
    side := floor(min(10.0 * scale, min(rect.w, rect.h) - 4));
    if side < 5 return clicked;
    x := floor(rect.x + (rect.w-side)/2);
    y := floor(rect.y + (rect.h-side)/2);
    color := ui_ctx.style.color_text;
    stroke := max(1.0, floor(scale));
    if button == 0 ui_cmd_rect(.{x,y + floor(side/2),side,stroke}, color);
    if button == 1 {
        if maximized {
            offset := floor(side * 0.25);
            ui_cmd_rect(.{x+offset,y,side-offset,stroke},color);
            ui_cmd_rect(.{x+side-stroke,y,stroke,side-offset},color);
            ui_cmd_rect_outline(.{x,y+offset,side-offset,side-offset},color);
        } else ui_cmd_rect_outline(.{x,y,side,side},color);
    }
    if button == 2 for i: 0..cast(int)side-1 {
        ui_cmd_rect(.{x+i,y+i,stroke,stroke},color);
        ui_cmd_rect(.{x+side-1-i,y+i,stroke,stroke},color);
    }
    return clicked;
}
