# Sati — Agent instructions

## Verification and usage efficiency
do whatever to save usage and tokens as long as it doesnt affect output quality like batching reads and tools and searched using less expensive subagents o do less demanding tasks like exploring batching cmds then parsing the combined output only do what is necessary and related always be honest dont lie or make stuff up etc u prolly know more tricks batch stuff everywhere possible 

Implement the requested changes, run the production build and Odin vet, inspect the resulting diff, and commit.

The owner performs manual visual and interaction verification by default.

Do not launch the native application, synthesize input, manipulate compositor windows, change display scaling, capture screenshots, record videos, generate image montages or perform automated pixel analysis unless explicitly requested.

Run existing targeted tests only when relevant to the affected behavior.

Do not repeatedly investigate unchanged code or reread previously established project context without a concrete reason.

Prioritize implementation correctness and architectural consistency over elaborate verification reports.

Report what was verified and what remains for the owner to verify.

These rules apply to all work in this repository. They are requirements, not suggestions. Follow the user's explicit instructions when they override a rule here.

## 1. Engineering principles

- Write imperative, procedural, data-oriented software in the Handmade tradition. Understand what the computer is doing: memory, execution, data movement, allocation, and the actual work performed.
- Optimize for correctness, simplicity, predictable performance, and ease of understanding, in that order. Prefer less machinery over more architecture.
- Solve the actual problem. Do not introduce a framework for a problem that needs a procedure, a loop, a slice, or a struct.
- Do not preserve bad design just because it already exists. If the requested work encounters a violation of these rules, identify its cause, fix it within the affected subsystem, and report the change. Report unrelated defects separately rather than silently expanding the patch.
- Do not add workarounds that hide symptoms, duplicate state, or preserve a broken abstraction. Remove the cause.
- Do not write speculative abstractions, unused extension points, defensive boilerplate, or code for hypothetical future requirements.
- Prefer direct solutions and existing language/core-library facilities. Do not add dependencies without permission. Reuse SDL and Clay where appropriate; do not rewrite working dependencies merely for ideological reasons.

## 2. Idiomatic Odin

- Write Odin, not C++, Rust, Java, TypeScript, or functional code translated into Odin syntax.
- Use plain structs for data and ordinary procedures for operations. No class emulation, inheritance, traits, virtual dispatch, service locators, dependency-injection frameworks, or artificial object lifecycles.
- Use Odin's arrays, slices, dynamic arrays, enumerated arrays, enums, bit sets, tagged unions, and `Maybe` when they represent the data naturally. Use `using` for straightforward data composition, not inheritance.
- Use ordinary `for` loops, `switch`, early returns, multiple return values, and `defer` for scoped cleanup. Avoid callback chains, closure-style pipelines, and unnecessary higher-order procedures.
- Prefer concrete types and procedures. Use parametric polymorphism or procedure groups only where actual repeated operations justify them. Do not manufacture generic frameworks.
- Use typed pointers and slices. Reserve `rawptr`, casts, and foreign calling conventions for boundaries that genuinely require them.
- Use `core:mem` and Odin's allocator facilities instead of inventing allocation abstractions or modifying arena internals.
- Use `:=` for clear local inference and `:` where explicit types communicate useful information. Prefer zero initialization where it represents a valid default. Use named fields for multi-field configuration and persistent state initialization.
- Keep code consistent with Odin's conventions and the repository's formatting; do not reformat unrelated code.

## 3. Naming and code shape

- Use `snake_case` for procedures, variables, and fields; `Pascal_Snake_Case` for types; `SCREAMING_SNAKE_CASE` for constants. Preserve foreign API identifiers.
- Follow TigerStyle's most-significant-term-first naming: `begin_frame`, `end_frame`, `tree_model_build`, `table_cache_invalidate`. Group related operations naturally by their subject.
- Use precise names that describe the actual data or operation. Include units when ambiguity matters (`elapsed_ms`, `size_bytes`). Avoid vague names such as `manager`, `handler`, `helper`, `service`, and `data` when a more specific name exists.
- Keep related data and procedures together. Keep the public API small; mark implementation details private. Avoid one-procedure files and layers of forwarding procedures.
- Prefer straight-line control flow with early exits over deep nesting. Keep a coherent operation together; do not split procedures to satisfy arbitrary line-count limits.
- Extract shared logic when it removes a real duplication of behavior or policy. Do not abstract merely because two snippets look similar. A small amount of repetition is preferable to a bad abstraction.
- Keep one authoritative representation of each fact. Derive dependent values from it instead of maintaining synchronized copies.

## 4. No assertions, comments, or agent-authored tests

- Do not add assertions, including debug-only assertions, `#assert`, or assertion wrappers. Do not use `panic` or equivalent termination as a substitute for an assertion.
- Handle invalid arguments, invalid handles, invalid lifecycle transitions, allocation failures, and capacity exhaustion through ordinary runtime control flow. Checks necessary for correctness must work in release builds.
- Return an appropriate error or failure result at the boundary that can handle it. Preserve valid state, release partially acquired resources, and leave the next frame or operation able to recover where possible.
- Define legitimate empty or degenerate inputs as deliberate no-ops when appropriate. Do not silently swallow actual errors, return false success, or clamp invalid input merely to conceal a defect.
- Do not add or rewrite code comments, doc comments, TODOs, banners, or commented-out code. The owner writes comments and documentation. Express intent through names, types, and control flow.
- Do not create, expand, rewrite, or delete tests, probes, fixtures, mocks, or test harnesses unless the owner explicitly requests it. The owner decides what deserves a test. Leave existing test files intact.
- Replace assertions encountered in code being corrected with appropriate runtime handling. Do not perform unrelated repository-wide assertion or comment cleanup unless requested.

## 5. Memory and performance

- Know who owns each allocation, how long it lives, and when it is released. Make ownership clear at allocation and API boundaries.
- Use the context's configured allocator for persistent Sati resources and frame scratch for transient work. Never retain pointers or slices into resettable scratch beyond its lifetime. Do not capture a caller's temporary allocator for long-lived use without an explicit lifetime contract.
- Use contiguous data and linear traversal when useful. Prefer arrays and slices to pointer-heavy structures when the data and access pattern permit. Choose AoS or SoA according to how the data is actually accessed.
- Reuse buffers and capacity. Use bulk allocation and arena reset where appropriate. Do not allocate per widget, row, or glyph on the general-purpose heap when the work can use bounded or reusable storage.
- Do not confuse cheap arena allocations with system heap allocations. Do not replace working arena storage with large permanent arrays without a concrete benefit.
- Avoid redundant copies, repeated shaping, layout, sorting, hashing, and full-data scans in steady-state frames. Keep expensive derived work behind a real change boundary.
- Default behavior must be efficient. Users should not have to discover an optional cache to avoid a performance cliff.
- Use stable IDs and explicit data versions for persistent derived state. Pointer identity alone is not a content revision. Give caches bounded lifetimes and clear invalidation rules; do not retain stale data or unbounded memory.
- Handle overflow, capacity, and allocation failure explicitly. Never publish partial draw data or overwrite live resources after a failed operation.
- Reason about complexity and actual hardware cost. Measure meaningful changes where practical. Do not claim an optimization, benchmark result, or allocation behavior that has not been established.

## 6. Sati architecture

Sati is an immediate-mode UI library. Application values remain application-owned. Sati owns the internal state needed for input, focus, layout, animation, rendering, and efficient reuse.

- Keep the existing scope/deferred pattern, stable element identities, explicit contexts, and keyed animation state where they serve their purpose. Do not introduce retained widget objects or a parallel widget tree.
- Preserve the direction of dependencies: widgets compose layout and interaction primitives; layout supplies geometry; paint expresses visual primitives; the renderer consumes them. Lower layers must not know about widget concepts.
- Paint must know only generic visual operations and element decorations: rectangles, borders, shadows, gradients, images, glyphs, clipping, and overlays. It must never contain scrollbar, slider, button, tree, table, or other widget-specific behavior. A scrollbar is composed from primitives like any other widget.
- Keep pointer capture, focus, keyboard routing, activation, and hit testing in shared interaction code. A control must not need to pretend to be a button to receive input. Reuse existing input machinery rather than building a second input system.
- Separate interaction decisions, style resolution, geometry calculation, and box emission where it simplifies code. Keep calculations independent of the UI context when they do not need it. Do not force every widget through an artificial multi-stage framework.
- Compose configuration structs from supported plain-data groups. Reuse `Sizing`; separate child-layout fields from paint fields. Use `using` only for groups whose fields are genuinely honored. A widget must not accept configuration it unconditionally discards.
- Keep widget-specific layout and geometry in the widget layer. Derive drawing and hit geometry from the same values. Resolve visual defaults and dimensions consistently; do not put mathematical constants into theme settings.
- Keep `changed` tied to actual input-driven value changes. Normalization and repair are not user interaction. Do not overwrite application-owned values unnecessarily.
- Reuse shared item navigation and `Widget_Rows` for list, tree, and table behavior. Virtualization must avoid full-data submission and unnecessary full-data traversal per frame. Keep display/source index mappings explicit.
- Keep tree selection independent of expansion. Use separate hit targets for separate actions. Render simple disclosure/checkmark shapes with existing primitives where practical rather than depending on arbitrary font coverage.
- Keep overlay placement separate from sizing. Previous-frame measurements can guide positioning; they must not overwrite caller-selected `fit`, `grow`, or `percent` sizing.
- Preserve the distinction between capped layout/scroll delta and elapsed animation time. Do not change a documented behavior merely because its implementation differs from another subsystem.
- Keep resource ownership and GPU lifecycle explicit. Headless contexts must not perform unnecessary GPU initialization or modify Vulkan driver environment variables. Preserve batching, clipping, color-space correctness, and recovery behavior when changing paint or rendering.
- Do not maintain obsolete callback APIs, compatibility shims, or duplicate implementations unless the owner explicitly requires compatibility. Migrate affected call sites when changing an API.

## 7. Workflow and verification

- Read the relevant implementation, call sites, and existing contracts before editing. Treat current code as evidence of behavior, not proof that the design is correct.
- Apply the requested changes first. Keep each patch focused and independently buildable. Verify at the end of the patch rather than creating a test-first workflow or repeatedly running broad test suites.
- Prefer compilation, relevant vet checks, and inspection of affected paths. Use existing targeted checks only when relevant; do not run the full test suite or benchmarks by default. Do not add tests to justify a patch.
- Use the repository's build workflow (`./build.nu`); rebuild shaders when GLSL changes. Do not modify generated artifacts or recorded benchmark results unnecessarily.
- Do not change any README, `docs.md`, `contracts.md`, or other owner-maintained documentation unless explicitly asked. Report behavior and contract changes to the owner instead.
- Inspect the Git working tree before editing. Preserve the owner's existing changes. Never discard, overwrite, stash, or reset them without permission.
- Commit the owner's existing source changes as well as the requested work. Keep unrelated owner changes in a separate commit; exclude generated artifacts and unrelated local files. Report any changes left uncommitted.
- Create one local Git commit per completed patch after verification. Stage only files or hunks belonging to that commit. Use concise imperative commit messages. Do not push unless explicitly asked.
- If verification or Git is unavailable, report that limitation. Never claim a successful build, test, benchmark, or commit that did not happen.
- In the final report, state what changed, why, verification actually performed, any remaining defects, and any behavior/API changes. Avoid filler, inflated claims, and lists of trivial edits.

## References

Use these for language semantics and engineering philosophy, not as permission to override the owner's rules:

- Odin language overview: https://odin-lang.org/docs/overview/
- Odin core library: https://pkg.odin-lang.org/
- Handmade Manifesto: https://handmade.network/manifesto
- Handmade Network values: https://handmade.network/values
