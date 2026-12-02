# Widget API

[Reference index](README.md) · [Declarations](declarations.md)

Widget values live in the application. Theme and sizing defaults apply where a config leaves a field unset. `get_widget_settings` exposes the current context's widget metrics and `WIDGETS_DEFAULT` provides their initial values.

## Controls and navigation

| API | Behavior and result |
| --- | --- |
| `button` / `button_content` | `button(label, ...)` reports activation. `button_content(config, ...)` opens a lexical scope for custom content and returns the context pointer plus the button response. Variants are `.Default`, `.Primary`, `.Ghost`, and `.Destructive`. Config supports an icon, disabled or loading behavior, and a selected appearance. |
| `label` | Draws text using widget label defaults and optional `Text_Config`. |
| `link` | Reports activation and opens the URL through SDL if you supply one. A nil URL lets the application handle the action. |
| `checkbox`, `toggle` | Mutate a caller-owned boolean and report a change. Checkbox also supports `Check_State` with `.Unchecked`, `.Checked`, and `.Mixed`. |
| `toggle_group` | Updates a boolean slice for a set of labeled buttons. Set `single` for exclusive behavior. |
| `radio_group` / `radio_item` | Selects one index. Use the labeled overload or submit custom item scopes. |
| `tabs` / `tab_item` | Selects one index. Styles are `.Section`, `.Document`, and `.Segmented`. Options include arrows, elision, and disabled items. |
| `disclosure` | Toggles an expanded boolean and returns the current expanded state. |
| `accordion` / `accordion_section` | Uses a single selected section or a slice of independently expanded flags. The section call reports whether to submit its body. |
| `slider`, `range_slider` | Edit a scalar or two endpoints. Both return `Slider_Result` with `changed`, `captured`, and `released`. Slider config supports min, max, step, axis, and mapping. |
| `progress`, `progress_circle` | Display a fraction in 0–1 or an indeterminate indicator. The linear variant accepts a motion for value changes. |

For the inline tabs and radio overloads, use both results. `changed` reports selection, while `opened` tells you whether to submit children.

## Text and number inputs

| API | State and constraints |
| --- | --- |
| `text_input` | Takes a pointer to a dynamic UTF-8 byte array with a valid allocator. One-line by default. Omitted IDs are automatic. |
| `search_input` | Single-line text input with a search affordance and clear control. Optional shortcut hint is display text. |
| `password_input` | Takes the text buffer, a caller-owned reveal flag, and an explicit stable ID. Single-line only. |
| `number_input` | Takes a committed `^f64` and persistent `^Number_Input_State`. Initialize its draft allocator and dispose of the draft when done. |

`Text_Input_Config` supports placeholder text, fonts, read-only and disabled states, validation styling, right-to-left layout, and a byte limit. Zero `max_bytes` uses the widget's unrestricted setting within internal limits. `wrap` requires `multiline`. `auto_grow_rows` requires multiline and takes a minimum and maximum line count, with no explicit height. Masked inputs are single-line. Use `revision` when replacing the buffer externally so the widget refreshes the editing state.

`Text_Input_Result` contains `changed`, `submitted`, `canceled`, `focused`, and `status`. `.OK` is the success status. Other statuses distinguish invalid arguments or text, limits, allocation failure, clipboard failure, unavailable undo, and shaping failure.

`Number_Input_Config` adds optional bounds, step, integer mode, a unit label, and a revision for resetting the draft. `Number_Input_Result.changed` refers to the committed value. `draft_changed` refers to the edited text and `invalid` flags an invalid draft or an out-of-range value.

## Collections

| API | Submission model |
| --- | --- |
| `list`, `virtual_list`, `list_row` | Label overloads handle row drawing. The scoped overloads return a built range. Use `virtual_list` to limit layout and submission work to a window of the collection. |
| `tree`, `tree_row`, `get_tree_source_node` | Expansion, pending children, selection, and disabled state refer to source nodes. Use `get_tree_source_node` to translate a displayed row to its source node. |
| `table`, `table_row`, `table_cell` | Declare a table scope, then rows and cells inside it. Submit the returned range in increasing order. Translate display positions with `get_table_source_row` and `get_table_source_column`. |

`List_Config` supports horizontal layout, disabled items, fixed row size, and explicit cumulative offsets. Offsets must have one more entry than the row count and start at zero. Increment `offsets_revision` when modifying them in place.

`Tree_Node.parent` is `-1` for roots and must refer to an earlier source node for children. `Tree_Config.children_pending` marks deferred children. `Tree_Result.pending_children` reports expanded pending sources. Consume those indices while the result is current and update the model revision when changing data in place.

`Table_Column` supports fixed or shared width, numeric alignment, sorting, moving, and optional resize limits. Keep the mutable column configuration and column-order permutation across frames. Set `Table_Compare` to return a negative value, zero, or a positive value for source rows in the requested column. Provide either `order` or `visible_rows`, and increment `revision` when changing comparator data or row mappings in place. Initialize the sort column to `-1` for unsorted data.

`Multi_Selection.items` is a caller-owned boolean slice in source order. Supply one slot per source item. The widget updates the optional range anchor. Lists and tables report `load_more` near the end when a positive threshold is configured. Loading and deduplication of pending requests belong to the application.

## Overlays

| API | Usage |
| --- | --- |
| `open_popup`, `popup`, `close_overlay` | Open against an anchor, submit the body in the successful branch, and close on completion. The built-in popup handles Escape and outside clicks. |
| `open_dialog`, `dialog` | Use a stable dialog ID. A centered dialog can opt into outside dismissal or lock Escape. Close it with `close_overlay`. |
| `dropdown` | Mutates a selected index and returns whether it changed. Accepts disabled items and an optional empty or clearable selection. |
| `combobox` | Adds a caller-owned dynamic UTF-8 query buffer to dropdown behavior. Can highlight matching text. |
| `menu`, `context_menu` | Return the source action index or `-1`. Structured entries support labels, keys shown as hints, icons, checked entries, separators, hidden and disabled entries. A hint is display text. Bind its chord separately. |
| `tooltip`, `tooltip_content` | Both take the anchor first. `tooltip(anchor, message, ...)` submits plain text; `tooltip_content(anchor, ...)` opens a scope for custom content in the successful branch. The hover delay can be configured. |

Maintain one `Overlay_State` per overlay across frames and let the overlay procedures manage its fields. The corresponding anchor must have completed layout before an anchored popup can be positioned. Built-in modal overlays manage their focus scope, dismissal, and restoration.
