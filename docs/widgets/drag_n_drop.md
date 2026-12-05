# Drag and Drop (Internal & External OS)

## 1. Overview & Sati API

Covers **internal payload drags** ([drag_n_drop.odin](../../src/drag_n_drop.odin)) and **external OS file/text drop polling** ([input.odin](../../src/input.odin), [platform_sdl.odin](../../src/platform_sdl.odin)).

```odin
DRAG_START_DISTANCE :: f32(5)

Drag_Source_Result :: struct {
	dragging: bool,
}

Drop_Target_Result :: struct {
	hovered:  bool,
	dropped:  bool,
	payload:  []u8,
	position: [2]f32,
}

External_Drop_Kind :: enum u8 {
	Begin,
	Position,
	File,
	Text,
	Complete,
}

External_Drop_Event :: struct {
	kind:     External_Drop_Kind,
	position: [2]f32,
	data:     string,
}

drag_source        :: proc(kind: u32, payload: []u8, id: ID = {}, ctx: ^Context = nil) -> Drag_Source_Result
drop_target        :: proc(kind: u32, id: ID = {}, ctx: ^Context = nil) -> Drop_Target_Result
is_dragging        :: proc(kind: u32 = 0, ctx: ^Context = nil) -> (active: bool, position: [2]f32, drag_kind: u32)
poll_external_drop :: proc(ctx: ^Context = nil) -> (event: External_Drop_Event, ok: bool)
```

## 2. State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Armed : "Left press on drag_source (capture active)"
    Armed --> Idle : "Release < deadzone -> normal click"
    Armed --> Dragging : "Pointer travel >= DRAG_START_DISTANCE (5px) -> suppress click, Grabbing"
    Dragging --> Idle : "Escape cancel (disarm capture) / Window blur / Capture cancel"
    Dragging --> Dropped : "Left release -> set dropped=true for 1 frame"
    Dropped --> Idle : "Next frame dnd_prepare_frame clears payload & drop_consumed"
```

## 3. Standard Expected Control Flow & Control Paths

### Internal DnD Control Paths
- **Deadzone & click separation**: Pressing inside a source arms capture as a potential click or drag. Crossing `DRAG_START_DISTANCE` promotes to `Dragging`, clones `payload`, switches cursor to `.Grabbing`, and **must suppress click activation** on release even if released back inside the source.
- **Declaration-order independence**: Drag transition updates on frame start (`dnd_prepare_frame`) before UI declaration so targets declared either *before* or *after* the source see drops on the same frame.
- **Nested & blocked targets**: Drop hover and final delivery hit-test front-to-back respecting z-order and `pointer_blocker` (modals/overlays block drop zones behind them), and **innermost** matching `drop_target` wins exclusively (`drop_consumed = true`).
- **Cancellation**: Pressing `Escape` cancels drag AND disarms pointer capture so keeping the mouse button down cannot immediately restart the drag on the same/next frame. Window blur also cancels.
- **Source unmounts mid-drag**: Dragging an item out of a scrolling virtual list or removing the source card ("lifted in air") should allow the active drag payload to complete cleanly.

### External OS Drop Control Paths
- Platform drops emit `Begin -> Position* -> File* / Text* -> Complete` (or cancel cleanly if OS drag leaves window / user hits Escape), waking `.OnDemand` frames and ideally persisting hover feedback across idle frames while an OS drag pauses over a target.

## 4. Reference Implementation Patterns

- **egui** (`egui/src/drag_and_drop.rs`, `interaction.rs`, `ui.rs`, `raw_input.rs`):
  - `Sense::click_and_drag()` holds until travel `> 6pt`, duration `> 0.8s`, or leave, and suppresses `clicked()` once dragged. Source unmount explicitly preserves `DragAndDrop` payload (`interaction.rs`). `Escape` clears BOTH `DragAndDrop` payload AND `potential_drag_id` so holding the mouse button cannot restart drag. `dnd_drag_source` draws ghost previews in `Order::Tooltip`; `dnd_drop_zone` dims incompatible zones. External `hovered_files` persist across idle frames until OS clears them.
- **rune / rune-kit** (`rune-kit/src/grip.rs`, `shell/reorder.rs`, `rune/src/runtime/input/{pointer.rs,keys.rs,drop.rs}`):
  - `Escape` drops press (`drop_press()`) cleanly (`cancelled: true`). `Grip<T>` detects lost releases via unacknowledged moves. External OS drops route `Hover`/`Move`/`Drop`/`Leave` to **innermost** matching element honoring modals, partial extension filtering, and unmount hover cleanup.
- **gpui** (`gpui/src/elements/div.rs`, `window.rs`):
  - `DRAG_THRESHOLD = 2.0px` clears `pending_mouse_down` (no click on release), renders custom ghost at `pos - cursor_offset`, dispatches `on_drop` in **Bubble phase (innermost first)** with `stop_propagation()`, and unifies OS `FileDropEvent` directly into `active_drag` / normal drop hit-testing.

## 5. Special & Edge Cases

- **`Escape` pressed while mouse button stays held**: Drag must stay cancelled until a brand new press starts.
- **Nested `drop_target` inside outer `drop_target`**: Innermost matching target under cursor must receive `hovered = true` and `dropped = true`, NOT the enclosing parent.
- **Single-frame fast drag-drop (`Pointer_Down + Move(>=5) + Pointer_Up`)**: Should either support same-frame drop or handle cleanly without stuck state.
- **Release over modal or incompatible zone**: Payload discards cleanly (`dnd_prepare_frame` clears on next frame) with cursor feedback (`.Not_Allowed` when rejected).
- **Multiple external OS drop listeners or idle hover**: Multiple widgets inspecting drops shouldn't steal raw queue items from one another, and OS hover over target shouldn't disappear on idle frames.

## 6. Sati Phoenix Current Behavior & Gap Audit

### Matches Standard
- 5px Euclidean deadzone (`DRAG_START_DISTANCE`), declaration-order independence between source and target (`dnd_prepare_frame` runs before UI), single-consumption delivery (`drop_consumed`), next-frame cleanup, window blur cancellation, modal `pointer_blocker` occlusion (`dnd_hit_element` walks `pointer_hits`), and `.OnDemand` wakes on external drops (`test.odin`).

### Concrete Bugs & Gaps
1. **Critical Bug — `Escape` while mouse button remains held immediately restarts drag in the SAME frame**: `dnd_prepare_frame` clears `state.dnd` on `.Escape`, but does **not** cancel `state.interaction.pointer_gesture`. When `drag_source()` runs later that frame while `pointer.down` is still true, `!dnd.active && resp.captured && hypot >= 5` immediately triggers again!
2. **Bug — Dragging does NOT suppress click activation on the source**: `drag_source` leaves `pointer_gesture.activate_on_release = true`, so dragging a clickable button `>= 5px` and releasing back over it fires BOTH DnD drop and `response.activated = true`.
3. **Bug — Nested `drop_target`s deliver drop to OUTERMOST parent instead of INNERMOST child**: `dnd_hit_element` returns `true` for every hit element along the ancestor chain, and `drop_target` sets `dnd.drop_consumed = true` on whichever calls `drop_target()` first in UI build order (parent before child). Both parent and child also simultaneously report `hovered = true`.
4. **Bug — Single-frame `Pointer_Down + Move + Pointer_Up` cannot initiate drag**: `drag_source` gates on `resp.captured`, which is `false` once `Pointer_Up` arrives in the same frame batch.
5. **Bug — Unmounting `drag_source` cancels active drag**: `input_targets_reconcile` sets `gesture.cancelled = true` when the source target disappears, causing `dnd_prepare_frame` to wipe `state.dnd` before drop.
6. **External OS drop limitations**:
   - `poll_external_drop` is global, raw, and single-consumer (`external_drop_cursor` shared cursor): not routed through layout hit-testing or modal `pointer_blocker`.
   - Cleared on every `end_frame` (`input_reset_batch`): no persistent OS drop hover state across idle frames, no explicit `Cancel`/`Leave` event kind, and files arrive individually rather than batched per drop.
7. **Missing DnD features**: No `can_drop` predicate / rejected-target `.Not_Allowed` cursor, no built-in drag ghost preview layer, no edge auto-scrolling during drags, and no outbound OS drag initiation.
