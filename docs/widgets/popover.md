# Popover

## 1. Overview & Sati API

Anchored floating overlay tied to an earlier-declared trigger element (`target: ID`), with overflow flipping, viewport clamping, `Focus_Scope`, and outside-click / `Escape` dismissal. Implemented in [widgets.odin](../../src/widgets.odin).

```odin
Overlay_Scope :: struct {
	opened:      bool,
	focus_scope: Focus_Scope,
}

Popover_Config :: struct {
	using box:                Box_Config,
	target_alignment:         Alignment,
	self_alignment:           Alignment,
	offset:                   [2]f32,
	z_index:                  i16,
	dismiss_on_outside_click: bool,
	dismiss_on_escape:        bool,
	block_outside:            bool,
}

DEFAULT_POPOVER :: Popover_Config{
	padding                  = {8, 8, 8, 8},
	child_gap                = 6,
	layout_direction         = .TopToBottom,
	target_alignment         = {x = .Start, y = .End},
	self_alignment           = {x = .Start, y = .Start},
	offset                   = {0, 4},
	z_index                  = 100,
	dismiss_on_outside_click = true,
	dismiss_on_escape        = true,
	block_outside            = true,
}

popover       :: proc(open: ^bool, target: ID, config: Popover_Config = DEFAULT_POPOVER, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
open_popover  :: proc(open: ^bool, target: ID, config: Popover_Config = DEFAULT_POPOVER, id: ID = {}, ctx: ^Context = nil) -> Overlay_Scope
close_popover :: proc(handle: Overlay_Scope, ctx: ^Context = nil)
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open : "Caller sets open^ = true (focus captured, anchored to target)"
    Open --> Closed : "Outside pointer click / Escape / trigger re-click toggle (restore focus)"
```

## 3. Standard Expected Control Flow & Control Paths

### Anchor Positioning Paths
- Positioned relative to `target`'s published bounds using `target_alignment`, `self_alignment`, and `offset`.
- **Overflow flip**: When preferred placement overflows the viewport on an axis, flip `target_alignment`, `self_alignment`, and `offset` sign if the flipped placement overflows less.
- **Viewport margin & max-size constrain**: Clamp within `[margin, viewport - size - margin]` and constrain max dimensions to available viewport room (`anchored_fit`) so long content scrolls instead of clipping off-screen.
- **Clipped/removed anchor**: If the anchor scrolls out of view or unmounts while `open^ == true`, hide/close gracefully without crashing the entire UI frame.

### Dismissal & Modal vs Non-Modal Paths
- **Outside click**: Dismisses immediately on press outside (primary/secondary/middle) without lingering visibly for an extra frame; re-clicking the anchor closes cleanly **without reopening** in the same click.
- **Non-modal (`block_outside = false`)**: Allows hover/clicks on background UI directly (no full-screen input trap) while still dismissing on outside click.
- **Modal (`block_outside = true`)**: Traps Tab navigation via `Focus_Scope` and restores prior focus on close.
- **Topmost `Escape`**: Only the innermost/topmost open overlay handles `Escape` (non-repeat) after giving focused inner controls (`search_input`, IME) first chance.

## 4. Reference Implementation Patterns

- **rune-kit / rune** (`rune-kit/src/{popover.rs,popover_tests.rs,overlay.rs}`, `rune/src/runtime/anchor.rs`):
  - `anchor_position()` tests main-side flip, cross-axis alignment flip (`Start <-> End`), `[MARGIN, room - len - MARGIN]` clamping (`8pt`), and `anchored_fit` re-layout to force vertical scrolling when neither side fits. Full-window `scrim` eats trigger re-clicks cleanly and `.focus_return(&anchor_key)` restores focus to the trigger.
- **egui** (`egui/src/containers/popup.rs`):
  - Anchors to `response.interact_rect` (clipped anchor rect), runs an invisible sizing frame before first paint (`sizing_pass`) so flipped alignment has zero jump, tracks `press_started_while_open` to avoid press-to-open/release-to-close bugs, and refuses to close parent if `!is_any_submenu_open`.
- **gpui** (`gpui/src/elements/{anchored.rs,deferred.rs}`):
  - `deferred(anchored()).with_priority(p)` defers layout/paint to root overlay priority layers and snaps with viewport margin.

## 5. Special & Edge Cases

- **Trigger unmounted or scrolled out of view while open** (e.g., inside a virtual list).
- **Rapid trigger re-click while open**: Scrim/guard prevents close+reopen bounce on the same click.
- **Right/middle click outside**: Should dismiss (and optionally pass through cleanly in non-modal mode).
- **Popup taller than viewport**: Needs max-height constraint + inner scroll rather than spilling off bottom edge.
- **Popover opened inside a `modal`**: Needs higher `z_index` than modal (`> 200`) and nested `Focus_Scope` stack so Escape/outside click only closes the popover.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- Single-pass flip-on-overflow + clamp (`layout.odin`) with zero 1-frame position flash.
- Viewport backdrop `pointer_blocker` + `Focus_Scope` traps clicks/scroll/Tab and avoids trigger-reclick reopen bounce (`popover_anchors_consumes_outside_click_and_dismisses_on_escape`).

### Concrete Bugs & Gaps
1. **Bug — Missing `target` fails the ENTIRE frame**: `open_popover` calls `layout_submit_failed("popover target does not exist")` if the anchor scrolled off or didn't mount yet, aborting the whole UI frame instead of gracefully setting `open^ = false` or skipping.
2. **Bug — 1-frame visual linger on dismissal**: Setting `open^ = false` on outside click or `Escape` does **not** return early; `open_popover` continues building the panel (`opened = true`) for 1 extra frame.
3. **Bug — `block_outside = false` still blocks ALL outside input**: `open_popover` unconditionally calls `begin_focus_scope(backdrop_id)`, causing `is_target_in_scope` to reject every element outside the popover for hover, click, and Tab regardless of `block_outside`.
4. **Bug — Inside `modal`, popover renders BEHIND modal**: `DEFAULT_POPOVER.z_index = 100 < DEFAULT_MODAL.z_index = 200`, and single-slot `Focus_Scope` overwrites modal focus restoration!
5. **Bug — Outside click only dismisses on primary button RELEASE**: Right/middle clicks outside or press-outside + drag-inside fail to dismiss (`backdrop_resp.activated`).
6. **Other gaps**: No `if open == nil || !open^ { return {} }` guard in `open_popover`, anonymous panel box (`open_box(panel, nil, ctx)`) risks sibling collisions, clamps flush to `0px` (no margin), no max-size constrain when taller than viewport, no clipped-anchor check when trigger scrolls out of view, and `Escape` bypasses inner controls without repeat suppression.
