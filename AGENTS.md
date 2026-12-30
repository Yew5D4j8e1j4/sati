---
name: anti-slop-engineering
description: Enforces deterministic engineering guardrails, verification-first workflows, and restrained, motivated UI design to eliminate AI-generated code and UI slop. Use when writing code, refactoring architecture, building interfaces, or preparing pull requests.
---

# Anti-Slop Engineering & UI Skill

This skill governs both code architecture and user interface craft. Follow two foundational laws:

1. **The Inverse Trust Pyramid (Code):** Rely on deterministic guardrails (compilers, types, linters, boundaries) first, automated runtime verification second, and prose instructions last.
2. **The Motivated Move (UI):** Every visual element, animation, and string must orient the user, communicate state, or reduce cognitive friction. If a design choice only exists to announce that you knew how to make it, delete it.

## 1. Engineering & Codebase Hygiene

### Treat the Codebase Like a Garden

- Do not replicate existing debt. If you encounter legacy workarounds, deprecated patterns, or anti-patterns, do not copy them into new code.
- Lint first, then clean up. When eliminating an anti-pattern, introduce a deterministic lint rule to block new instances before refactoring existing occurrences.
- Encode boundaries in structure. Keep execution contexts and domains separated into explicit top-level directories (e.g., `server/` vs. `client/`, `electron-main/` vs. `electron-renderer/`). Never introduce cross-boundary imports.

### Deterministic Guardrails Over Prose

- Turn corrections into checks. Whenever a mistake is caught in review, encode the fix into types, API design, or a custom lint rule with a root-cause error message explaining why the pattern is banned and what architectural fix to apply.
- Avoid nuance-heavy raw APIs in product code. Prefer vetted internal framework wrappers over error-prone raw primitives (e.g., do not use raw React `useEffect` in product code when a framework abstraction exists).
- Ban comments as escape hatches. Do not write comments to justify hacky workarounds (such as ad-hoc `setTimeout`, `requestAnimationFrame`, or `requestIdleCallback` timers). Fix the underlying state or lifecycle issue instead.

## 2. Verification-First Workflow

- Allocate the majority of your effort and token budget (~70%+) to verifying behavior rather than just generating code.
- Verify at runtime. Execute the real application and inspect it via debugging interfaces (e.g., Chrome DevTools Protocol, browser drivers) rather than guessing from static code.
- Use feature maps and custom CLIs. Consult the project's user-facing feature map to locate UI elements accurately, and use reusable verification CLIs/drivers to test flows reliably.
- Verify state and edge cases. For complex UI or distributed flows, use property-based UI tests, state machine visualizations (state charts), and formal checks where configured.
- Deliver verification artifacts. Attach proof of correctness—screenshots, screen recordings, state charts, or trace outputs—to every PR so human reviewers inspect outcomes rather than raw diffs.

## 3. UI/UX Craft: Banned Smells & Fixes

Before writing or modifying any UI component, enforce these rules:

### 1. No Monospace "Eyebrows" or Tactical Furniture

- **Avoid:** Uppercase, tracked-out monospace labels above headings or cards (`01 // SYSTEM STATUS: OPTIMAL`, `// 02 — CONFIGURATION MODULE`).
- **Instead:** Let a clear heading (Project Settings) stand on its own. Reserve monospace strictly for genuine terminal output, code, or serial numbers.

### 2. No Context Leakage

- **Avoid:** Exposing implementation details, build tools, prompt constraints, database field names, or server internals in user-facing copy (e.g., "100% Client-Side WebAssembly Processing", "Your upload is in the queue", "Save 3 contacts as known people").
- **Instead:** Write strictly from the user's perspective and task.

### 3. No Pulsing Badges or Fake Telemetry

- **Avoid:** Pulsing green/blue dots or static status pills (ACTIVE, LIVE, SYNCED, VERIFIED, SYSTEM READY) on normal, perpetual states.
- **Instead:** Only display badges for exceptional or in-flight states (DISCONNECTED, ERROR, SYNCING (3 items left)). Never animate a badge unless it represents active background work.

### 4. No Generic Purple / Aurora Monoculture

- **Avoid:** Unprovoked `#6366f1` / `#8b5cf6` indigo/violet buttons, 135° diagonal gradients, and blurry background "aurora" orbs.
- **Instead:** Use high-contrast neutrals with a single deliberate accent color. Prefer flat, solid colors over gradients.

### 5. No "Fingernail" Cards or Card Inception

- **Avoid:** Curved notches/pill tabs sticking out of cards, nested cards inside cards, or wrapping every element in `border rounded-xl p-4 shadow-sm` inside a rigid equal-column grid.
- **Instead:** Structure hierarchy with whitespace, typographic scale, divider rules, and asymmetric layouts that prioritize the primary workspace.

### 6. No Emoji Decoration

- **Avoid:** Prefixing headers, navigation links, buttons, or bullets with emojis (🚀, ✨, 💡, 🔥).
- **Instead:** Ban emojis in UI controls and headings. Use a single, consistent icon set (e.g., Lucide, Phosphor, Heroicons) only when the icon adds functional clarity.

### 7. No Performative Marketing Copy ("Study-Group Slop")

- **Avoid:** Startup buzzwords (Elevate, Supercharge, Unleash, Streamline, Empower, Unlock, Transform, Seamless, Intuitive), empty formulas ("It's not just a dashboard — it's your command center"), login-screen slogans, or redundant hints that repeat a button's label.
- **Instead:** Write literal, humble, functional copy:
  - Bad: "Supercharge your team's velocity with next-generation issue tracking."
  - Good: "Assign bugs, track progress, and ship updates."
  - Bad: [Add a reference] + "Add a reference to something whose value you know..."
  - Good: [Add a known value] (no explanatory sentence).

### 8. No Second-Order "Tasteful AI" Clichés

- **Avoid:** Defaulting to warm oatmeal/cream backgrounds (`#FBF9F5`), editorial serifs (Fraunces, Playfair) paired with JetBrains Mono, terracotta/sage accents, and decorative `//` slashes.
- **Instead:** Match the visual language to the actual medium and problem domain.

## 4. Pre-PR Audit Checklist

Run this audit before marking any task complete:

### Code & Verification

- [ ] All type checks, strict compiler flags, and lint rules pass without suppressions or escape-hatch comments.
- [ ] No cross-boundary imports or banned raw APIs were introduced.
- [ ] Any recurring mistake encountered during this task was encoded into a deterministic check or lint rule.
- [ ] Runtime verification passed and artifacts (screenshots, videos, or state charts) are attached.

### UI & Copy (The Filmmaker's Rulebook)

- [ ] Motivation: Every animation, gradient, and border communicates state or hierarchy.
- [ ] Eyebrows: Zero decorative monospace tags or numbered prefixes above headers.
- [ ] Telemetry: Badges appear only for dynamic, critical, or non-default states.
- [ ] Leakage: Zero mentions of tech stack, architecture, or prompt instructions in UI copy.
- [ ] Copy Voice: Direct, literal nouns and verbs; zero hype buzzwords or redundant button hints.
- [ ] Containers: Layout relies on whitespace and type contrast rather than nested bordered cards.
- [ ] Iconography: Zero emojis in controls or headings; consistent functional icons only.

## 5. Sati Project Rules: Qt/KDE Parity & Zero-Assumption Investigation

0. **Verify Odin Idioms Against Local Docs (Never Assume C++ Habits):** Always consult `/home/mom/Projects/sati/docs/odin_idioms.md` and the local Odin compiler docs (`/home/mom/Projects/lib/Odin/odin-docs.md`) before writing Odin code. Never cast untyped constants unnecessarily (`f32(0.0)` → `0`, `u32(1)` → `1`), never write redundant `rawptr(&x)` or `= 0` zero-initializations, use implicit enum selectors, use `or_else`/`or_return`, and pass large structs by pointer on hot paths.
1. **Stay Strictly IMGUI:** Sati is an immediate-mode GUI library. Match Qt 6 / KDE Breeze / KF6 aesthetics and interaction behaviors strictly within Sati's IMGUI model (`src/`). Never build a parallel retained-mode widget tree or framework.
2. **Never Prioritize Backwards Compatibility:** This is an unfinished project. Never hold back a cleaner API, struct change, signature change, or architectural fix for backwards compatibility — change whatever is needed cleanly across the codebase.
3. **Never Assume, Never Skip, Go Deep (Read Every Line & Verify Everything):**
   - **Zero assumptions, ever:** Never assume any information — not API behavior, not OS/COM/protocol semantics, not struct/vtable layouts, not how a caller invokes a subsystem, and never assume a feature works because it compiles. Verify every single claim empirically against the actual source code, SDK headers, compiler, and live runtime execution.
   - **Read every line, not a few lines:** Do **not** read a handful of lines of a file, think you "get the idea", and guess or extrapolate the rest of the implementation. Read the actual reference source code **in full, line-by-line** in `qtbase`, `breeze`, and `kwidgetsaddons` (`/home/mommy/Projects/lib/...` on Linux, `C:\Users\mnmyp\Documents\lib\...` on Windows) and Sati's own `src/` and `examples/` before designing or writing code.
   - **Never skip over anything:** Do not skip edge cases, error codes, cleanup/teardown paths, secondary windows/dialogs, or interactive runtime paths. Test every implemented user flow end-to-end (including clicking every button/dialog/popup and dragging real window borders mid-drag), not just a static first frame.
   - Map every interaction path (mouse press/drag/release/double-click/wheel/right-click context menu, keyboard navigation/shortcuts/mnemonics, focus-in/out, hover/pressed/disabled/read-only/inactive-window states, timers/repeats/animations, validation/formatting/locale rules, and Breeze metrics/colors/borders).
   - If Sati lacks an underlying primitive needed for real parity (such as `Locale`, `captures_wheel`, or undo clearing), **build the primitive** rather than rationalizing the gap away.
4. **One Widget at a Time, Completely Verified:**
   - Finish one widget (or tightly coupled pair) completely — implementation, exhaustive deterministic unit tests in `src/test.odin` covering every interaction and edge case with zero memory leaks, and runtime/visual verification in `examples/kde_showcase` — before moving to the next widget.
   - Never claim parity or completion without disclosing every remaining difference. Distinguish implemented and runtime-verified behavior, compile-only targets, untested behavior, and capabilities the current compositor or OS does not provide. A passing showcase scenario is evidence for that scenario only.
5. **Evidence-Driven Performance & Root-Cause Investigation (Never Guess, Account for Every Microsecond):**
   - **Test the exact failing scene on the real compositor:** Never extrapolate from easy pages or offscreen harnesses. Drive the exact failing interaction (including fast pointer sweeps) through the real compositor (virtual pointer + KWin `wp_presentation` feedback) and measure user-perceived position error, presented updates, and every internal pipeline stage side-by-side against Qt.
   - **Enforce conservation of time (zero blind spots):** If a stage measures `3,100 µs` while your sub-timers sum to `526 µs`, **stop immediately** — there is a `2,574 µs` unmeasured cost (e.g., a `continue` branch skipped by profiling, an offscreen allocation, or a hidden helper). Never guess or blame the wrong layer (like the rasterizer vs Sati's command bounds/scheduling); bisect the exact interval until 100% of the time is accounted for down to the offending line.
   - **Re-measure after every hypothesis and fix:** If a fix does not move the target metric as predicted, inspect why (e.g., a downstream helper like `command_pixel_bounds` still returning full-window bounds) rather than assuming it worked. Never declare a performance issue solved without before/after runtime numbers on the exact failing scenario.
   - **Check build flags and stale binaries:** Always use `-o:speed` when comparing performance against release Qt (`-O2`), keep `-o:none` strictly as a diagnostic, and verify no stale unoptimized binary is being run.
6. **Zero Arbitrary Waits, Delays, or Polling Loops (Event-Driven Only):**
   - Never introduce arbitrary `sleep` durations, retry delays, or fallback polling timers (e.g., 2 ms retry loops, 250 ms fallback polls, or `poll(..., 500)` loops) when an OS or protocol signal exists.
   - Wait directly on real readiness/event signals (`poll()` on Wayland display FD, D-Bus socket FD, and wakeup/close pipes; `wl_buffer.release`; D-Bus `SettingChanged` / `Request.Response` signals).
   - Always check Qt/Wayland/KWin/Mesa reference source code to confirm what real signal wakes each operation rather than guessing a timeout.
7. **Native Platform First (Simplicity Is King):**
   - Do not reintroduce SDL or heavy wrapper libraries. Talk directly to the native platform protocols and system libraries (`libwayland-client`, `libxkbcommon`, `libfreetype`, `libharfbuzz`, `libdbus-1`) using Qt 6's actual protocol usage as reference without `QObject`/`QDBus` overhead.
8. **Keep native behavior behind the platform contract:**
   - Put native protocol negotiation, platform-owned shortcuts and grabs, payload decoding, and resource cleanup in the backend. Shared input dispatch and widgets consume normalized events and use backend capabilities or operations; do not add OS branches or native payload types to shared event routing.
   - For external drops, enforce the destination's acceptance policy, validate the transferred data, and deliver normalized file/text events before acknowledging success. Test successful and rejected transfers against a separate native client, including cancellation and teardown.
   - Build fresh showcase executables in `examples/kde_showcase/`: `kde-showcase_cpu`, `kde-showcase_igpu`, and `kde-showcase_dgpu` (append `.exe` on Windows). Compile each with the matching `-define:SATI_SHOWCASE_GPU=cpu|igpu|dgpu`. For CPU-only verification, run only the freshly built CPU executable and report the other two as compile-only. Use an empty workspace on the running compositor for desktop replay.

## 6. Porting External Apps & 1:1 UI/UX Parity in Sati

When building or porting an existing application's UI into Sati (from Web/CSS/React, Qt, Flutter, etc.), follow this mandatory protocol so nothing is approximated, invented, or silently lost.

### What MUST Be Done (Before Writing GUI Code)

1. **Read Every UI, Style, Widget, and Controller File Line-by-Line:**
   - Read every layout shell, page, component, stylesheet, theme file, custom widget, and input/state controller in full before writing a single line of Sati GUI code.
   - Never assume what a widget does from its name (e.g., `OptionList`, `CheckBox`, `TabList`, `Zoomer`, `Popup`, `Tour`, `Explainer` each have exact visual geometry, icons, focus rules, and keyboard/mouse state machines that differ from generic defaults).
2. **Produce Two Zero-Interpretation Specs Before Coding:**
   - **Visual Spec:**
     - Compute exact final sRGB hex values programmatically from preprocessor rules (LESS/Sass `darken`, `lighten`, `mix`, CSS variable overrides, and mixin order). Never eyeball colors.
     - Record exact responsive root sizing (`rem`/`em`/media-query breakpoints), font families, font fallbacks (e.g., symbol/whitespace fonts), line heights, paddings, gaps, borders, outlines, shadows, radii, and SVG/canvas viewBox coordinates and formulas.
   - **Behavior & Interaction Spec:**
     - Map every keyboard shortcut, focus/blur/window-visibility handler, idle timeout, hover/leave grace timer (e.g., 300ms enter/leave popups), drag/wheel/zoom gesture, animation curve/duration, toast/alert trigger, modal/dialog/popover dismissal rule, draft-vs-commit form flow, and every widget's exact keyboard/pointer interaction.
3. **Map Source-to-Sati Engine Differences Upfront:**
   - **Color space:** `sati.RGBA` is **plain sRGB** (blended in sRGB `ARGB32_Premultiplied`, matching Qt `QPainter`, CSS, GTK, Dear ImGui, and egui). Pass sRGB values directly via `sati.RGBA{...}`, `sati.rgba8(r, g, b, a)`, or `sati.color_hex(0xRRGGBB, a)`.
   - **Box model & borders:** Sati borders take **zero layout space** and paint inside `bounds` (`inset = 0`) before children. Add `border.width` to `padding` on bordered containers so children do not overlap borders. Use negative `inset = -w` for CSS `outline`.
   - **Layout primitives:** Sati supports `flex_wrap`, 2D `grid_columns` / `grid_tracks`, `Axis_Alignment.Baseline`, `sticky_top`, `intrinsic_min`/`intrinsic_max`, `available_constraints`, `Transform_2D`/`Transform_3D` (`translate`/`scale`/`rotate`/`skew`/`rotate_x`/`rotate_y`/`perspective`), and `shrink` (`min-size: 0`), but has no CSS `margin` (translate with `child_gap`/padding/spacers). Remember `Grow` uses water-filling (`size / weight`), not additive `flex-grow`, and `Percent` is relative to `inner - gaps` and returns `0` during bottom-up measure. Layout-only `box` wrappers automatically skip paint via `.Non_Visual`.
   - **Typography:** Set `Text_Config.unscaled_text = true` when applying exact CSS `rem` pixel sizes so system `font_scale` does not double-scale. Attach symbol/fallback fonts via `sati.add_font_fallback`.
   - **Scoping & frame lifecycle:**
     - Inside `if sati.box(..., id)`, call `sati.interact()` with **no `id`** to target the open box itself (passing `id` again searches for a nested child).
     - Never call `free_all(context.temp_allocator)` inside `build_ui` — `sati.run()` manages per-frame temp arena scope automatically.
     - Set `opts.fps = .OnDemand` or `.LowLatency` (not `.Adaptive`) to avoid spinning CPU while idle, and re-arm `schedule_frame_in` whenever woken early (it resets every frame).
     - Floating layers (`Floating_Config`) sort by global `z_index`; `anchor = .Element` requires the target element to be declared before the floating box.
   - **GPU vs CPU parity:** `shape_group`, `Transform_2D`/`3D`, `sweep_gradient`/`radial_gradient`, `blend_mode`, `color_filter`, `mask_gradient`, `clip_path`, and `backdrop_blur` all have 1:1 GPU + CPU parity (custom `Runtime_Shader` supports an optional `cpu_fallback` proc). Offset axis-aligned 1px `draw_line` strokes by `+0.5` logical px at `1x` scale.
4. **Verify Sati Docs Against `src/` & Extend Sati Cleanly When Needed:**
   - Always check Sati's `docs/api/` (and `src/` when in doubt) rather than guessing signatures or behavior.
   - If Sati lacks a genuine engine primitive needed for 1:1 parity (e.g., raw key events with scancodes/timestamps, lock modifier flags, RTL shaping, in-memory RGBA image upload, or canvas helpers), add it cleanly to Sati and test it first instead of hacking around it in the app.

### What MUST NOT Be Done

- **Never invent a "simplified" or "inspired-by" UI** when 1:1 fidelity is requested (e.g., moving a right sidebar to the left, replacing dropdowns with cycle buttons, inventing manual Save/Restore buttons not present in the source, or substituting custom icons/layouts).
- **Never skip reading secondary pages, widgets, or state controllers** because you assume you know how they work from their filenames.
- **Never guess preprocessor color math, font sizes, or SVG formulas** from screenshots when the exact source code is available.
- **Never leave ambiguity in specs or hide gaps:** explicitly list every unavoidable platform/renderer difference and every unported interaction rather than claiming 1:1 parity prematurely.

### How to Execute (Step-by-Step)

1. Audit and read 100% of upstream UI/UX source files directly (layouts, themes, widgets, pages, controllers, assets).
2. Write the Visual Spec and Behavior/Interaction Spec with exact computed values and zero room for interpretation.
3. Audit Sati's capabilities against the specs; add any missing engine primitives to Sati with unit tests and commit them.
4. Implement the Sati UI component-by-component strictly following the specs (exact themes, exact layout shell, exact widgets, exact interactive state machines).
5. Compile with strict flags (`-vet -strict-style -vet-tabs -disallow-do -warnings-as-errors`), run the real binary, and verify both visually and interactively against every flow in the Behavior Spec.

