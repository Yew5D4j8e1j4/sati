# Widgets, Rich Text, KDE Widgets & Locale

Verified against `src/widgets.odin`, `src/widgets_kde.odin`, `src/text_edit.odin`, `src/rich_blocks.odin`, and `src/locale.odin`.

## Controls & Navigation (`src/widgets.odin`)
- **Buttons:** `button` (`Button_Config`, `Button_Variant`, `DEFAULT_BUTTON`), custom child content via `button_content` / `open_button` / `close_button` (`Button_Scope`), and `icon_button` / `icon_button_content` / `open_icon_button` (`Icon_Button_Config`, `DEFAULT_ICON_BUTTON`).
- **Toggles & Choice:** `checkbox`, `tri_state_checkbox` (`Check_State`), `toggle`, `radio_group`, `segmented_control` (`Segmented_Control_Config`), `chip` (`Chip_Config`, `Chip_Result`).
- **Ranges & Progress:** `slider` (`Slider_Orientation`, `Slider_Config`), `range_slider` (`Range_Slider_Config`), `progress_bar`, `spinner` (`Spinner_Config`).
- **Navigation & Structure:** `tabs`, `disclosure`, `breadcrumb` (`Breadcrumb_Config`), `divider` (`Divider_Orientation`, `Divider_Config`), `card` / `open_card` / `close_card` (`Card_Config`), `toolbar` / `open_toolbar` / `close_toolbar` (`Toolbar_Config`), `splitter` (`Splitter_Resize_Mode`, `Splitter_Config`).
- **Feedback & Status:** `badge` (`Badge_Variant`, `Badge_Config`), `banner` (`Banner_Variant`, `Banner_Config`, `Banner_Result`), `toast_stack` / `toast_push` / `toast_dismiss` (`Toast_Item`, `Toast_Queue`, `Toast_Stack_Config`, `Toast_Result`), `truncated_text`.
- **Pickers:** `dropdown`, `searchable_picker` (`Picker_Option`, `Picker_Config`, `DEFAULT_PICKER`), `color_picker` (`Color_Picker_Config`, `DEFAULT_COLOR_PICKER`).

## Text, Rich Text & Numeric Inputs (`src/text_edit.odin`, `src/rich_blocks.odin`, `src/widgets.odin`)
- **Single/Multi-line inputs:** `text_input` (`Text_Input_Config`, including `unscaled_text`, `password_mask`, `input_kind`, `capitalization`, `autocorrect`, `return_key`, `rich: ^Rich_Text`, `rich_layout: Rich_Text_Layout`), `selectable_text` (`Selectable_Text_Config` with `wrap_words`), `search_input`, `number_input`.
- **Editing helpers:** `text_clear_undo`, `Text_Canvas`.
- **Rich Text:** `Rich_Mark` (`.Bold`, `.Italic`, `.Underline`, `.Strike`, `.Link`), `Rich_Marks`, `Rich_Span`, `Rich_Text`, `Rich_Block_Kind`, `Rich_Block`, `Rich_Text_Layout`; `rich_text_clear`, `rich_text_destroy`, `rich_text_assign`, `rich_text_assign_blocks`, `rich_text_toggle`, `rich_text_insert`, `rich_text_list_item`, `rich_text_view`. *(Note: `Rich_Text` does not support arbitrary per-span text colors or per-span background highlights; only `.Link` overrides glyph color.)*

## Collections (`src/widgets.odin`)
- `scroll_pane`, `scrollbar` (`Scrollbar_Config` with `thumb_inset`, `thumb_radius`).
- `virtual_list` / `list_row` (`Virtual_List_Config` with `row_keys`, `anchor_scroll`), `table` / `table_row` / `table_cell`, `tree` / `tree_row`.

## Overlays (`src/widgets.odin`)
- `popover` / `open_popover` / `close_popover` (default `z_index = 100`), `tooltip` (default `z_index = 150`), `modal` / `open_modal` / `close_modal` (default `z_index = 200`), `dialog` / `open_dialog` / `close_dialog` (`Dialog_Config`), `context_menu` (default `z_index = 220`, `Menu_Item.checked`, `draw_leading`/`draw_trailing` callbacks).

## KDE / Breeze Widget Suite (`src/widgets_kde.odin`)
Full Breeze-styled desktop widget set sharing `KDE_Palette` / `KDE_Style`:
- **Palette & helpers:** `kde_reference_palette`, `kde_widget_palette`, `kde_srgb`, `kde_focus_color`, `kde_hover_color`, `kde_parse_mnemonic`, `kde_mnemonic_text`, `kde_text`, `kde_text_width`, `kde_icon`, `kde_document_layout`.
- **Controls:** `kde_button`, `kde_tool_button`, `kde_check`, `kde_radio`, `kde_radio_group`, `kde_field`, `kde_clearable_field`, `kde_select_field`, `kde_password_field`, `kde_progress`, `kde_tabs`, `kde_slider`, `kde_rating`, `kde_dial`, `kde_spin_box`, `kde_double_spin_box`, `kde_combo_box`, `kde_editable_combo`, `kde_color_button`, `kde_color_plane`, `kde_splitter`.
- **Shortcuts & Date/Time:** `kde_shortcut` / `kde_shortcut_attach` / `detach` / `blur` / `text` (`KDE_Shortcut_Recorder`); `kde_local_date`, `kde_time_edit`, `kde_date_edit`, `kde_calendar_widget`, `kde_date_combo`, `kde_date_popup_destroy`.
- **Chrome, Forms & Views:** `kde_menu_bar`, `kde_message_widget`, `kde_title_widget`, `kde_group_box_open/close`, `kde_collapsible_group_box_open/close`, `kde_form_begin/row_open/row_close/end`, `kde_dialog_button_box_begin/button/end`, `kde_toolbox_header`, `kde_item_view_nav`, `kde_list_item`, `kde_tree_item`, `kde_table_header_cell/row_open/row_close/cell`.

## Locale (`src/locale.odin`)
- `Locale`, presets `LOCALE_C`, `LOCALE_EN_US`, `LOCALE_DE_DE`, `LOCALE_FR_FR`, `DEFAULT_LOCALE`.
- `get_locale`, `set_locale`, `locale_normalized`, `locale_resolve`, `locale_format_int`, `locale_format_float`.
