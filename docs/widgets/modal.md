# Modal

## 1. Overview & Sati API

Centered dialog overlay with full-viewport blocking scrim, `Focus_Scope` Tab trapping, focus restoration on close, and configurable Escape / outside-click dismissal. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Modal_Config :: struct {
	using box:                Box_Config,
	color_backdrop:           Color,
	z_index:                  i16,
	dismiss_on_outside_click: bool,
	dismiss_on_escape:        bool,
}

DEFAULT_MODAL :: Modal_Config{
	width                    = {mode = .Fixed, value = 320},
	padding                  = {16, 16, 16, 16},
	child_gap                = 12,
	layout_direction         = .TopToBottom,
	z_index                  = 200,
	dismiss_on_outside_click = true,
	dismiss_on_escape        = true,
}

modal       :: proc(open: ^bool, config: Modal_Config = DEFAULT_MODAL, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
open_modal  :: proc(open: ^bool, config: Modal_Config = DEFAULT_MODAL, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
close_modal :: proc(handle: Overlay_Scope, ctx: ^Context = nil)
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open : "Caller sets open^ = true (save prior focus, cancel bg gestures, focus initial target)"
    Open --> Open : "Tab / Shift+Tab cycles strictly within modal controls"
    Open --> Closed : "Backdrop click (if enabled) / non-repeat Escape (if topmost) / action button -> restore focus"
```

## 3. Standard Expected Control Flow & Control Paths

### Blocking, Focus Trap & LIFO Stack Paths (W3C ARIA APG Dialog)
- **Full inert backdrop**: Full-viewport scrim (`pointer_blocker = true`) prevents pointer clicks, hover, wheel scrolling, and background keyboard shortcuts/focus from reaching covered windows/panels.
- **Opening**: Cancels in-progress background pointer/drag gestures, saves prior focus onto a **stack**, and moves focus to `autofocus` (or first focusable widget inside modal, keeping modal container as trap if zero focusable children exist).
- **Nested stack & overlays inside modal**: Pushing a second modal or opening a `dropdown`/`popover`/`context_menu`/`tooltip` inside a modal places it at higher z-order; `Tab` stays inside the active modal + its child portal; `Escape` and backdrop clicks affect **topmost** overlay first (never cascading down to underlying modals on held key repeat!).
- **Closing**: Pops the stack, returns focus to the saved target (e.g. button in outer modal or main page), falling back cleanly if that trigger disappeared.

### Dismissal Paths
- **Backdrop click**: When `dismiss_on_outside_click = true`, clicking outside the dialog container closes cleanly — dragging a text selection from *inside* the dialog onto the backdrop must **never** dismiss!
- **Immediate close**: Closing should prevent rendering the dismissed modal for an extra frame.

## 4. Reference Implementation Patterns

- **rune / rune-kit** (`rune-kit/src/dialog.rs`, `rune/src/runtime/input/{modal_focus.rs,focus.rs,pointer.rs}`):
  - Explicit LIFO stack `ModalFocus::Open(Vec<ModalLayer { path, restore, opened }>)`; `refresh_modal_index()` keeps portals/popovers anchored inside the modal reachable! Cancels background drags on open, ignores key repeat on Escape, dismisses on outside `pointer_down`, and preserves handler-assigned focus if an outside target was intentionally chosen on close.
- **egui** (`egui/src/containers/modal.rs`):
  - Tracks explicit `top_modal_layer()`, captures `any_popup_open = Popup::is_any_open(ctx)` before dialog body, wraps dialog body in `Sense::CLICK | Sense::DRAG` so interior clicks don't leak to scrim, and consumes `Escape` strictly when `is_top_modal && !any_popup_open`.

## 5. Special & Edge Cases

- **Nested modals (Modal B opened from Modal A)**: Dismissing B must restore focus to the button inside A, NOT lose A's saved outside focus target!
- **Popover, Dropdown, Context Menu, or Tooltip inside a Modal**: Z-index, hit testing, and Escape ordering must keep inner overlays above the modal.
- **Text-selection drag starting inside dialog and releasing on backdrop**: Must not trigger outside-click dismissal.
- **Modal taller than small viewport**: Centered layout (`alignment = .Center`) must clamp/scroll top `>= 0` so title/close controls don't overflow off the top edge.
- **Zero focusable children**: `Tab` must remain trapped (never fall back to background controls).

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Full-viewport scrim (`pointer_blocker = true`, `z_index = 200`), blocks background clicks/hover/wheel, wraps `Focus_Scope` to keep Tab inside dialog, auto-focuses first child on open, restores `focus_before_scope` on close, and ignores inside-to-outside drags on `backdrop_resp.activated` (`modal_traps_focus_blocks_background_and_restores_focus_on_close`).

### Concrete Bugs & Gaps
1. **Bug — Single-slot `Focus_Scope` breaks stacked modals and overlays inside modals**: `active_scope_id` is last-declared-wins (ignoring `z_index`) and `focus_before_scope` only saves one `Element_ID` when `previous_scope == 0`. Nested modals or dropdowns inside modals lose outer focus restoration and can have Escape/Tab hijacked by declaration order!
2. **Bug — Tooltips & Popovers inside a Modal render BEHIND it**: `DEFAULT_TOOLTIP.z_index = 150` and `DEFAULT_POPOVER.z_index = 100` are both lower than `DEFAULT_MODAL.z_index = 200`.
3. **Bug — 1-frame visual linger on dismissal**: Setting `open^ = false` on Escape or outside click does not early-return before opening `"dialog"`, keeping the dismissed modal drawn for 1 extra frame.
4. **Bug — Escape steals from inner controls & ignores key repeat**: `route_key_down` routes Escape unconditionally to `backdrop_id` (bypassing `search_input`/`number_input` inner Escape) and doesn't guard `event.repeat`.
5. **Other gaps**: No `if open == nil || !open^` guard inside `open_modal`, no `autofocus` preference over first control, and no viewport top-clamping/scroll fallback when modal height exceeds viewport height.
