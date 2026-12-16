An immediate-mode UI system where widgets are declared via function calls every frame rather than stored as persistent objects.

Renders using two OpenGL backends: one for colored rectangles (Absolute_Position_Color_Alpha_Renderer) and one for text (MSDF text renderer).
If there is a request, then it can be renderer agnostic, it already has most of the infra for that.

usage:
  1. ui_begin_frame()   feed in mouse/keyboard/timing, reset per-frame state
  2. call widgets       ui_button(), ui_slider(), etc. each allocate layout space, hit-test the mouse, and emit draw commands
  3. ui_end_frame()     resolve interactions, draw tooltips, flush all accumulated draw commands to OpenGL

a ui element can be one of: 
    hot (hovered), 
    active (being clicked/dragged), 
    focused (receives keyboard input). 

Only one widget can hold each role at a time.

identity:
  Every widget gets a 64-bit ID via FNV-1a hash of its label, seeded by
  an ID stack so identically-labeled widgets in different scopes don't collide.

layout:
  A stack of layout regions, each either VERTICAL (top-to-bottom) or
  HORIZONTAL (left-to-right). UI_Layout.next_item_x_px and next_item_y_px
  mark the next item placement; horizontal indent is added separately in
  vertical layouts.
  ui_allocate_rect() consumes space from the
  current layout and advances its cursor. Nested layouts enable windows,
  panels, scroll regions, and row groupings.
  ui_allocate_rect(width_px, height_px) uses exact dimensions, including zero
  and negative values; nonpositive widths never mean fill. Use
  ui_allocate_rect_full_width(height_px), ui_allocate_rect_full_height(width_px),
  or ui_allocate_rect_full() for explicit fill. Full width uses available width
  (max_w minus indent), including in horizontal rows; it does not subtract the
  row cursor's horizontal advance. Full height uses remaining visible height
  below the current cursor, clamped at zero by ui_available_height().
  Each helper allocates immediately with normal cursor/item-spacing behavior;
  none reserves room for later widgets. Full-width widgets therefore consume
  the container width even in rows. ui_spacing keeps an exact zero width;
  ui_text_input keeps its optional nonpositive-width argument as widget-level
  automatic width, resolving it through the full-width helper.

draw commands:
  Widgets don't render directly instead they push commands (geometry, text,
  scissor push/pop) into a buffer. At frame end, the buffer is walked
  in order: geometry is sent through the rect renderer as arbitrary
  indexed triangles, text goes through the MSDF renderer, and scissor
  commands map to glScissor calls.

persisted state:
  Window positions/scroll/collapse and text-input buffers/cursors survive
  across frames in hash tables keyed by widget ID.

style:
  All colors, sizes, spacing, and timing are in one UI_Style struct.
  ui_default_style() provides a dark theme.
  Pixel measurements use an _px suffix (font_size_px, padding_px, etc.);
  tooltip_delay remains in seconds. Pixel override enum names use _PX.
  Style colors and ui_push_style_color use tbx/math RGBA_Color (r, g, b, a).
  Use color.vector explicitly when passing one to a Vector4 draw/widget API;
  generic draw buffers retain their Vector4 layout.

coordinates:
  Pixel-space, top-left origin, Y-down. Converted to OpenGL NDC only at render time.

file selector:
  ui_file_select uses resizable Places/file panes and equal-height toolbars.
  Back/Forward keep history; a new location after Back discards the forward branch.
  Enter submits the editable path; typing alone never navigates. Relative paths
  resolve from the current directory. The options menu owns dotfiles and creation.
  Open/Select Directory and Cancel are bottom-right; invalid selections cannot
  confirm. The bool result still means confirmation only. state.cancelled is a
  separate pulse reset by the next ui_file_select call; callers should dismiss
  their selector on cancellation. ui_file_select_dismiss_popups hides its child
  dialog/menu without clearing history or selection. Destroy state on teardown.
