#import "Basic";
#import "Math";
#import "tbx/math";
#import "Hash_Table";
#import "String";

#if OS != .WASM {
    #import "File";
    #import "File_Utilities";
    #import "System";
}

// Renderer backends interpret this value. OpenGL stores a texture object name;
// Vulkan stores a compatible descriptor-set handle.
UI_Texture_Handle :: u64;
UI_TEXTURE_HANDLE_NONE : UI_Texture_Handle : 0;

#load "msdf.jai";
#load "panes.jai";

// identity

UI_Id :: u64;
UI_ID_NONE : UI_Id : 0;

// https://www.rfc-editor.org/rfc/rfc9923
// a hash function that we use to turn a string into a ui id
ui_hash_fnv1a :: (data: string, seed: UI_Id = 14695981039346656037) -> UI_Id {
    hash := seed;
    for i : 0..data.count-1 {
        hash ^= cast(UI_Id) data[i];
        hash *= 1099511628211;
    }
    return hash;
}

// rect

UI_Rect :: struct {
    x, y, w, h: float32;
}

rect_contains :: (r: UI_Rect, px: float32, py: float32) -> bool {
    return px >= r.x && px <= r.x + r.w &&
           py >= r.y && py <= r.y + r.h;
}

rect_intersect :: (a: UI_Rect, b: UI_Rect) -> UI_Rect {
    x0 := max(a.x, b.x);
    y0 := max(a.y, b.y);
    x1 := min(a.x + a.w, b.x + b.w);
    y1 := min(a.y + a.h, b.y + b.h);
    if x1 <= x0 || y1 <= y0 return .{0, 0, 0, 0};
    return .{x0, y0, x1 - x0, y1 - y0};
}

rect_expand :: (r: UI_Rect, amount: float32) -> UI_Rect {
    return .{r.x - amount, r.y - amount, r.w + amount * 2, r.h + amount * 2};
}

rect_shrink :: (r: UI_Rect, amount: float32) -> UI_Rect {
    return .{r.x + amount, r.y + amount, r.w - amount * 2, r.h - amount * 2};
}

// mouse state

UI_Mouse_State :: struct {
    x, y:          float32;
    dx, dy:        float32;
    left_down:     bool;
    left_pressed:  bool;
    left_released: bool;
    right_down:    bool;
    right_pressed: bool;
    right_released: bool;
    scroll_y:      float32;
}

// keyboard state

UI_Key :: enum {
    NONE;
    BACKSPACE;
    DELETE;
    LEFT;
    RIGHT;
    UP;
    DOWN;
    HOME;
    END;
    ENTER;
    ESCAPE;
    SPACE;
    TAB;

    // used for text editing ctrl-(a/c/v/x/z/y)
    // all, copy, paste, cut, undo, redo
    A; C; F; V; X; Z; Y;
}

UI_Keyboard_State :: struct {
    keys_pressed:  [32] UI_Key;
    key_ctrl_pressed:  [32] bool;
    key_shift_pressed: [32] bool;
    key_shift_chord_clean: [32] bool;
    key_count:     s32;
    chars_entered: [64] u8;
    char_count:    s32;
    ctrl_held:     bool;
    shift_held:    bool;
    alt_held:      bool;
}

// draw commands

UI_Draw_Cmd_Type :: enum {
    GEOMETRY;
    TEXT;
    IMAGE;
    SCISSOR_PUSH;
    SCISSOR_POP;
}

UI_Draw_Cmd :: struct {
    type: UI_Draw_Cmd_Type;

    // GEOMETRY
    vertex_offset: s64;
    vertex_count:  s64;
    index_offset: s64;
    index_count:  s64;
    indices:     [] u32;
    positions:   [] Vector3;
    rgba_colors: [] Vector4;

    // TEXT
    text:      string;
    text_x:    float32;
    text_y:    float32;
    font:      *MSDF_Font;
    font_size: float32;
    color:     Vector4;
    font_override: *MSDF_Font;

    // IMAGE
    texture_handle: UI_Texture_Handle;
    tint:       Vector4;

    // SCISSOR
    scissor_rect: UI_Rect;
}

UI_RENDER_BATCH_MAX_VERTICES :: 65536;
UI_RENDER_BATCH_MAX_INDICES  :: 65536;

UI_Frame_Draw_Buffers :: struct {
    commands: [..] UI_Draw_Cmd;

    geometry_indices: [..] u32;
    geometry_positions: [..] Vector3;
    geometry_rgba_colors: [..] Vector4;

    text_indices: [..] u32;
    text_positions: [..] Vector3;
    text_texture_coordinates: [..] Vector2;
    text_rgba_colors: [..] Vector4;

    image_indices: [..] u32;
    image_positions: [..] Vector3;
    image_texture_coordinates: [..] Vector2;
    image_rgba_colors: [..] Vector4;
}

UI_Render_Target :: struct {
    texture_handle: UI_Texture_Handle;
    backend_framebuffer_handle: u64;
    backend_depth_buffer_handle: u64;
    width: s32;
    height: s32;
    active: bool;
}

UI_Render_Target_Deinit_Proc :: #type (backend_user_data: *void, target: *UI_Render_Target);
UI_Render_Target_Ensure_Size_Proc :: #type (
    backend_user_data: *void,
    target: *UI_Render_Target,
    width: s32,
    height: s32
) -> success: bool;
UI_Render_Target_Begin_Proc :: #type (backend_user_data: *void, target: *UI_Render_Target) -> success: bool;
UI_Render_Target_End_Proc :: #type (backend_user_data: *void, target: *UI_Render_Target);

UI_Render_Target_View_Input :: struct {
    rect: UI_Rect;
    hovered: bool;
    active: bool;
    focused: bool;

    local_mouse_x: float32;
    local_mouse_y: float32;
    normalized_mouse_x: float32;
    normalized_mouse_y: float32;

    left_down: bool;
    left_pressed: bool;
    left_released: bool;
    right_down: bool;
    right_pressed: bool;
    right_released: bool;
    scroll_y: float32;

    target_width: s32;
    target_height: s32;
}

ui_color_equal :: (a: Vector4, b: Vector4) -> bool {
    return a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w;
}

// audio events

UI_Audio_Event_Type :: enum u8 {
    BUTTON_CLICK;
    BUTTON_HOVER;
    CHECKBOX_TOGGLE;
    SLIDER_CHANGE;
    SLIDER_GRAB;
    SLIDER_RELEASE;
    TEXT_INPUT_CHAR;
    TEXT_INPUT_BACKSPACE;
    TEXT_INPUT_CONFIRM;
    DROPDOWN_OPEN;
    DROPDOWN_CLOSE;
    DROPDOWN_SELECT;
    TAB_SELECT;
    TREE_EXPAND;
    TREE_COLLAPSE;
    WINDOW_OPEN;
    WINDOW_CLOSE;
    WINDOW_COLLAPSE;
    WINDOW_EXPAND;
    TOOLTIP_SHOW;
    SCROLL;
    FOCUS_GAINED;
    FOCUS_LOST;
}

UI_Audio_Event :: struct {
    type:      UI_Audio_Event_Type;
    source_id: UI_Id;              // which widget emitted it
    // optional payload for the consumer to use for pitch/volume variation
    intensity: float32;            // 0..1, e.g. slider delta magnitude, scroll speed
}

MAX_AUDIO_EVENTS_PER_FRAME :: 64;

// style

UI_Style :: struct {
    color_bg:                RGBA_Color;
    color_bg_hover:          RGBA_Color;
    color_bg_active:         RGBA_Color;
    color_border:            RGBA_Color;
    color_text:              RGBA_Color;
    color_text_disabled:     RGBA_Color;
    color_accent:            RGBA_Color;
    color_accent_hover:      RGBA_Color;
    color_accent_active:     RGBA_Color;
    color_slider_track:      RGBA_Color;
    color_slider_grab:       RGBA_Color;
    color_window_bg:         RGBA_Color;
    color_window_title_bg:   RGBA_Color;
    color_panel_bg:          RGBA_Color;
    color_separator:         RGBA_Color;
    color_input_bg:          RGBA_Color;
    color_input_cursor:      RGBA_Color;
    color_selection:         RGBA_Color;
    color_scrollbar_bg:      RGBA_Color;
    color_scrollbar_grab:    RGBA_Color;
    color_tooltip_bg:        RGBA_Color;
    color_tree_line:         RGBA_Color;

    // Distances and font sizes are in pixels; tooltip_delay is in seconds.
    font_size_px:            float32;
    font_size_title_px:      float32;
    padding_px:              float32;
    item_spacing_px:         float32;
    border_width_px:         float32;
    indent_width_px:         float32;
    scrollbar_width_px:      float32;

    button_height_px:        float32;
    checkbox_size_px:        float32;
    slider_height_px:        float32;
    input_height_px:         float32;
    window_title_height_px:  float32;
    tree_indent_px:          float32;
    tooltip_delay:           float32;
}

ui_default_style :: () -> UI_Style {
    s: UI_Style;

    s.color_bg              = .{0.20, 0.20, 0.22, 1.0};
    s.color_bg_hover        = .{0.28, 0.28, 0.30, 1.0};
    s.color_bg_active       = .{0.35, 0.35, 0.38, 1.0};
    s.color_border          = .{0.45, 0.45, 0.48, 1.0};
    s.color_text            = .{0.95, 0.95, 0.95, 1.0};
    s.color_text_disabled   = .{0.50, 0.50, 0.50, 1.0};
    s.color_accent          = .{0.26, 0.59, 0.98, 1.0};
    s.color_accent_hover    = .{0.33, 0.66, 1.00, 1.0};
    s.color_accent_active   = .{0.20, 0.50, 0.85, 1.0};
    s.color_slider_track    = .{0.15, 0.15, 0.17, 1.0};
    s.color_slider_grab     = .{0.40, 0.70, 1.00, 1.0};
    s.color_window_bg       = .{0.15, 0.15, 0.17, 0.95};
    s.color_window_title_bg = .{0.10, 0.10, 0.12, 1.0};
    s.color_panel_bg        = .{0.18, 0.18, 0.20, 1.0};
    s.color_separator       = .{0.40, 0.40, 0.42, 1.0};
    s.color_input_bg        = .{0.12, 0.12, 0.14, 1.0};
    s.color_input_cursor    = .{1.00, 1.00, 1.00, 1.0};
    s.color_selection        = .{0.26, 0.59, 0.98, 0.40};
    s.color_scrollbar_bg    = .{0.12, 0.12, 0.14, 1.0};
    s.color_scrollbar_grab  = .{0.40, 0.40, 0.43, 1.0};
    s.color_tooltip_bg      = .{0.10, 0.10, 0.12, 0.95};
    s.color_tree_line       = .{0.35, 0.35, 0.38, 1.0};

    s.font_size_px        = 16.0;
    s.font_size_title_px  = 18.0;
    s.padding_px          = 8.0;
    s.item_spacing_px     = 4.0;
    s.border_width_px     = 1.0;
    s.indent_width_px     = 20.0;
    s.scrollbar_width_px  = 12.0;

    s.button_height_px       = 30.0;
    s.checkbox_size_px       = 18.0;
    s.slider_height_px       = 20.0;
    s.input_height_px        = 28.0;
    s.window_title_height_px = 30.0;
    s.tree_indent_px         = 18.0;
    s.tooltip_delay       = 0.5;

    return s;
}

// layout

UI_Layout_Mode :: enum {
    VERTICAL;
    HORIZONTAL;
}

UI_Layout :: struct {
    mode:       UI_Layout_Mode;
    // Next item placement; indent is added to x separately in vertical layouts.
    next_item_x_px: float32;
    next_item_y_px: float32;
    origin_x:   float32;
    origin_y:   float32;
    max_w:      float32;
    max_h:      float32;
    visible_h:  float32;
    row_height: float32;
    indent:     float32;
    content_max_y: float32;
}

MAX_LAYOUT_STACK  :: 64;
MAX_ID_STACK      :: 32;
MAX_SCISSOR_STACK :: 16;

// window state (persisted across frames)

UI_Window_State :: struct {
    rect:       UI_Rect;
    collapsed:  bool;
    scroll_y:   float32;
    content_h:  float32;
    open:       bool;
    is_window:  bool;
    was_moved:  bool;
    z_order:    s32;
    scroll_region_rect: UI_Rect;  // stored by begin_scroll_region for end to use
}

UI_Text_Input_State :: struct { // (persisted across frames)
    buffer:       [256] u8;
    length:       s32;
    cursor:       s32;
    selection_start: s32;
    has_selection: bool;
}


UI_Tooltip_State :: struct {
    hover_id:     UI_Id;
    hover_time:   float64;
    show:         bool;
    text:         string;
    x, y:         float32;
}



UI_Context :: struct {
    hot:     UI_Id;
    prev_hot: UI_Id;

    active:  UI_Id;
    focused: UI_Id;
    // A splitter claims the pointer before pane contents are evaluated.
    // Keep the release frame captured so a widget underneath cannot click.
    splitter_capture: UI_Id;

    mouse:      UI_Mouse_State;
    mouse_prev: UI_Mouse_State;
    keyboard:   UI_Keyboard_State;

    // Each entry holds one nested layout's placement state; allocation uses the top.
    // ui_begin_row/ui_begin_column push children. Matching end functions pop them
    // and advance the parent for the child's extent; ui_pop_layout only pops.
    layout_stack: [MAX_LAYOUT_STACK] UI_Layout;
    layout_depth: s32;

    id_stack:       [MAX_ID_STACK] UI_Id;
    id_stack_depth: s32;

    scissor_stack:       [MAX_SCISSOR_STACK] UI_Rect;
    scissor_stack_depth: s32;

    drawing_overlay: bool;

    draw_buffers: UI_Frame_Draw_Buffers;
    overlay_draw_buffers: UI_Frame_Draw_Buffers;

    style: UI_Style;

    window_w: float32;
    window_h: float32;
    work_area: UI_Rect;

    font: *MSDF_Font;

    render_target_backend_user_data: *void;
    render_target_deinit_proc:      UI_Render_Target_Deinit_Proc;
    render_target_ensure_size_proc: UI_Render_Target_Ensure_Size_Proc;
    render_target_begin_proc:       UI_Render_Target_Begin_Proc;
    render_target_end_proc:         UI_Render_Target_End_Proc;

    window_states:     Table(UI_Id, UI_Window_State);
    text_input_states: Table(UI_Id, UI_Text_Input_State);

    tooltip: UI_Tooltip_State;

    dt:           float64;
    time_elapsed: float64;

    next_z_order:     s32;
    top_window_id:    UI_Id;
    any_window_hovered: bool;

    open_popup_id: UI_Id;
    popup_rect:    UI_Rect;

    scroll_consumed: bool;
    popup_blocking_input: bool;
    in_popup_content: bool;
    current_popup_id: UI_Id;
    popup_previous_overlay: bool;

    audio_events:      [MAX_AUDIO_EVENTS_PER_FRAME] UI_Audio_Event;
    audio_event_count: s32;
}

// global context

ui_ctx: *UI_Context;

ui_init :: (
    ctx: *UI_Context,
    font: *MSDF_Font
) {
    ctx.style = ui_default_style();
    ctx.font = font;
    ctx.layout_depth = 0;
    ctx.id_stack_depth = 0;
    ctx.scissor_stack_depth = 0;
    ctx.hot = UI_ID_NONE;
    ctx.active = UI_ID_NONE;
    ctx.splitter_capture = UI_ID_NONE;
    ctx.focused = UI_ID_NONE;
    ctx.next_z_order = 0;
    ctx.open_popup_id = UI_ID_NONE;
    ctx.drawing_overlay = false;
    ctx.in_popup_content = false;
    ctx.current_popup_id = UI_ID_NONE;
    ui_ctx = ctx;
}

ui_destroy :: (ctx: *UI_Context) {
    deinit(*ctx.window_states);
    deinit(*ctx.text_input_states);
    ui_frame_draw_buffers_deinit(*ctx.draw_buffers);
    ui_frame_draw_buffers_deinit(*ctx.overlay_draw_buffers);
    if ui_ctx == ctx ui_ctx = null;
}

// frame lifecycle

ui_begin_frame :: (
    mouse_x: float32,
    mouse_y: float32,
    mouse_left_down: bool,
    mouse_right_down: bool,
    scroll_y: float32,
    window_w: float32,
    window_h: float32,
    dt: float64
) {
    ctx := ui_ctx;

    ctx.mouse_prev = ctx.mouse;
    ctx.audio_event_count = 0;

    ctx.mouse.dx = mouse_x - ctx.mouse.x;
    ctx.mouse.dy = mouse_y - ctx.mouse.y;
    ctx.mouse.x  = mouse_x;
    ctx.mouse.y  = mouse_y;
    ctx.mouse.left_down     = mouse_left_down;
    ctx.mouse.left_pressed  = mouse_left_down && !ctx.mouse_prev.left_down;
    ctx.mouse.left_released = !mouse_left_down && ctx.mouse_prev.left_down;
    ctx.mouse.right_down     = mouse_right_down;
    ctx.mouse.right_pressed  = mouse_right_down && !ctx.mouse_prev.right_down;
    ctx.mouse.right_released = !mouse_right_down && ctx.mouse_prev.right_down;
    ctx.mouse.scroll_y = scroll_y;

    ctx.window_w = window_w;
    ctx.window_h = window_h;
    ctx.work_area = .{0, 0, window_w, window_h};
    ctx.dt = dt;
    ctx.time_elapsed += dt;

    ui_frame_draw_buffers_reset(*ctx.draw_buffers);
    ui_frame_draw_buffers_reset(*ctx.overlay_draw_buffers);
    ctx.drawing_overlay = false;

    ctx.hot = UI_ID_NONE;
    ctx.any_window_hovered = false;

    ctx.layout_depth = 0;
    ctx.id_stack_depth = 0;
    ctx.scissor_stack_depth = 0;
    ctx.scroll_consumed = false;
    ctx.in_popup_content = false;
    ctx.current_popup_id = UI_ID_NONE;

    // if a popup is open and mouse is over it, block all normal widget interaction
    ctx.popup_blocking_input = false;
    if ctx.open_popup_id != UI_ID_NONE {
        if rect_contains(ctx.popup_rect, ctx.mouse.x, ctx.mouse.y) {
            ctx.popup_blocking_input = true;
        }
    }

    ui_push_layout(.{
        mode       = .VERTICAL,
        next_item_x_px   = ctx.style.padding_px,
        next_item_y_px   = ctx.style.padding_px,
        origin_x   = ctx.style.padding_px,
        origin_y   = ctx.style.padding_px,
        max_w      = window_w - ctx.style.padding_px * 2,
        max_h      = window_h - ctx.style.padding_px * 2,
        visible_h  = window_h - ctx.style.padding_px * 2,
        row_height = 0,
        indent     = 0,
        content_max_y = 0,
    });
}

ui_set_work_area :: (rect: UI_Rect) {
    ui_ctx.work_area = rect;
}

// Use while another interaction owns relative mouse input. Widgets still
// render normally, but cannot become hovered, active, clicked, or scrolled
// from the hidden operating-system cursor position.
ui_suppress_pointer_input_for_frame :: () {
    ctx := ui_ctx;
    offscreen := cast(float32) -1000000;
    ctx.mouse.x = offscreen;
    ctx.mouse.y = offscreen;
    ctx.mouse.dx = 0;
    ctx.mouse.dy = 0;
    ctx.mouse.left_down = false;
    ctx.mouse.left_pressed = false;
    ctx.mouse.left_released = false;
    ctx.mouse.right_down = false;
    ctx.mouse.right_pressed = false;
    ctx.mouse.right_released = false;
    ctx.mouse.scroll_y = 0;
    ctx.hot = UI_ID_NONE;
    ctx.active = UI_ID_NONE;
    ctx.splitter_capture = UI_ID_NONE;
    ctx.tooltip.show = false;
}

ui_end_frame :: () {
    ctx := ui_ctx;

    if ctx.mouse.left_released {
        ctx.active = UI_ID_NONE;
        ctx.splitter_capture = UI_ID_NONE;
    }

    popup_blocking := ctx.open_popup_id != UI_ID_NONE &&
                      rect_contains(ctx.popup_rect, ctx.mouse.x, ctx.mouse.y);

    if ctx.mouse.left_pressed && ctx.hot == UI_ID_NONE && !popup_blocking {
        ctx.focused = UI_ID_NONE;
    }


    // close popup if clicked outside it. If the popup trigger claimed hot this
    // frame, keep it open so button toggles do not immediately close themselves.
    if ctx.open_popup_id != UI_ID_NONE && ctx.mouse.left_pressed {
        if !rect_contains(ctx.popup_rect, ctx.mouse.x, ctx.mouse.y) {
            if ctx.hot != ctx.open_popup_id {
                ctx.open_popup_id = UI_ID_NONE;
            }
        }
    }

    if ctx.tooltip.hover_id != UI_ID_NONE && ctx.tooltip.hover_id == ctx.hot {
        ctx.tooltip.hover_time += ctx.dt;
        if ctx.tooltip.hover_time >= ctx.style.tooltip_delay {
            ctx.tooltip.show = true;
        }
    } else {
        ctx.tooltip.hover_id = ctx.hot;
        ctx.tooltip.hover_time = 0;
        ctx.tooltip.show = false;
    }

    if ctx.tooltip.show && ctx.tooltip.text.count > 0 {
        ui_draw_tooltip_internal();
    }

    if ctx.hot != UI_ID_NONE && ctx.hot != ctx.prev_hot {
        ui_emit_audio(.BUTTON_HOVER, ctx.hot, 0.3);
    }
    ctx.prev_hot = ctx.hot;

    ctx.keyboard.key_count = 0;
    ctx.keyboard.char_count = 0;
}

// Returns the draw data produced by the UI core. Renderer backends consume these arrays,
// then the selected graphics backend consumes them.
ui_get_draw_buffers :: () -> draw_buffers: *UI_Frame_Draw_Buffers, overlay_draw_buffers: *UI_Frame_Draw_Buffers {
    return *ui_ctx.draw_buffers, *ui_ctx.overlay_draw_buffers;
}

// keyboard input (call from your event loop)

ui_push_key :: (key: UI_Key, ctrl_pressed: bool = false, shift_pressed: bool = false, shift_chord_clean: bool = false) {
    ctx := ui_ctx;
    if ctx.keyboard.key_count < 32 {
        index := ctx.keyboard.key_count;
        ctx.keyboard.keys_pressed[index] = key;
        ctx.keyboard.key_ctrl_pressed[index] = ctrl_pressed;
        ctx.keyboard.key_shift_pressed[index] = shift_pressed;
        ctx.keyboard.key_shift_chord_clean[index] = shift_chord_clean;
        ctx.keyboard.key_count += 1;
    }
}

ui_push_char :: (c: u8) {
    ctx := ui_ctx;
    if ctx.keyboard.char_count < 64 {
        ctx.keyboard.chars_entered[ctx.keyboard.char_count] = c;
        ctx.keyboard.char_count += 1;
    }
}

ui_set_modifiers :: (ctrl: bool, shift: bool, alt: bool = false) {
    ctx := ui_ctx;
    ctx.keyboard.ctrl_held = ctrl;
    ctx.keyboard.shift_held = shift;
    ctx.keyboard.alt_held = alt;
}

// layout

ui_current_layout :: () -> *UI_Layout {
    ctx := ui_ctx;
    assert(ctx.layout_depth > 0, "No layout on stack");
    return *ctx.layout_stack[ctx.layout_depth - 1];
}

ui_push_layout :: (layout: UI_Layout) {
    ctx := ui_ctx;
    assert(ctx.layout_depth < MAX_LAYOUT_STACK, "Layout stack overflow");
    ctx.layout_stack[ctx.layout_depth] = layout;
    ctx.layout_depth += 1;
}

ui_pop_layout :: () {
    ctx := ui_ctx;
    assert(ctx.layout_depth > 0, "Layout stack underflow");
    ctx.layout_depth -= 1;
}

// Exact dimensions in either layout mode: zero is zero, with no fill sentinel.
ui_allocate_rect :: (width_px: float32, height_px: float32) -> UI_Rect {
    layout := ui_current_layout();
    style := *ui_ctx.style;

    result: UI_Rect;

    if layout.mode == .VERTICAL {
        result = .{
            layout.next_item_x_px + layout.indent,
            layout.next_item_y_px,
            width_px,
            height_px
        };

        layout.next_item_y_px += height_px + style.item_spacing_px;

    } else {
        result = .{
            layout.next_item_x_px,
            layout.next_item_y_px,
            width_px,
            height_px
        };

        layout.next_item_x_px += width_px + style.item_spacing_px;

        if height_px > layout.row_height {
            layout.row_height = height_px;
        }
    }

    bottom := result.y + result.h;
    if bottom > layout.content_max_y {
        layout.content_max_y = bottom;
    }

    return result;
}

// Fill the space available now; these calls do not reserve space for later widgets.
ui_allocate_rect_full_width :: (height_px: float32) -> UI_Rect {
    return ui_allocate_rect(ui_available_width(), height_px);
}

// Remaining visible height below the current cursor, as reported by ui_available_height.
ui_allocate_rect_full_height :: (width_px: float32) -> UI_Rect {
    return ui_allocate_rect(width_px, ui_available_height());
}

ui_allocate_rect_full :: () -> UI_Rect {
    return ui_allocate_rect(ui_available_width(), ui_available_height());
}

ui_available_width :: () -> float32 {
    layout := ui_current_layout();
    return layout.max_w - layout.indent;
}

ui_available_height :: () -> float32 {
    layout := ui_current_layout();
    bottom := layout.origin_y + ifx layout.visible_h > 0 then layout.visible_h else layout.max_h;
    result := bottom - layout.next_item_y_px;
    if result < 0 return 0;
    return result;
}

// ID Stack

ui_push_id :: (label: string) {
    ctx := ui_ctx;
    assert(ctx.id_stack_depth < MAX_ID_STACK, "ID stack overflow");
    parent := ui_current_id_seed();
    ctx.id_stack[ctx.id_stack_depth] = ui_hash_fnv1a(label, parent);
    ctx.id_stack_depth += 1;
}

ui_pop_id :: () {
    ctx := ui_ctx;
    assert(ctx.id_stack_depth > 0, "ID stack underflow");
    ctx.id_stack_depth -= 1;
}

ui_current_id_seed :: () -> UI_Id {
    ctx := ui_ctx;
    if ctx.id_stack_depth > 0 return ctx.id_stack[ctx.id_stack_depth - 1];
    return 14695981039346656037;
}

ui_get_id :: (label: string) -> UI_Id {
    return ui_hash_fnv1a(label, ui_current_id_seed());
}

// interaction helpers

ui_is_hot :: (id: UI_Id) -> bool {
    return ui_ctx.hot == id;
}

ui_is_active :: (id: UI_Id) -> bool {
    return ui_ctx.active == id;
}

ui_is_focused :: (id: UI_Id) -> bool {
    return ui_ctx.focused == id;
}

ui_try_hot :: (id: UI_Id, rect: UI_Rect) -> bool {
    ctx := ui_ctx;
    if ctx.splitter_capture != UI_ID_NONE && ctx.splitter_capture != id return false;
    // if a popup is open, only popup items can become hot through the normal
    // widget path. Popup triggers may still claim hot explicitly when toggled.
    if ctx.open_popup_id != UI_ID_NONE && !ctx.in_popup_content return false;
    // Scrolled content is still laid out beyond its viewport. Match drawing's
    // clip so an invisible row cannot steal a press from a visible control.
    // Existing active drags can continue outside the clip until mouse release.
    if ctx.scissor_stack_depth > 0 {
        clip := ctx.scissor_stack[ctx.scissor_stack_depth - 1];
        if clip.w <= 0 || clip.h <= 0 || !rect_contains(clip, ctx.mouse.x, ctx.mouse.y) return false;
    }
    if rect_contains(rect, ctx.mouse.x, ctx.mouse.y) {
        ctx.hot = id;
        return true;
    }
    return false;
}

ui_try_active :: (id: UI_Id) -> bool {
    ctx := ui_ctx;
    if ui_is_hot(id) && ctx.mouse.left_pressed {
        ctx.active = id;
        return true;
    }
    return false;
}

ui_was_clicked :: (id: UI_Id) -> bool {
    ctx := ui_ctx;
    return ui_is_hot(id) && ui_is_active(id) && ctx.mouse.left_released;
}

ui_close_current_popup :: () {
    ctx := ui_ctx;
    if ctx.current_popup_id != UI_ID_NONE {
        ctx.open_popup_id = UI_ID_NONE;
    }
}

// pixel-to-ndc helpers

ui_pixel_to_ndc :: (px: float32, py: float32) -> Vector3 {
    ctx := ui_ctx;
    ndc_x := (px / ctx.window_w) * 2.0 - 1.0;
    ndc_y := -((py / ctx.window_h) * 2.0 - 1.0);
    return .{ndc_x, ndc_y, 0};
}

ui_pixels_to_ndc :: (pixels: [] Vector2) -> [] Vector3 {
    result := NewArray(pixels.count, Vector3,, allocator = temp);
    for i : 0..pixels.count-1 {
        result[i] = ui_pixel_to_ndc(pixels[i].x, pixels[i].y);
    }
    return result;
}

ui_solid_colors :: (count: s64, color: Vector4) -> [] Vector4 {
    result := NewArray(count, Vector4,, allocator = temp);
    for i : 0..count-1  result[i] = color;
    return result;
}

ui_make_quad_ndc :: (rect: UI_Rect, color: Vector4) -> (positions: [] Vector3, colors: [] Vector4, indices: [] u32) {
    ctx := ui_ctx;

    ndc_x0 := (rect.x / ctx.window_w) * 2.0 - 1.0;
    ndc_x1 := ((rect.x + rect.w) / ctx.window_w) * 2.0 - 1.0;
    ndc_y0 := -((rect.y / ctx.window_h) * 2.0 - 1.0);
    ndc_y1 := -(((rect.y + rect.h) / ctx.window_h) * 2.0 - 1.0);

    positions := NewArray(4, Vector3,, allocator = temp);
    positions[0] = .{ndc_x0, ndc_y0, 0};
    positions[1] = .{ndc_x1, ndc_y0, 0};
    positions[2] = .{ndc_x1, ndc_y1, 0};
    positions[3] = .{ndc_x0, ndc_y1, 0};

    colors := NewArray(4, Vector4,, allocator = temp);
    colors[0] = color;
    colors[1] = color;
    colors[2] = color;
    colors[3] = color;

    indices := NewArray(6, u32,, allocator = temp);
    indices[0] = 0;  indices[1] = 2;  indices[2] = 1;
    indices[3] = 0;  indices[4] = 3;  indices[5] = 2;

    return positions, colors, indices;
}


// emission of commands

// audio

ui_emit_audio :: (type: UI_Audio_Event_Type, source_id: UI_Id = UI_ID_NONE, intensity: float32 = 1.0) {
    ctx := ui_ctx;
    if ctx.audio_event_count >= MAX_AUDIO_EVENTS_PER_FRAME return; // drop if full
    ctx.audio_events[ctx.audio_event_count] = .{
        type      = type,
        source_id = source_id,
        intensity = intensity,
    };
    ctx.audio_event_count += 1;
}

/*

used client side in your loop, you can do something like this:

for event : ui_drain_audio_events() {
    if event.type == {
        case .BUTTON_CLICK;    audio_play("click.wav");
        ...
    }
}

*/
ui_drain_audio_events :: () -> [] UI_Audio_Event {
    ctx := ui_ctx;
    result: [] UI_Audio_Event;
    result.data  = ctx.audio_events.data;
    result.count = ctx.audio_event_count;
    return result;
}

// draw command

ui_current_draw_buffers :: () -> *UI_Frame_Draw_Buffers {
    ctx := ui_ctx;
    if ctx.drawing_overlay return *ctx.overlay_draw_buffers;
    return *ctx.draw_buffers;
}

ui_draw_cmd_can_merge :: (a: UI_Draw_Cmd, b: UI_Draw_Cmd) -> bool {
    if a.type != b.type return false;
    if a.index_offset + a.index_count != b.index_offset return false;
    if a.vertex_offset + a.vertex_count != b.vertex_offset return false;

    if a.type == {
        case .GEOMETRY;
            return true;

        case .TEXT;
            return a.font == b.font && a.font_size == b.font_size;

        case;
            return false;
    }

    return false;
}

ui_add_draw_cmd :: (cmd: UI_Draw_Cmd) {
    buffers := ui_current_draw_buffers();
    if buffers.commands.count > 0 {
        last := *buffers.commands[buffers.commands.count - 1];
        if ui_draw_cmd_can_merge(last.*, cmd) {
            last.index_count += cmd.index_count;
            last.vertex_count += cmd.vertex_count;
            return;
        }
    }

    array_add(*buffers.commands, cmd);
}

ui_cmd_geometry :: (positions: [] Vector3, rgba_colors: [] Vector4, indices: [] u32) {
    if indices.count == 0 return;

    buffers := ui_current_draw_buffers();
    vertex_offset := cast(u32) buffers.geometry_positions.count;

    cmd: UI_Draw_Cmd;
    cmd.type = .GEOMETRY;
    cmd.vertex_offset = buffers.geometry_positions.count;
    cmd.vertex_count = positions.count;
    cmd.index_offset = buffers.geometry_indices.count;
    cmd.index_count = indices.count;

    array_reserve(*buffers.geometry_positions, buffers.geometry_positions.count + positions.count);
    array_reserve(*buffers.geometry_rgba_colors, buffers.geometry_rgba_colors.count + rgba_colors.count);
    array_reserve(*buffers.geometry_indices, buffers.geometry_indices.count + indices.count);

    for positions    array_add(*buffers.geometry_positions, it);
    for rgba_colors  array_add(*buffers.geometry_rgba_colors, it);
    for indices      array_add(*buffers.geometry_indices, vertex_offset + it);

    ui_add_draw_cmd(cmd);
}

ui_cmd_rect :: (rect: UI_Rect, color: Vector4) {
    ctx := ui_ctx;
    buffers := ui_current_draw_buffers();

    ndc_x0 := (rect.x / ctx.window_w) * 2.0 - 1.0;
    ndc_x1 := ((rect.x + rect.w) / ctx.window_w) * 2.0 - 1.0;
    ndc_y0 := -((rect.y / ctx.window_h) * 2.0 - 1.0);
    ndc_y1 := -(((rect.y + rect.h) / ctx.window_h) * 2.0 - 1.0);

    vertex_offset := cast(u32) buffers.geometry_positions.count;

    cmd: UI_Draw_Cmd;
    cmd.type = .GEOMETRY;
    cmd.vertex_offset = buffers.geometry_positions.count;
    cmd.vertex_count = 4;
    cmd.index_offset = buffers.geometry_indices.count;
    cmd.index_count = 6;

    array_reserve(*buffers.geometry_positions, buffers.geometry_positions.count + 4);
    array_reserve(*buffers.geometry_rgba_colors, buffers.geometry_rgba_colors.count + 4);
    array_reserve(*buffers.geometry_indices, buffers.geometry_indices.count + 6);

    array_add(*buffers.geometry_positions, .{ndc_x0, ndc_y0, 0});
    array_add(*buffers.geometry_positions, .{ndc_x1, ndc_y0, 0});
    array_add(*buffers.geometry_positions, .{ndc_x1, ndc_y1, 0});
    array_add(*buffers.geometry_positions, .{ndc_x0, ndc_y1, 0});

    array_add(*buffers.geometry_rgba_colors, color);
    array_add(*buffers.geometry_rgba_colors, color);
    array_add(*buffers.geometry_rgba_colors, color);
    array_add(*buffers.geometry_rgba_colors, color);

    array_add(*buffers.geometry_indices, vertex_offset + 0);
    array_add(*buffers.geometry_indices, vertex_offset + 2);
    array_add(*buffers.geometry_indices, vertex_offset + 1);
    array_add(*buffers.geometry_indices, vertex_offset + 0);
    array_add(*buffers.geometry_indices, vertex_offset + 3);
    array_add(*buffers.geometry_indices, vertex_offset + 2);

    ui_add_draw_cmd(cmd);
}

ui_cmd_rect_outline :: (rect: UI_Rect, color: Vector4) {
    t := ui_ctx.style.border_width_px;
    ui_cmd_rect(.{rect.x,              rect.y,              rect.w, t},              color);
    ui_cmd_rect(.{rect.x,              rect.y + rect.h - t, rect.w, t},              color);
    ui_cmd_rect(.{rect.x,              rect.y + t,          t,      rect.h - t * 2}, color);
    ui_cmd_rect(.{rect.x + rect.w - t, rect.y + t,          t,      rect.h - t * 2}, color);
}

ui_cmd_image :: (texture_handle: UI_Texture_Handle, rect: UI_Rect, tint: Vector4 = .{1, 1, 1, 1}) {
    if texture_handle == UI_TEXTURE_HANDLE_NONE || rect.w <= 0 || rect.h <= 0 return;

    ctx := ui_ctx;
    buffers := ui_current_draw_buffers();

    ndc_x0 := (rect.x / ctx.window_w) * 2.0 - 1.0;
    ndc_x1 := ((rect.x + rect.w) / ctx.window_w) * 2.0 - 1.0;
    ndc_y0 := -((rect.y / ctx.window_h) * 2.0 - 1.0);
    ndc_y1 := -(((rect.y + rect.h) / ctx.window_h) * 2.0 - 1.0);

    vertex_offset := cast(u32) buffers.image_positions.count;

    cmd: UI_Draw_Cmd;
    cmd.type = .IMAGE;
    cmd.vertex_offset = buffers.image_positions.count;
    cmd.vertex_count = 4;
    cmd.index_offset = buffers.image_indices.count;
    cmd.index_count = 6;
    cmd.texture_handle = texture_handle;
    cmd.tint = tint;

    array_reserve(*buffers.image_positions, buffers.image_positions.count + 4);
    array_reserve(*buffers.image_texture_coordinates, buffers.image_texture_coordinates.count + 4);
    array_reserve(*buffers.image_rgba_colors, buffers.image_rgba_colors.count + 4);
    array_reserve(*buffers.image_indices, buffers.image_indices.count + 6);

    array_add(*buffers.image_positions, .{ndc_x0, ndc_y0, 0});
    array_add(*buffers.image_positions, .{ndc_x1, ndc_y0, 0});
    array_add(*buffers.image_positions, .{ndc_x1, ndc_y1, 0});
    array_add(*buffers.image_positions, .{ndc_x0, ndc_y1, 0});

    array_add(*buffers.image_texture_coordinates, .{0, 1});
    array_add(*buffers.image_texture_coordinates, .{1, 1});
    array_add(*buffers.image_texture_coordinates, .{1, 0});
    array_add(*buffers.image_texture_coordinates, .{0, 0});

    array_add(*buffers.image_rgba_colors, tint);
    array_add(*buffers.image_rgba_colors, tint);
    array_add(*buffers.image_rgba_colors, tint);
    array_add(*buffers.image_rgba_colors, tint);

    array_add(*buffers.image_indices, vertex_offset + 0);
    array_add(*buffers.image_indices, vertex_offset + 2);
    array_add(*buffers.image_indices, vertex_offset + 1);
    array_add(*buffers.image_indices, vertex_offset + 0);
    array_add(*buffers.image_indices, vertex_offset + 3);
    array_add(*buffers.image_indices, vertex_offset + 2);

    ui_add_draw_cmd(cmd);
}

// we should rename this to queue draw command or something like that.
// x and y are the 
ui_cmd_text :: (text: string, left_edge_x: float32, baseline_y: float32, font_size: float32, color: Vector4) {
    ui_cmd_text_font(ui_ctx.font, text, left_edge_x, baseline_y, font_size, color);
}

ui_cmd_text_font :: (font: *MSDF_Font, text: string, left_edge_x: float32, baseline_y: float32, font_size: float32, color: Vector4) {
    if text.count == 0 return;
    if font == null return;

    buffers := ui_current_draw_buffers();
    vertex_offset := buffers.text_positions.count;
    index_offset := buffers.text_indices.count;

    msdf_append_text_geometry(
        font,
        text,
        left_edge_x,
        baseline_y,
        font_size,
        ui_ctx.window_w,
        ui_ctx.window_h,
        color,
        *buffers.text_positions,
        *buffers.text_texture_coordinates,
        *buffers.text_rgba_colors,
        *buffers.text_indices
    );

    index_count := buffers.text_indices.count - index_offset;
    if index_count == 0 return;

    cmd: UI_Draw_Cmd;
    cmd.type = .TEXT;
    cmd.vertex_offset = vertex_offset;
    cmd.vertex_count = buffers.text_positions.count - vertex_offset;
    cmd.index_offset = index_offset;
    cmd.index_count = index_count;
    cmd.font = font;
    cmd.font_size = font_size;
    cmd.color = color;
    cmd.font_override = font;
    ui_add_draw_cmd(cmd);
}

ui_cmd_texture :: (texture_handle: UI_Texture_Handle, rect: UI_Rect, tint: Vector4 = .{1, 1, 1, 1}) {
    ui_cmd_image(texture_handle, rect, tint);
}

ui_cmd_scissor_push :: (rect: UI_Rect) {
    ctx := ui_ctx;

    actual_rect: UI_Rect;
    if ctx.scissor_stack_depth > 0 {
        parent_scissor := ctx.scissor_stack[ctx.scissor_stack_depth - 1];
        actual_rect = rect_intersect(rect, parent_scissor);
    } else {
        actual_rect = rect;
    }

    cmd: UI_Draw_Cmd;
    cmd.type = .SCISSOR_PUSH;
    cmd.scissor_rect = actual_rect;
    ui_add_draw_cmd(cmd);

    if ctx.scissor_stack_depth < MAX_SCISSOR_STACK {
        ctx.scissor_stack[ctx.scissor_stack_depth] = actual_rect;
        ctx.scissor_stack_depth += 1;
    }
}

ui_cmd_scissor_pop :: () {
    ctx := ui_ctx;

    if ctx.scissor_stack_depth > 0 {
        ctx.scissor_stack_depth -= 1;
    }

    if ctx.scissor_stack_depth > 0 {
        parent_scissor := ctx.scissor_stack[ctx.scissor_stack_depth - 1];
        cmd: UI_Draw_Cmd;
        cmd.type = .SCISSOR_PUSH;
        cmd.scissor_rect = parent_scissor;
        ui_add_draw_cmd(cmd);
    } else {
        cmd: UI_Draw_Cmd;
        cmd.type = .SCISSOR_POP;
        ui_add_draw_cmd(cmd);
    }
}

// Renderer backends consume these buffers after ui_end_frame.

ui_frame_draw_buffers_reset :: (buffers: *UI_Frame_Draw_Buffers) {
    array_reset_keeping_memory(*buffers.commands);
    array_reset_keeping_memory(*buffers.geometry_indices);
    array_reset_keeping_memory(*buffers.geometry_positions);
    array_reset_keeping_memory(*buffers.geometry_rgba_colors);
    array_reset_keeping_memory(*buffers.text_indices);
    array_reset_keeping_memory(*buffers.text_positions);
    array_reset_keeping_memory(*buffers.text_texture_coordinates);
    array_reset_keeping_memory(*buffers.text_rgba_colors);
    array_reset_keeping_memory(*buffers.image_indices);
    array_reset_keeping_memory(*buffers.image_positions);
    array_reset_keeping_memory(*buffers.image_texture_coordinates);
    array_reset_keeping_memory(*buffers.image_rgba_colors);
}

ui_frame_draw_buffers_deinit :: (buffers: *UI_Frame_Draw_Buffers) {
    array_free(buffers.commands);
    array_free(buffers.geometry_indices);
    array_free(buffers.geometry_positions);
    array_free(buffers.geometry_rgba_colors);
    array_free(buffers.text_indices);
    array_free(buffers.text_positions);
    array_free(buffers.text_texture_coordinates);
    array_free(buffers.text_rgba_colors);
    array_free(buffers.image_indices);
    array_free(buffers.image_positions);
    array_free(buffers.image_texture_coordinates);
    array_free(buffers.image_rgba_colors);
}


ui_set_render_target_backend :: (
    backend_user_data: *void,
    deinit_proc: UI_Render_Target_Deinit_Proc,
    ensure_size_proc: UI_Render_Target_Ensure_Size_Proc,
    begin_proc: UI_Render_Target_Begin_Proc,
    end_proc: UI_Render_Target_End_Proc
) {
    ui_ctx.render_target_backend_user_data = backend_user_data;
    ui_ctx.render_target_deinit_proc = deinit_proc;
    ui_ctx.render_target_ensure_size_proc = ensure_size_proc;
    ui_ctx.render_target_begin_proc = begin_proc;
    ui_ctx.render_target_end_proc = end_proc;
}

ui_render_target_deinit :: (target: *UI_Render_Target) {
    ctx := ui_ctx;
    if ctx != null && ctx.render_target_deinit_proc != null {
        ctx.render_target_deinit_proc(ctx.render_target_backend_user_data, target);
    }
    target.* = .{};
}

ui_render_target_ensure_size :: (target: *UI_Render_Target, width: s32, height: s32) -> success: bool {
    ctx := ui_ctx;
    if ctx == null || ctx.render_target_ensure_size_proc == null return false;
    return ctx.render_target_ensure_size_proc(ctx.render_target_backend_user_data, target, width, height);
}

ui_render_target_begin :: (target: *UI_Render_Target) -> success: bool {
    ctx := ui_ctx;
    if ctx == null || ctx.render_target_begin_proc == null return false;
    return ctx.render_target_begin_proc(ctx.render_target_backend_user_data, target);
}

ui_render_target_end :: (target: *UI_Render_Target) {
    ctx := ui_ctx;
    if ctx == null || ctx.render_target_end_proc == null return;
    ctx.render_target_end_proc(ctx.render_target_backend_user_data, target);
}

// shape helpers

ui_draw_x_mark :: (rect: UI_Rect, color: Vector4, thickness: float32 = 2.0) {
    center_x := rect.x + rect.w * 0.5;
    center_y := rect.y + rect.h * 0.5;
    arm_length := min(rect.w, rect.h) * 0.15;
    half_thickness := thickness * 0.5;

    arm_dx := arm_length;
    arm_dy := arm_length;
    arm_len := sqrt(arm_dx * arm_dx + arm_dy * arm_dy);
    
    // perpendicular offset (across the arm) gives the arm its width
    perp_x := (-arm_dy / arm_len) * half_thickness;
    perp_y := (arm_dx / arm_len) * half_thickness;
    
    // parallel offset (along the arm) extends tips by half-thickness
    // we do this because sometimes those pixels don't get rasterized due to the 
    // rasterization algorithm
    extend_x := (arm_dx / arm_len) * half_thickness;
    extend_y := (arm_dy / arm_len) * half_thickness;

    corners := NewArray(8, Vector2,, allocator = temp);
    // arm 1: top-left to bottom-right (extended at both tips)
    corners[0] = .{center_x - arm_dx - extend_x + perp_x, center_y - arm_dy - extend_y + perp_y};
    corners[1] = .{center_x - arm_dx - extend_x - perp_x, center_y - arm_dy - extend_y - perp_y};
    corners[2] = .{center_x + arm_dx + extend_x - perp_x, center_y + arm_dy + extend_y - perp_y};
    corners[3] = .{center_x + arm_dx + extend_x + perp_x, center_y + arm_dy + extend_y + perp_y};
    // arm 2: top-right to bottom-left (extended at both tips)
    corners[4] = .{center_x + arm_dx + extend_x + perp_x, center_y - arm_dy - extend_y - perp_y};
    corners[5] = .{center_x + arm_dx + extend_x - perp_x, center_y - arm_dy - extend_y + perp_y};
    corners[6] = .{center_x - arm_dx - extend_x - perp_x, center_y + arm_dy + extend_y + perp_y};
    corners[7] = .{center_x - arm_dx - extend_x + perp_x, center_y + arm_dy + extend_y - perp_y};

    positions := ui_pixels_to_ndc(corners);
    colors := ui_solid_colors(8, color);

    indices := NewArray(12, u32,, allocator = temp);
    indices[0]  = 0;  indices[1]  = 1;  indices[2]  = 2;
    indices[3]  = 0;  indices[4]  = 2;  indices[5]  = 3;
    indices[6]  = 4;  indices[7]  = 5;  indices[8]  = 6;
    indices[9]  = 4;  indices[10] = 6;  indices[11] = 7;

    ui_cmd_geometry(positions, colors, indices);
}

ui_draw_triangle_down :: (cx: float32, cy: float32, size: float32, color: Vector4) {
    half := size * 0.5;

    pixels := NewArray(3, Vector2,, allocator = temp);
    pixels[0] = .{cx - half, cy - half};
    pixels[1] = .{cx + half, cy - half};
    pixels[2] = .{cx,        cy + half};

    positions := ui_pixels_to_ndc(pixels);
    colors := ui_solid_colors(3, color);

    indices := NewArray(3, u32,, allocator = temp);
    indices[0] = 0;  indices[1] = 1;  indices[2] = 2;

    ui_cmd_geometry(positions, colors, indices);
}

ui_draw_triangle_right :: (cx: float32, cy: float32, size: float32, color: Vector4) {
    half := size * 0.5;

    pixels := NewArray(3, Vector2,, allocator = temp);
    pixels[0] = .{cx - half, cy - half};
    pixels[1] = .{cx - half, cy + half};
    pixels[2] = .{cx + half, cy};

    positions := ui_pixels_to_ndc(pixels);
    colors := ui_solid_colors(3, color);

    indices := NewArray(3, u32,, allocator = temp);
    indices[0] = 0;  indices[1] = 1;  indices[2] = 2;

    ui_cmd_geometry(positions, colors, indices);
}

// text helpers

ui_text_baseline_y :: (rect: UI_Rect, font_size: float32) -> float32 {
    ctx := ui_ctx;
    ascender := ctx.font.ascender_em;
    descender := ctx.font.descender_em;  // typically negative, e.g. -0.2
    text_height := (ascender - descender) * font_size;
    return rect.y + (rect.h - text_height) * 0.5 + ascender * font_size;
}

ui_text_centered_x :: (rect: UI_Rect, text: string, font_size: float32) -> float32 {
    text_w := msdf_measure_text_pixels(ui_ctx.font, text, font_size);
    return rect.x + (rect.w - text_w) * 0.5;
}


#load "widgets.jai";

#load "window_controls.jai";
