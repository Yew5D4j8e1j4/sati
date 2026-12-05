# Widget Behavior & Control-Flow Specs

Each document in this directory specifies the **standard expected behavior, state machine, pointer/keyboard/IME control paths, reference patterns** (inspected against `rune-kit` / `rune`, `egui`, `gpui`, and W3C ARIA APG), **edge cases**, and an honest **Sati Phoenix gap audit** for every widget in Sati Phoenix.

## Widget index

| Category | Widget | Sati Source | Primary Gap Summary |
| --- | --- | --- | --- |
| **Core Controls** | [Button](button.md) | [widgets.odin](../../src/widgets.odin) | Dragged-off `held` visual stays pressed; custom `border` suppresses focus ring; Shift+Enter/Space activates. |
| **Core Controls** | [Checkbox](checkbox.md) | [widgets.odin](../../src/widgets.odin) | No indeterminate/mixed state; `Enter` toggles; unused `Control_Colors` hover/press fills. |
| **Core Controls** | [Toggle](toggle.md) | [widgets.odin](../../src/widgets.odin) | Snaps with square corners (no pill/animation); `track_width < track_height` overflows thumb; unused hover/press fills. |
| **Core Controls** | [Slider](slider.md) | [widgets.odin](../../src/widgets.odin) | No `PageUp`/`PageDown` or `Shift` fine step; incomplete `NaN`/`±Inf` guards; extreme track-edge deadzone; no vertical axis. |
| **Core Controls** | [Disclosure](disclosure.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | Zero focus ring visual; no `Control_Colors`/`Interaction_Config` embedding; no collapse animation. |
| **Core Controls** | [Progress & Progress Circle](progress.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | No indeterminate/spinner mode; no explicit `NaN` guard; `progress` overrides caller `padding`; tiny circle `radius` overflow. |
| **Core Controls** | [Drag and Drop](drag_n_drop.md) | [drag_n_drop.odin](../../src/drag_n_drop.odin), [input.odin](../../src/input.odin) | Escape while mouse held restarts drag in same frame; source click still fires; outermost-wins nested drops; unrouted external drops. |
| **Text & Numeric** | [Text Input](text_input.md) | [text_edit.odin](../../src/text_edit.odin) | Cursor moves don't break undo coalescing; deletes don't coalesce; undo lost on blur; `WORD_MOD` on selection collapses; non-Escape keys break IME. |
| **Text & Numeric** | [Selectable Text](selectable_text.md) | [text_edit.odin](../../src/text_edit.odin) | Pollutes Tab order + selects all on Tab; `Enter` sets `submitted`; Escape doesn't clear selection; no word wrap. |
| **Text & Numeric** | [Search Input](search_input.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | Escape during IME wipes buffer; clear runs on press instead of release; direct `clear()` wipes undo history; padding blur gap. |
| **Text & Numeric** | [Number Input](number_input.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | External `NaN` infinite resync loop; out-of-range reverts on blur instead of clamping; valid non-canonical drafts never reformat; IME Escape wipe. |
| **Navigation & Layout** | [Tabs](tabs.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | Child buttons steal Tab stops & break `Left`/`Right`; no group focus ring; OOB `selected^` decrement bug; no Home/End/wrap. |
| **Navigation & Layout** | [Radio Group](radio_group.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | Zero focus ring visual; clamps instead of wrapping; `Space` ignores `selected == -1`; OOB index arithmetic bug; no per-item disabled. |
| **Navigation & Layout** | [Splitter](splitter.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | No passive clamp when bounds shrink; `NaN` value loop; no double-click reset or Escape cancel; subtle focus visual. |
| **Overlays** | [Popover](popover.md) | [widgets.odin](../../src/widgets.odin) | Missing anchor fails whole frame; 1-frame linger on dismiss; `block_outside=false` still blocks input; no viewport height constrain. |
| **Overlays** | [Modal](modal.md) | [widgets.odin](../../src/widgets.odin) | 1-frame linger on dismiss; single-slot `Focus_Scope` (nested modals lose focus restore); no repeat filter on Escape; no tall clamp. |
| **Overlays** | [Tooltip](tooltip.md) | [widgets.odin](../../src/widgets.odin) | No warm-group skip-delay; click-and-rest re-triggers tooltip; broken on disabled targets; `z_index` 150 < Modal 200. |
| **Overlays** | [Dropdown](dropdown.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | Opening doesn't scroll selected row into view; dual hover/kb highlight; commits on mouse-down; broken `set_focus` back to trigger. |
| **Overlays** | [Context Menu](context_menu.md) | [widgets_controls.odin](../../src/widgets_controls.odin) | Stationary mouse overwrites arrow nav every frame; clamps under cursor instead of flipping; right-click outside ignored; no Shift+F10. |
| **Scrolling & Collections** | [Scrollbar](scrollbar.md) | [widgets.odin](../../src/widgets.odin) | Whole-track hover instead of thumb-only; no track paging/repeat; no overlay/fade mode; hard `auto_hide` layout jump. |
| **Scrolling & Collections** | [Scroll Pane](scroll_pane.md) | [widgets.odin](../../src/widgets.odin) | H+V bars overlap at bottom-right corner (`hbar` extends under `vbar`); no Shift+wheel horizontal scroll; no stick-to-end. |
| **Scrolling & Collections** | [Virtual List](virtual_list.md) | [widgets_collections.odin](../../src/widgets_collections.odin) | Ctrl-click can't visually deselect cursor row; $O(N^2)$ range select with `source_rows`; OOB `selected^` on Up; key-repeat activation; `f32` limit. |
| **Scrolling & Collections** | [Table](table.md) | [widgets_collections.odin](../../src/widgets_collections.odin) | Single `selected^` is display-indexed (shifts on sort); resize min-width mismatch (`40` vs `48`); hscroll skipped with flex columns; 1-frame vbar header lag. |
| **Scrolling & Collections** | [Tree](tree.md) | [widgets_collections.odin](../../src/widgets_collections.odin) | Collapsed ancestor ghost `selected_node` breaks `Left`/`Right`; branch double-click fires both toggle and `activated`; Enter/Space ignores toggle. |

## Cross-Cutting Interaction & Overlay Engine Invariants

Several gaps observed across individual widgets stem from shared infrastructure in [input.odin](../../src/input.odin), [prepaint.odin](../../src/prepaint.odin), [ui.odin](../../src/ui.odin), and [widgets.odin](../../src/widgets.odin):

1. **Disabled targets cannot hover or block click-through** ([input.odin](../../src/input.odin)):
   - `get_target_at_pointer` skips `entry.disabled`, and `interact` immediately returns `{}` when disabled. Consequently `response.hovered` is always `false` on disabled controls, making `set_cursor(.Not_Allowed)` dead code across `button`, `checkbox`, `toggle`, `slider`, `dropdown`, `tabs`, `radio_group`, and `splitter`, while letting clicks/hovers pass through to enabled elements behind them unless `pointer_blocker = true`. Tooltips also fail to trigger on disabled controls.
2. **Pressed visual (`held`) ignores whether pointer stayed inside bounds** ([input.odin](../../src/input.odin)):
   - `get_resolved_response` sets `held = captured && !cancelled || keyboard_activation_held(...)` without checking `hovered`. Release cancellation works correctly, and re-entry re-arms activation, but controls stay visually depressed while the pointer drags outside bounds.
3. **Focus ring does not check window focus** ([input.odin](../../src/input.odin)):
   - `get_resolved_response` computes `focused = interaction.focus.visible && interaction.focus.id == id` without checking `interaction.input.window_focused`, leaving active focus outlines visible when the OS window is inactive.
4. **Activation keys accept `Shift` & `focus_step` skips zero-size checks** ([input.odin](../../src/input.odin)):
   - `KEY_SHORTCUT_MODIFIERS` omits `.Shift`, so `Shift+Space` and `Shift+Enter` activate widgets; `route_key_down` also omits `.Page_Up`/`.Page_Down` from setting `focus.visible = true`. Meanwhile `focus_step` does not skip targets with zero layout width/height.
5. **Single-slot `Focus_Scope` instead of a stack** ([input.odin](../../src/input.odin)):
   - `Interaction.active_scope_id` is a single `Element_ID` overwritten in declaration order regardless of `z_index`, and `focus_before_scope` stores only one previous focus ID. Nested overlays (dropdown/popover/context menu inside a modal, or stacked modals) lose intermediate focus return targets and can have focus or Escape hijacked by declaration order.
6. **Global `Escape` routing & key repeat** ([input.odin](../../src/input.odin)):
   - `route_key_down` routes `.Escape` unconditionally to `active_scope_id`, bypassing focused inner controls (`search_input`, `number_input`, active IME preedit), and `key_pressed` does not distinguish key-repeat events.
7. **Overlay z-index inversion** ([widgets.odin](../../src/widgets.odin), [widgets_controls.odin](../../src/widgets_controls.odin)):
   - `DEFAULT_POPOVER (100) < DEFAULT_TOOLTIP (150) < DEFAULT_MODAL (200) < DEFAULT_CONTEXT_MENU (220)`, causing tooltips and popovers anchored inside a modal to render behind the modal backdrop.
8. **Missing floating target aborts the entire frame** ([ui.odin](../../src/ui.odin), [widgets.odin](../../src/widgets.odin)):
   - `configure_open_element` and `open_popover` call `layout_submit_failed` when an anchor is missing or declared later in the frame, rejecting the whole frame instead of closing/skipping the dependent overlay.
