# Idiomatic Odin Reference (Verified Against Local Odin Docs)

> Source of truth on disk: `/home/mom/Projects/lib/Odin/odin-docs.md`, `/home/mom/Projects/lib/Odin/examples/demo/demo.odin`, and `/home/mom/Projects/lib/Odin/core/`.
> **Never guess Odin syntax or conversions from C++/Go/Rust habits — verify against the local docs above.**

## 1. Untyped Constants — Stop Casting Literals!
In Odin, numeric, boolean, rune, and string literals are **untyped** and implicitly convert to any compatible target type without truncation (`odin-docs.md`: *Untyped types* & *Implicit type conversions*):

- **Bad (C++-style):** `clamp(val, f32(0.0), f32(1.0))`, `max(w, u32(1))`, `x := f32(0.0)`, `n := u32(0)`, `i32(0)`
- **Good (Idiomatic Odin):** `clamp(val, 0, 1)`, `max(w, 1)`, `x: f32`, `n: u32`
- **Constant declarations:** Prefer untyped constants (`TILE_SIZE :: 16`, `DEFAULT_SCALE :: 1.0`) unless a concrete type is specifically required for ABI/pointer size. Untyped constants work seamlessly with `int`, `u32`, `f32`, `f64`, etc. without casts.
- **Note:** Only cast a literal when *inferring* the type of a new variable with `:=` (or better, declare the type explicitly: `x: f32 = 1` instead of `x := f32(1)`), or when disambiguating an overloaded/polymorphic call where neither argument has a concrete type yet.

## 2. Zero Initialization
All variables in Odin are zero-initialized by default (`odin-docs.md`: *Zero values*):
- **Bad:** `count: int = 0`, `offset: f32 = 0.0`, `found: bool = false`, `name: string = ""`, `ptr: rawptr = nil`
- **Good:** `count: int`, `offset: f32`, `found: bool`, `name: string`, `ptr: rawptr`
- Use `{}` for aggregate zero values (`bounds: Bounds`, `return {}`), and prefer `0`, `false`, `""`, `nil` over `{}` for scalar/pointer types.
- Use `= ---` only when intentionally leaving a large local buffer uninitialized for performance.

## 3. Implicit Type Conversions Built Into Odin
Verified list from `odin-docs.md` (*Implicit type conversions*):
- `^T` → `rawptr` and `[^]T` → `rawptr`: **Never write `rawptr(&x)`** when passing to a `rawptr` parameter or field.
- `T` → `[N]T` and `T` → `#simd[N]T`: Broadcast scalars directly (`w8: #simd[8]u32 = weight`, not `#simd[8]u32{weight, weight, ...}`).
- Any variant → `union`: **Never write `Color(rgba)`** when assigning to a `Color` variable/field/parameter (only needed in ternary `cond ? a : b` if the two branches have different concrete types).
- `using` / `#subtype` subtypes convert implicitly to their base type.
- Implicit enum selectors: Write `.OnDemand`, `.Center`, `.Integrated` whenever the target enum type is known (never `sati.Frame_Mode.OnDemand` when assigning to a `Frame_Rate` / `Frame_Mode` field unless disambiguating a union).

## 4. Optionals, Maps, Unions & Error Handling
- Use `or_else` instead of `if v, ok := ...; !ok`:
  - `val := m[key] or_else default_val`
  - `op := cfg.opacity.? or_else 1`
- Use `or_return` / `or_continue` / `or_break` when propagating `(T, bool)` or `Error` cleanly.
- Use `val, ok := m[key]` or `&m[key]` when mutating map values in place; use `map_entry(&m, key)` when you need a single-lookup check-and-insert (never `if k in m` followed by `m[k] = v`).

## 5. Memory, Allocators & High-Level Sati APIs
- `context.temp_allocator` is reset per frame by Sati's loop — use it for frame-local scratch strings/slices instead of heap `make`/`delete`, and never call `free_all(context.temp_allocator)` inside `build_ui`.
- Pass large structs (`Theme_Palette`, `Resolved_Widget_Style`, `Widget_Theme`) by pointer (`^T`) on hot paths instead of copying hundreds of bytes / kilobytes by value per widget.
- Prefer Sati's high-level public APIs (`sati.run`, `sati.box`, `sati.button`, `sati.text`, `sati.draw_*`) over poking internal `State` fields or writing manual frame loops unless testing/benchmarking internals.

## 6. Strict Compiler Flags Required in Sati
All Sati packages and examples must compile cleanly with zero warnings under:
```sh
odin check <pkg> -vet -strict-style -vet-tabs -disallow-do -warnings-as-errors
```
