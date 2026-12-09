# Odin `dev-2026-12` Stack-Escape Warning in `sati.scroll_pane`

## 1. Overview & Observed Warning

- **Odin compiler version:** `dev-2026-12:709b1cf51` (`/home/mom/Projects/lib/Odin/odin`)
- **Relevant Odin escape-analysis commits:**
  - `8ea02cc73` (2026-10-07): *"Add flow-based escape analysis of stack memory, reported as warnings"*
  - `675605c5c` (2026-11-24): *"escape-analysis: Name the call a stack pointer went through"*
  - `ac756bb31` (2026-11-25): *"Escape analysis: follow the deferred procedures of calls at scope end"*
- **Triggered by:** `nu build.nu` (`odin build src -o:none ...`) or:
  ```sh
  odin check src -no-entry-point
  ```

On commit `cb599a1`, the warning appeared at `src/layout.odin(81:4)`. After moving the demo globals into `src/layout.odin`, it appears at `src/layout.odin(89:4)`:

```text
/home/mom/Projects/sati phoenix/src/layout.odin(89:4) Warning: 'sati.scroll_pane({...}, "items", ctx)' may keep a reference to the stack memory of a compound literal after the procedure returns 
	sati.scroll_pane({ 
	^~~^ 
	The call to 'sati.scroll_pane' stores its parameter 'config.box' in memory reached through its parameter 'ctx' 
	Suggestion: If this is intended, make it explicit with a conversion to 'rawptr' or 'uintptr', or a 'transmute' 
```

**Verdict:** This is a **compiler false positive** in `/home/mom/Projects/lib/Odin/src/check_escape.cpp`. Sati Phoenix does **not** retain any stack pointer or slice backing array across the frame boundary.

---

## 2. Why Sati Phoenix Is Safe

A complete field-by-field trace of `Box_Config` (`sati/ui.odin:141-163`) through `open_scroll_pane` (`sati/widgets.odin:537-583`), `open_box` (`sati/ui.odin:170-178`), and `configure_open_element` (`sati/ui.odin:190-266`) confirms zero dangling references:

1. **`border: []Border` and `shadow: []Shadow` are cloned, not aliased.**
   - In `configure_open_element` (`sati/ui.odin:249-258`), non-empty `config.border` and `config.shadow` slices are copied into `state.scratch` via `slice.clone(..., allocator)`.
   - `Border` (`sati/ui.odin:387-391`) contains only `inset: f32`, `width: Insets` (`[4]f32`-equivalent struct), and `color: Color` (`union { RGBA, Gradient }`).
   - `Shadow` (`sati/ui.odin:295-301`) contains only `color: Color`, `offset: [2]f32`, `blur: f32`, `spread: f32`, and `inset: bool`.
   - Neither `Border`, `Shadow`, `RGBA` (`[4]f32`), nor `Gradient` (`sati/ui.odin:320-325`, inline array `[GRADIENT_STOP_MAX]Gradient_Color_Stop`) contains any pointer, slice, or string.
   - `slice.clone` (`/home/mom/Projects/lib/Odin/core/slice/slice.odin:465-469`) allocates via `non_zero_make` and copies via `copy(d[:], a)` (`/home/mom/Projects/lib/Odin/base/runtime/core_builtin.odin:73-89`, calling `intrinsics.mem_copy`). In `check_escape.cpp`, `case BuiltinProc_mem_copy` (`L3420-3434`) and `escape_call_flows` (`L3291-3294`) both check `escape_type_has_pointers(pointee)`, see `Border`/`Shadow` are pointer-free, and emit zero flows from `config.border`/`config.shadow`.
2. **`floating.target: ID` is only hashed, never stored.**
   - `ID :: union { string, Element_Key, Scoped_Element_Key, Element_ID }` (`sati/ui.odin:636`) does contain `string`, which has a data pointer.
   - However, `configure_open_element` (`sati/ui.odin:219`) only passes `floating.target` to `frame_lookup` (`sati/ui.odin:661-671`), which hashes it with `scoped_hash` into a `u64` lookup key and stores only `target: int` in `node.attachment` (`sati/ui.odin:226-232`).
3. **Every other field copied into `Element` is pure value data (zero pointers).**
   - `width`, `height`, `padding`, `child_gap`, `alignment`, `layout_direction`, `aspect_ratio`, `pointer_blocker`, `clip`, `scroll`, `corner_radius`, `floating.target_alignment`, `floating.self_alignment`, `floating.offset`, `floating.expand`, `floating.z_index`, `floating.inherit_clip`, `color`, `overlay_color`, `image`, `image_fit`, `image_focus`, and `image_zoom` contain zero pointers.

### Affected Widget Configs

Any caller passing a stack slice compound literal (`border = {{...}}` or `shadow = {{...}}`) mixed with runtime values directly into a struct that embeds `using box: Box_Config` can hit this bug on Odin `dev-2026-12`. All 8 widget configs in `sati/widgets.odin` have `using box: Box_Config`:

- `Button_Config` (`sati/widgets.odin:9-13`)
- `Checkbox_Config` (`sati/widgets.odin:94-100`)
- `Toggle_Config` (`sati/widgets.odin:161-169`)
- `Slider_Config` (`sati/widgets.odin:239-248`)
- `Scrollbar_Config` (`sati/widgets.odin:392-401`)
- `Scroll_Pane_Config` (`sati/widgets.odin:509-513`)
- `Popover_Config` (`sati/widgets.odin:609-618`)
- `Modal_Config` (`sati/widgets.odin:712-718`)

---

## 3. Root Cause in Odin (`/home/mom/Projects/lib/Odin/src/check_escape.cpp`)

The false positive happens because **three** behaviors in `check_escape.cpp` combine:

### Cause 1 — `escape_type_is_plain` treats pointer-free structs, unions, and arrays as non-plain

In `check_escape.cpp:968-986`:

```cpp
gb_internal bool escape_type_is_plain(Type *t) {
	t = base_type(t);
	if (t == nullptr) {
		return true;
	}
	switch (t->kind) {
	case Type_Basic:
	case Type_SimdVector:
		return !escape_type_has_pointers(t);

	case Type_Enum:
	case Type_BitSet:
	case Type_BitField:
	case Type_Matrix:
	case Type_Proc:
		return true;
	}
	return false;
}
```

Unlike `escape_type_has_pointers` (`check_escape.cpp:912-966`), `escape_type_is_plain` returns `false` for **all** `Type_Struct`, `Type_Union`, and `Type_Array` values, even when `!escape_type_has_pointers(t)`.

Because callers at `L2995` (`escape_ident_value`), `L3621` (`escape_expr`), `L3674` (`Ast_CompoundLit`), `L5049` (`ValueDecl`), and `L5157` (`AssignStmt`) use `escape_type_is_plain` to decide whether to track escape facts, and `escape_exit` (`L4341-4377`) does not filter out pointer-free flows, `configure_open_element` (`sati/ui.odin:190-266`) generates spurious `EscapeFlow`s from `config` into `state` (`Element` fields reached through `state.layout.building.elements`) for pointer-free aggregates:

- `Sizing.width`, `Sizing.height` (`sati/ui.odin:193, 201` -> `Axis_Sizing` struct)
- `alignment` (`L206` -> `Alignment` struct)
- `corner_radius` (`L212` -> `Corner_Radius` struct)
- `floating.target_alignment`, `floating.self_alignment` (`L229-230` -> `Alignment` structs)
- `floating.expand`, `image_focus` (`L234, L263` -> `[2]f32` arrays)
- `color`, `overlay_color` (`L259-260` -> `Color` union)

*(Scalars such as `padding.left` or `floating.offset.x` are read as `f32`, which is a plain `Type_Basic`, so they do not generate flows.)*

`open_box` inherits those spurious flows, and `open_scroll_pane` (`sati/widgets.odin:542-557`) forwards `config.box` / `config.sizing` / `config.color` / etc., prepending `Scroll_Pane_Config.box` to `param_path`.

### Cause 2 — `Ast_CompoundLit` misses `using`-promoted struct fields

In `case_ast_node(cl, CompoundLit, expr)` (`check_escape.cpp:3655-3668`):

```cpp
} else if (t->kind == Type_Struct) {
	isize index = i;
	if (elem->kind == Ast_FieldValue) {
		index = escape_field_index(t->Struct.fields, elem->FieldValue.field);
	}
	path = {};
	if (0 <= index && index < t->Struct.fields.count) {
		Entity *f = t->Struct.fields[index];
		elem_type = f->type;
		if (!t->Struct.is_raw_union) {
			path = escape_path_of(EscapeStep_Field, f);
		}
	}
```

`escape_field_index` (`check_escape.cpp:1506-1516`) only searches `t->Struct.fields` — the **direct** fields of `Scroll_Pane_Config` (`box`, `scroll_bar`, `scroll_bar_config`). It does not use `lookup_field` (unlike `check_expr.cpp:14586`), so for `border = {{...}}` (promoted through `using box: Box_Config`), `escape_field_index` returns `-1`.

That causes `check_escape.cpp` to attach `border`'s stack-allocated slice `EscapeOrigin_Temp` at `path = {}` on the **entire** `Scroll_Pane_Config` compound literal instead of at `[Scroll_Pane_Config.box, Box_Config.border]`.

Then, when evaluating `sati.scroll_pane(...)`'s spurious `EscapeFlow` (`param_path = [Scroll_Pane_Config.box, Sizing.width]`), `escape_project_into` (`check_escape.cpp:650-656`) runs:

```cpp
if (escape_path_has_prefix(f.path, path)) {
	escape_value_add(out, slice(f.path, path.count, f.path.count), f.origin, f.definite);
} else if (escape_path_has_prefix(path, f.path)) {
	escape_value_add(out, {}, escape_origin_within(f.origin, path, f.path.count), f.definite);
}
```

Because `f.path` is `{}` (empty), `escape_path_has_prefix(path, f.path)` is `true` for **every** `param_path`, so `border`'s stack slice origin is projected onto `Sizing.width` (and every other spurious flow from Cause 1) and reported as escaping into `ctx`.

- **Why `sati.box` in `src/layout.odin` did not warn:** `border` is a direct field of `Box_Config`, so `Ast_CompoundLit` finds it, records `f.path = [Box_Config.border]`, and `escape_project_into` sees it does not overlap `.width`/`.color`/etc.
- **Why constant literals didn't trigger this in trivial snippets:** If every field of the compound literal is a compile-time constant (`Addressing_Constant`), `escape_expr` (`check_escape.cpp:3607-3613`) returns `escape_value()` immediately for non-slice constants before entering `case CompoundLit`. Using runtime values (`sati.grow()`, `palette.color_border`, `show_scroll_bar`) makes the outer `Scroll_Pane_Config` compound literal `Addressing_Value`.
- **Note:** `escape_nil_paths` (`check_escape.cpp:1754-1760`) already hits the same direct-field limitation and bails out with the comment `// e.g. a field reached through 'using'`.

### Cause 3 — Diagnostic truncation (`'config.box'` instead of `'config.box.sizing.width'`)

In `configure_open_element` (`sati/ui.odin:193`), `width, height := config.width, config.height` reads `Box_Config.sizing.width`. `escape_selector_path` (`check_escape.cpp:1477-1494`) emits only one step for the leaf `Entity *f` (`Sizing.width`), omitting the intermediate `using` field `Box_Config.sizing`.

Because `node.sizing = {.X = width, .Y = height}` (`sati/ui.odin:201`) is the first non-plain store in `configure_open_element`, the first `EscapeFlow` propagated to `scroll_pane` has `param_path = [Scroll_Pane_Config.box, Sizing.width]`.

When `escape_report_emit` formats `'config.box'` via `escape_append_fields` (`check_escape.cpp:3921-3933`):
- Step 0: `Scroll_Pane_Config.box` is a direct field of `Scroll_Pane_Config` -> appends `.box`, advances `t` to `Box_Config`.
- Step 1: `Sizing.width` is **not** a direct field of `Box_Config` -> `escape_struct_has_field` returns `false` and the loop `break`s.

So the warning prints `'config.box'` instead of `.sizing.width` (and stops on `'ctx'` at `Context` / `^Context` because `base_type(^Context)` is a pointer, not a struct).

---

## 4. Minimal Reproducer

Zero-dependency reproducer (saved during investigation as [repro_escape_using.odin](file:///home/mom/.gemini/antigravity-cli/brain/4636cf3a-e251-43f3-9759-4789339df022/scratch/repro_escape_using.odin)):

```odin
package repro

Axis_Sizing :: struct {
	value: f32,
}

Sizing :: struct {
	width, height: Axis_Sizing,
}

Inner :: struct {
	using sizing: Sizing,
	border:       []int,
}

Outer :: struct {
	using inner: Inner,
	flag:        bool,
}

Elem :: struct {
	sizing: [2]Axis_Sizing,
}

State :: struct {
	elems: []Elem,
}

store_inner :: proc(s: ^State, cfg: Inner) {
	w, h := cfg.width, cfg.height
	s.elems[0].sizing = {w, h}
}

store_outer :: proc(s: ^State, cfg: Outer) {
	store_inner(s, cfg.inner)
}

caller :: proc(s: ^State, x: f32, b: int) {
	// Does NOT warn: `border` is a direct field of Inner -> path [.border]
	store_inner(s, {width = {x}, border = {b}})

	// FALSE POSITIVE warning: `border` is promoted via `using inner` on Outer -> path {}
	store_outer(s, {width = {x}, border = {b}})
}
```

Command:

```sh
odin check repro_escape_using.odin -file -no-entry-point
```

Observed output (`exit=0`):

```text
/home/mom/.gemini/antigravity-cli/brain/4636cf3a-e251-43f3-9759-4789339df022/scratch/repro_escape_using.odin(43:2) Warning: 'store_outer(s, {width = {x}, border = {b}})' may keep a reference to the stack memory of a compound literal after the procedure returns 
	store_outer(s, {width = {x}, border = {b}}) 
	^~~~~~~~~~^ 
	The call to 'store_outer' stores its parameter 'cfg.inner' in memory reached through its parameter 's' 
	Suggestion: If this is intended, make it explicit with a conversion to 'rawptr' or 'uintptr', or a 'transmute' 
```

`store_inner` produces zero warnings; `store_outer` reproduces the exact warning from `sati.scroll_pane`.

---

## 5. How to Fix

### Option A — Fix the Compiler Bug in `/home/mom/Projects/lib/Odin/src/check_escape.cpp`

1. **Skip pointer-free aggregates in `escape_type_is_plain` (`check_escape.cpp:968-986`):**
   - Return `!escape_type_has_pointers(t)` (or handle `Type_Struct`, `Type_Union`, `Type_Array`, `Type_EnumeratedArray`, `Type_FixedCapacityDynamicArray` identically via `!escape_type_has_pointers(t)`).
   - Verify raw-union writes remain intact: `escape_plain_store_writes` (`L4447-4449`) and `L5157` (`stored[i] = !escape_type_is_plain(lhs->tav.type) || escape_plain_store_writes(lhs)`) already force `escape_store` when writing a plain value into a raw union.
   - Optionally filter flows in `escape_exit` (`L4341-4377`) when `flow.kind == EscapeFlow_Value` and `escape_type_within(param->type, flow.param_path)` has `!escape_type_has_pointers(...)`.
2. **Resolve `using`-promoted fields in `Ast_CompoundLit` (`check_escape.cpp:3655-3668`):**
   - Instead of `escape_field_index(t->Struct.fields, elem->FieldValue.field)`, use `lookup_field(t, elem->FieldValue.field->Ident.interned, false)` (matching `src/check_expr.cpp:14586`; `lookup_field` is already called in `check_escape.cpp:5912`).
   - Build the full `EscapePath` across every step in `sel.index` (stopping before any raw union, just as `L3664` already skips fields of a raw union) and set `elem_type = sel.entity->type`. Note that `sel.indirect` should not happen on value compound literals without pointer derefs, or can be guarded if needed.
3. **Preserve full `using` field chains in `escape_selector_path` (`check_escape.cpp:1477-1494`):**
   - Resolve `se->selector` with `lookup_field(type_deref(se->expr->tav.type), ...)` and emit the chain of `EscapeStep_Field` steps so paths like `Box_Config.sizing.width` stay accurate instead of truncating at `.box` in `escape_append_fields`.
4. **Verify the Odin fix:**
   - Add a regression test case under `/home/mom/Projects/lib/Odin/tests/issues/` alongside `test_issue_escape_stored_field` and `test_issue_escape_diagnostics`, and register it in `/home/mom/Projects/lib/Odin/tests/issues/run.sh` (and `run.bat`).
   - Rebuild `/home/mom/Projects/lib/Odin/odin`, run `/home/mom/Projects/lib/Odin/tests/issues/run.sh`, and run `odin check src -no-entry-point` in `/home/mom/Projects/sati phoenix`.

### Option B — Clean Sati-Side Workarounds on Stock Odin `dev-2026-12`

If keeping stock Odin untouched:

- **Per call site:** Nest `box = { ..., border = {{...}} }` explicitly instead of relying on `using box` field promotion when passing compound-literal slices (`border` or `shadow`) into a widget config:
  ```odin
  sati.scroll_pane({
      box = {
          width            = sati.grow(),
          height           = sati.grow(),
          padding          = sati.insets(8),
          child_gap        = 4,
          layout_direction = .TopToBottom,
          color            = palette.color_recessed,
          border           = {{width = sati.insets(1), color = palette.color_border}},
          scroll           = {vertical = true},
      },
      scroll_bar        = show_scroll_bar,
      scroll_bar_config = sati.DEFAULT_SCROLLBAR,
  }, "items", ctx)
  ```
- **Library-wide:** Remove `using` from `box: Box_Config` on the 8 widget config structs in `sati/widgets.odin`, forcing `box = { ... }` uniformly at all call sites so callers never trigger `Ast_CompoundLit`'s `using` bug.
- **What NOT to do:**
  - Do **not** add `rawptr`, `uintptr`, or `transmute` casts as suggested by the compiler warning (that hides real escape bugs with unsafe casts).
  - Do **not** distort `configure_open_element` into manual scalar-by-scalar unpacking solely to work around `escape_type_is_plain`.
