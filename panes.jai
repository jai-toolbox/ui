// A pane is a named rectangle, independent of its contents. Keep its ID stable
// when moving it or changing views. Scrolling and application state belong to
// the view rendered inside it, rather than to the pane itself.
UI_Pane :: struct {
    id: UI_Id;
    rect: UI_Rect;
    padding: float32;
}

ui_pane :: (id: UI_Id, rect: UI_Rect, padding: float32 = 0) -> UI_Pane {
    bounds := UI_Rect.{rect.x, rect.y, max(0.0, rect.w), max(0.0, rect.h)};
    return .{id, bounds, max(0.0, padding)};
}

ui_pane_content_rect :: (pane: UI_Pane) -> UI_Rect {
    padding_x := min(pane.padding, pane.rect.w * 0.5);
    padding_y := min(pane.padding, pane.rect.h * 0.5);
    return .{pane.rect.x + padding_x, pane.rect.y + padding_y,
        max(0.0, pane.rect.w - padding_x * 2), max(0.0, pane.rect.h - padding_y * 2)};
}

// Does not draw a background, so a view can also use a pane for OpenGL content.
// Example: pane := ui_pane(ui_get_id("tools"), split.first, 12);
//          ui_begin_pane(pane); ui_button("Action"); ui_end_pane();
ui_begin_pane :: (pane: UI_Pane) -> UI_Rect {
    ctx := ui_ctx;
    assert(ctx.id_stack_depth < MAX_ID_STACK, "ID stack overflow");
    ctx.id_stack[ctx.id_stack_depth] = pane.id;
    ctx.id_stack_depth += 1;
    inner := ui_pane_content_rect(pane);
    ui_cmd_scissor_push(inner);
    ui_push_layout(.{
        mode = .VERTICAL,
        next_item_x_px = inner.x, next_item_y_px = inner.y,
        origin_x = inner.x, origin_y = inner.y,
        max_w = inner.w, max_h = inner.h, visible_h = inner.h,
        content_max_y = inner.y,
    });
    return inner;
}

ui_end_pane :: () {
    ui_pop_layout();
    ui_cmd_scissor_pop();
    ui_pop_id();
}

// X divides width into left/right; Y divides height into top/bottom.
UI_Split_Axis :: enum { X; Y; }
UI_Split_Sizing :: enum { FIRST_PIXELS; SECOND_PIXELS; FRACTION; }

UI_Split :: struct {
    axis: UI_Split_Axis = .X;
    sizing: UI_Split_Sizing = .FIRST_PIXELS;
    value: float32 = 200;
    minimum_first: float32;
    minimum_second: float32;
    divider_size: float32 = 4;
    hit_padding: float32 = 3;
}

UI_Split_Layout :: struct {
    first: UI_Rect;
    second: UI_Rect;
    divider: UI_Rect;
}

// Pure geometry: safe to use before the UI frame for camera and input bounds.
// If both minimums cannot fit, shrink them proportionally. Never emit negative
// extents or let panes overlap. Window constraints do not overwrite the desired
// split value, so enlarging a window restores its requested layout.
ui_split_layout :: (split: UI_Split, bounds: UI_Rect) -> UI_Split_Layout {
    rect := UI_Rect.{bounds.x, bounds.y, max(0.0, bounds.w), max(0.0, bounds.h)};
    extent := ifx split.axis == .X then rect.w else rect.h;
    divider := clamp(split.divider_size, 0.0, extent);
    available := extent - divider;
    minimum_first := max(0.0, split.minimum_first);
    minimum_second := max(0.0, split.minimum_second);
    minimum_total := minimum_first + minimum_second;
    if minimum_total > available {
        minimum_first *= available / minimum_total;
        minimum_second = available - minimum_first;
    }
    first := split.value;
    if split.sizing == .SECOND_PIXELS first = available - split.value;
    else if split.sizing == .FRACTION first = available * split.value;
    first = clamp(first, minimum_first, max(minimum_first, available - minimum_second));
    second := max(0.0, available - first);
    if split.axis == .X {
        return .{.{rect.x, rect.y, first, rect.h},
            .{rect.x + first + divider, rect.y, second, rect.h},
            .{rect.x + first, rect.y, divider, rect.h}};
    }
    return .{.{rect.x, rect.y, rect.w, first},
        .{rect.x, rect.y + first + divider, rect.w, second},
        .{rect.x, rect.y + first, rect.w, divider}};
}

// Evaluate splitters before rendering their pane contents. Separate interaction
// from drawing so a resized viewport uses its final bounds in the same frame.
// Nest splits by passing a parent's first/second rectangle to another split.
ui_update_split :: (label: string, split: *UI_Split, rect: UI_Rect) -> UI_Split_Layout {
    layout := ui_split_layout(split.*, rect);
    if rect.w <= 0 || rect.h <= 0 return layout;
    id := ui_get_id(label);
    ui_try_hot(id, rect_intersect(rect, rect_expand(layout.divider, max(0.0, split.hit_padding))));
    ui_try_active(id);
    if ui_is_active(id) {
        ui_ctx.splitter_capture = id;
        if ui_ctx.mouse.left_down && !ui_ctx.mouse.left_pressed {
            delta := ifx split.axis == .X then ui_ctx.mouse.dx else ui_ctx.mouse.dy;
            if delta != 0 {
                first := ifx split.axis == .X then layout.first.w else layout.first.h;
                pixels := split.*;
                pixels.sizing = .FIRST_PIXELS;
                pixels.value = first + delta;
                layout = ui_split_layout(pixels, rect);
                first = ifx split.axis == .X then layout.first.w else layout.first.h;
                available := ifx split.axis == .X then layout.first.w + layout.second.w
                    else layout.first.h + layout.second.h;
                if split.sizing == .FIRST_PIXELS split.value = first;
                else if split.sizing == .SECOND_PIXELS split.value = available - first;
                else split.value = ifx available > 0 then first / available else 0;
            }
        }
    }
    return layout;
}

ui_draw_split :: (label: string, layout: UI_Split_Layout) {
    id := ui_get_id(label);
    color := ifx ui_is_active(id) then ui_ctx.style.color_accent.vector
        else ifx ui_is_hot(id) then ui_ctx.style.color_accent_hover.vector else ui_ctx.style.color_border.vector;
    ui_cmd_rect(layout.divider, color);
}

// UI coordinates start at the top left; graphics viewports start at bottom left.
ui_pane_viewport :: (pane: UI_Pane, window_height: float32) -> (Vector2, s32, s32) {
    return .{pane.rect.x, max(0.0, window_height - pane.rect.y - pane.rect.h)},
        max(cast(s32) 1, cast(s32) pane.rect.w), max(cast(s32) 1, cast(s32) pane.rect.h);
}
