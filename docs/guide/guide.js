// Pillar 1: General Guide (concise, source-verified, all multi-way & multi-output cases with examples)
(function () {
  const G = window.SATI_DOCS.guide;

  G.push({
    id: "overview",
    title: "Quick Start & Architecture",
    summary: "What Sati actually is, how a frame executes, and the exact build & test commands for Linux, Windows, and Android.",
    keywords: "quickstart install build odin wayland win32 android vulkan cpu zero sdl",
    render(R) {
      return `
        <h2>What Sati Is</h2>
        <p>Sati is a zero-SDL, immediate-mode GUI library for Odin. Your application keeps all state in normal Odin structs and declares the interface each frame. Sati owns a standalone 2-pass layout engine (<code>src/layout/layout.odin</code>), native platform backends (<strong>Wayland</strong> on Linux, <strong>Win32 + DirectComposition</strong> on Windows, and <strong>JNI + Choreographer</strong> on Android), HarfBuzz/FreeType &amp; DirectWrite typography, a Qt-ported SVG engine, and two full renderers: a <strong>Vulkan compute tile renderer</strong> (defaulting to integrated GPU) and a <strong>CPU dirty-tile rasterizer</strong> fallback.</p>

        <div class="callout tip">
          <div class="callout-title">Zero-SDL Architecture</div>
          <p>Sati does <strong>not</strong> use SDL3, SDL_GPU, or SDL3_ttf. Windowing, input, IME, clipboards, drag-and-drop, portals, and presentation talk directly to native OS protocols (<code>libwayland-client</code>, D-Bus, Win32/DirectComposition, Android JNI) and Vulkan.</p>
        </div>

        <h2>Minimal Application</h2>
        ${R.renderCodeBlock(`package main

import "core:fmt"
import sati "sati:."

App :: struct {
\tcount: int,
\tname:  [dynamic]u8,
}

g_app: App

draw_ui :: proc(ctx: ^sati.Context) {
\tif sati.box({
\t\twidth            = sati.grow(),
\t\theight           = sati.grow(),
\t\tlayout_direction = .TopToBottom,
\t\tpadding          = sati.insets(24),
\t\tchild_gap        = 12,
\t\tcolor            = sati.RGBA{0.12, 0.13, 0.16, 1},
\t}, "root", ctx) {
\t\tsati.text(fmt.tprintf("Clicked %d times", g_app.count), {font_size = 20}, ctx)
\t\tif sati.button("Increment", id = "inc", ctx = ctx) {
\t\t\tg_app.count += 1
\t\t}
\t\tres := sati.text_input(&g_app.name, id = "name", ctx = ctx)
\t\tif res.submitted {
\t\t\tfmt.println("Submitted:", string(g_app.name[:]))
\t\t}
\t}
}

main :: proc() {
\tdefer delete(g_app.name)
\topts := sati.DEFAULT_WINDOW
\topts.app_id = "org.example.hello"
\topts.fps = .LowLatency // event-driven idle (0% CPU), instant drag response
\tif err := sati.init("Hello Sati", 900, 600, opts, draw_ui); err != .None {
\t\tfmt.eprintln("init failed:", err)
\t\treturn
\t}
\tdefer sati.deinit()
\tsati.run()
}`, "odin", "Minimal Sati app (src/main.odin)")}

        <h2>Build &amp; Test Commands (All Targets)</h2>
        ${R.renderCaseTabs([
          {
            label: "Linux (Wayland + Vulkan/CPU)",
            note: "Compiles against your app using <code>-collection:sati=...</code>. Requires Vulkan loader / Wayland / FreeType / HarfBuzz / xkbcommon at runtime.",
            lang: "bash",
            code: `# Build your app importing sati
odin build src -collection:sati=/path/to/sati/src -linker:lld -o:speed -out:myapp

# Run Sati's own test suites (zero leaks verified by Odin tracking allocator)
odin test src/layout -linker:lld
odin test src/platform -linker:lld
odin test src/renderer -linker:lld
odin test src -linker:lld

# Run the KDE Breeze widget showcase
odin run examples/kde_showcase -linker:lld`
          },
          {
            label: "Android (arm64-v8a / x86_64 .so)",
            note: "Uses Odin's native <code>-subtarget:android</code> with static <code>libharfbuzz.a</code> + <code>libfreetype.a</code> and Sati's Java bridge (<code>src/android_bridge/java/org/sati/*.java</code>).",
            lang: "bash",
            code: `# Compile shared library loaded by SatiActivity
ODIN_ANDROID_NDK="$NDK" odin build examples/kde_showcase \\
  -target:linux_arm64 -subtarget:android -build-mode:shared -no-entry-point -o:speed \\
  -extra-linker-flags:"-L$DEPS/arm64-v8a -lharfbuzz -lfreetype -lz" \\
  -out:apk/lib/arm64-v8a/libkde_showcase.so

# Compile Java bridge + dex
javac --release 17 -classpath "$ANDROID_JAR" -d build/classes src/android_bridge/java/org/sati/*.java
d8 --min-api 29 --lib "$ANDROID_JAR" --output build/dex build/classes/org/sati/*.class`
          },
          {
            label: "Windows (Win32 + DComp + DirectWrite)",
            note: "Native Win32 + DirectComposition Vulkan presenter + DirectWrite shaping with zero external DLLs.",
            lang: "bash",
            code: `odin build src -collection:sati=C:/path/to/sati/src -o:speed -out:myapp.exe
odin test src`
          },
          {
            label: "Recompile Vulkan GLSL Shaders",
            note: "Only needed if you edit <code>src/renderer/shaders/*.comp</code>. Uses <code>glslc</code> to regenerate embedded <code>.spv</code> binaries.",
            lang: "bash",
            code: `nu shaders.nu
# Or individually:
glslc -O src/renderer/shaders/backdrop_blur.comp -o src/renderer/shaders/backdrop_blur.comp.spv`
          }
        ])}
      `;
    }
  });

  G.push({
    id: "boxes-and-ids",
    title: "Boxes, Scoping, Sizing & IDs",
    summary: "All 3 ways to declare containers/controls, all 4 sizing modes, all 5 ID forms, and exact rules for floating, clipping, and scrolling.",
    keywords: "box rich_box open_box close_box configure_box deferred_in_out id element_key fixed fit grow percent floating scroll transform_2d",
    render(R) {
      return `
        <h2>Ways to Declare a Box (All Cases)</h2>
        <p>Sati gives you lean <code>box</code>, full-featured <code>rich_box</code> (with <code>floating</code>, <code>opacity</code>, <code>blur</code>, <code>transform: Transform_2D</code>, <code>flex_wrap</code>, <code>grid_columns</code>), and manual <code>open_box</code> + <code>configure_box</code>. Never write <code>_ = sati.box(...)</code> without <code>{}</code> — deferred closing runs at the end of the enclosing block!</p>

        <table class="doc-table">
          <thead><tr><th>API</th><th>Closing Mechanism</th><th>Input Timing</th><th>When to Use</th></tr></thead>
          <tbody>
            <tr><td><code>sati.box(cfg, id)</code> / <code>sati.rich_box(cfg, id)</code></td><td>Automatic <code>@(deferred_in_out)</code> at end of <code>if</code> block</td><td>Configures geometry <em>before</em> body runs</td><td>Default for 95% of layout boxes, cards, toolbars, and transformed/floating layers.</td></tr>
            <tr><td><code>sati.open_box(cfg, id)</code> + <code>sati.close_box()</code></td><td>Manual LIFO (pair with <code>defer sati.close_box()</code>)</td><td>Configures geometry <em>before</em> body runs</td><td>Early-return helpers, custom begin/end wrapper procs, or avoiding deep nesting.</td></tr>
            <tr><td><code>sati.open_box({}, id)</code> + <code>sati.interact({}, icfg)</code> + <code>sati.configure_box(cfg)</code></td><td>Manual LIFO (<code>if opened { defer close_box() }</code>)</td><td><strong>Reads input BEFORE configuring box</strong></td><td><strong>Required for 0-frame drag latency</strong> (sliders, splitters, movable tabs, draggable overlays).</td></tr>
          </tbody>
        </table>

        ${R.renderCaseTabs([
          {
            label: "Case 1: sati.box() (Lexical)",
            note: "<code>@(deferred_in_out = box_end)</code> automatically calls <code>close_box()</code> when the <code>if</code> body exits. Never call <code>close_box()</code> manually after <code>sati.box()</code>.",
            code: `if sati.box({
\twidth            = sati.grow(),
\theight           = sati.fit(),
\tlayout_direction = .LeftToRight,
\tchild_gap        = 8,
\tpadding          = sati.insets(12),
}, "toolbar") {
\tsati.button("Save", id = "save")
\tsati.button("Export", id = "export")
} // close_box() runs automatically here`
          },
          {
            label: "Case 2: open_box + defer close_box",
            note: "Ideal for reusable section procedures with early returns. If <code>open_box</code> returns <code>false</code>, do <strong>not</strong> call <code>close_box()</code>.",
            code: `draw_panel :: proc(title: string, ctx: ^sati.Context) {
\tif !sati.open_box({width = sati.grow(), padding = sati.insets(16)}, title, ctx) {
\t\treturn
\t}
\tdefer sati.close_box(ctx)

\tsati.text(title, {font_size = 18}, ctx)
\tif !has_data() { return } // defer safely closes the box
\tdraw_rows(ctx)
}`
          },
          {
            label: "Case 3: drag_position / get_response Before box (Recommended 0-Frame Drag)",
            note: "Because <code>resolve_element_id</code> resolves <code>\"card\"</code> against last frame's tree, you can read input <strong>before</strong> opening a normal lexical <code>rich_box</code> — no <code>open_box</code>, <code>defer close_box</code>, or <code>configure_box</code> needed! Both <code>drag_position(&amp;pos, id)</code> and pre-open <code>get_response(id)</code> automatically settle <code>captured_move_followup</code> so move-only frames queue 0 extra buffers.",
            code: `// Option A: 1-line drag_position helper (tracks grab offset + optional min/max clamp)
resp := sati.drag_position(&card.pos, "card", [2]f32{0, 0}, [2]f32{600, 400})

// Option B: manual get_response("card") before rich_box (full custom drag math)
// resp := sati.get_response("card")
// if resp.pressed && resp.captured { card.grab = card.pos - resp.press_origin }
// if resp.dragging                 { card.pos = resp.pointer_position + card.grab }

if sati.rich_box({
\twidth    = sati.fixed(320),
\theight   = sati.fixed(180),
\tfloating = {anchor = .Parent, offset = card.pos},
}, "card") {
\t// pointer_only: skips Tab focus; captures_touch_drag: claims finger drag over parent scroll
\tsati.interact({}, {pointer_only = true, captures_touch_drag = true})
\tsati.text("Glued to cursor!")
}`
          },
          {
            label: "Case 4: open_box + interact + configure_box (Manual 0-Frame Drag)",
            note: "Alternative manual pattern when you want everything inside one block or need to configure a box after reading <code>interact({})</code>. Always check <code>resp.dragging</code> / <code>resp.captured</code> (never <code>resp.held</code>, which requires hover), use <code>opts.fps = .LowLatency</code>, and do <strong>not</strong> call <code>request_frame()</code> on pointer moves.",
            code: `if sati.open_box({}, "draggable_card") {
\tdefer sati.close_box()
\tresp := sati.interact({}, {
\t\tpointer_only        = true,
\t\tcaptures_touch_drag = true,
\t})

\tif resp.pressed && resp.captured {
\t\tcard.grab = {card.x - resp.press_origin.x, card.y - resp.press_origin.y}
\t}
\tif resp.dragging {
\t\tcard.x = resp.pointer_position.x + card.grab.x
\t\tcard.y = resp.pointer_position.y + card.grab.y
\t}

\t// Configure box AFTER updating card.x/y -> zero frame lag!
\t// Do NOT call request_frame() here: Sati settles move-only frames with 0 queued buffers.
\tif sati.configure_box({
\t\twidth    = sati.fixed(320),
\t\theight   = sati.fixed(180),
\t\tfloating = {anchor = .Parent, offset = {card.x, card.y}},
\t}) {
\t\tsati.text("Glued to cursor!")
\t}
}`
          },
          {
            label: "Case 5: Fast In-Window drag_source + drag_preview",
            note: "For list/item drag-and-drop, pass <code>{opacity = 1.0}</code> to <code>drag_preview</code> to skip the offscreen alpha-blend pass on every move, render the source item as a muted ghost placeholder, and let Sati's <code>captured_move_followup</code> keep the pipeline at 0 queued frames.",
            code: `if active, _, _ := sati.is_dragging(MY_DRAG, ctx); active {
\t// opacity = 1.0 avoids an offscreen layer pass per move; Sati settles move frames automatically.
\tif sati.drag_preview({opacity = 1.0}, "my-drag-preview", ctx) {
\t\tdraw_item_tile(dragged_item, interactive = false, ctx = ctx)
\t}
}`
          }
        ])}

        <h2>All 4 <code>Axis_Sizing</code> Modes</h2>
        <p>Every box has independent horizontal (<code>width</code>) and vertical (<code>height</code>) <code>Axis_Sizing</code>. Zero-initialized <code>Box_Config{}</code> defaults both axes to <code>fit()</code>.</p>
        ${R.renderCaseTabs([
          {
            label: "fixed(size)",
            note: "Exact logical pixel size regardless of children or parent space.",
            code: `sati.Box_Config{
\twidth  = sati.fixed(240),
\theight = sati.fixed(36),
}`
          },
          {
            label: "fit(min, max)",
            note: "Shrink-wraps content (children + padding + gaps). Optional <code>min</code>/<code>max</code> bounds clamp the measured size (<code>0</code> means unbounded).",
            code: `sati.Box_Config{
\twidth  = sati.fit(min = 120, max = 480),
\theight = sati.fit(),
}`
          },
          {
            label: "grow(min, max, weight)",
            note: "Expands to share remaining parent space along the layout axis (or fills the cross axis). Use <code>weight</code> for proportional splits (e.g. 1:2).",
            code: `// 1/3 left pane + 2/3 right pane
if sati.box({width = sati.grow(), layout_direction = .LeftToRight}) {
\tif sati.box({width = sati.grow(min = 180, weight = 1)}) { /* 1/3 */ }
\tif sati.box({width = sati.grow(min = 320, weight = 2)}) { /* 2/3 */ }
}`
          },
          {
            label: "percent(fraction)",
            note: "Fraction of parent inner size in <code>[0.0, 1.0]</code>. Exceeding <code>1.0</code> triggers a layout validation error and rejects the frame.",
            code: `sati.Box_Config{
\twidth  = sati.percent(0.5),  // 50% of parent inner width
\theight = sati.percent(0.25), // 25% of parent inner height
}`
          }
        ])}

        <h2>All 5 <code>ID</code> Forms &amp; Declaration vs Query Rules</h2>
        <p><code>ID :: union {string, Element_Key, Scoped_Element_Key, Element_ID}</code>. Every ID is hashed relative to its parent element unless you pass an already-resolved <code>Element_ID</code> or a <code>Scoped_Element_Key</code>.</p>
        <div class="callout warn">
          <div class="callout-title">Crucial Difference: Passing <code>{}</code> / <code>nil</code></div>
          <p>On a <strong>declaration</strong> (<code>box</code>, <code>button</code>, <code>open_control</code>), passing <code>{}</code> generates an automatic parent-scoped sibling index slot. On a <strong>query</strong> (<code>interact</code>, <code>get_response</code>, <code>get_element_id</code>, <code>previous_bounds</code>, <code>get_scroll_info</code>), passing <code>{}</code> targets the <em>currently open box</em>.</p>
        </div>
        ${R.renderCaseTabs([
          {
            label: "1. Auto-slot ({} / nil)",
            note: "Fine for non-interactive static containers or fixed sibling order. Avoid for dynamic lists where items can insert/reorder.",
            code: `if sati.box({padding = sati.insets(8)}) {
\t// Inside a box, querying with {} refers to THIS open box:
\tmy_id := sati.get_element_id({})
\tbounds, ok := sati.previous_bounds({})
}`
          },
          {
            label: "2. String (\"name\")",
            note: "Scoped to the current parent element. Two children with the same string under the SAME parent cause a duplicate-ID layout error.",
            code: `sati.button("Save", id = "save_btn")
sati.button("Cancel", id = "cancel_btn")`
          },
          {
            label: "3. Indexed Element_Key",
            note: "Required inside loops! Use <code>sati.id(\"row\", u64(i))</code> or stable item IDs so focus, hover, and animations survive reordering.",
            code: `for item in items {
\tif sati.box({height = sati.fixed(32)}, sati.id("item", item.stable_id)) {
\t\tsati.text(item.title)
\t}
}`
          },
          {
            label: "4. Scoped_Element_Key / child_id()",
            note: "References a child of a specific known parent from outside that parent's lexical scope (e.g., focusing a compound widget's inner <code>\"edit\"</code> box or anchoring a popover).",
            code: `field_id := sati.child_id(search_box_id, "edit")
sati.set_focus(field_id, visible = true)`
          },
          {
            label: "5. Resolved Element_ID",
            note: "Pre-hashed 64-bit handle returned by <code>get_element_id()</code> or <code>open_control()</code>. O(1) direct lookup with no re-hashing.",
            code: `elem, resp, ok := sati.open_control("slider")
if ok {
\tdefer sati.close_box()
\tbounds, has_b := sati.previous_bounds(elem)
}`
          }
        ])}
      `;
    }
  });

  G.push({
    id: "windows-and-pacing",
    title: "Windows, GPU & Frame Pacing",
    summary: "All GPU_Preference modes, all Frame_Rate modes, Window_Flags, multi-window dialogs, and deterministic headless testing.",
    keywords: "init init_headless Window_Options GPU_Preference Integrated Discrete CPU Frame_Mode OnDemand LowLatency Adaptive Vsync Uncapped multi-window",
    render(R) {
      return `
        <h2>All <code>GPU_Preference</code> Modes &amp; Automatic Fallback</h2>
        <p>Sati defaults to <code>.Integrated</code> so hybrid laptops (e.g., AMD/Intel iGPU + NVIDIA dGPU) get full Vulkan GPU acceleration without waking the discrete GPU. If Vulkan or DMA-BUF/DComp presentation cannot initialize, Sati transparently falls back to its CPU tile rasterizer.</p>
        ${R.renderCaseTabs([
          {
            label: ".Integrated (Default)",
            note: "Prefers integrated GPU (score 100), falls back to discrete GPU (50), then CPU. Best battery + smooth Vulkan shaders/blurs.",
            code: `opts := sati.DEFAULT_WINDOW // gpu = .Integrated by default
sati.init("My App", 1280, 720, opts, draw_ui)`
          },
          {
            label: ".Discrete",
            note: "Prefers discrete GPU (score 100), falls back to integrated GPU (50), then CPU. Use for GPU-heavy workloads.",
            code: `opts := sati.DEFAULT_WINDOW
opts.gpu = .Discrete
sati.init("GPU Bench", 1920, 1080, opts, draw_ui)`
          },
          {
            label: ".Default",
            note: "Prefers integrated GPU (90) over discrete GPU (80) to avoid unnecessary dGPU wake-ups, with automatic fallback to CPU.",
            code: `opts := sati.DEFAULT_WINDOW
opts.gpu = .Default`
          },
          {
            label: ".CPU",
            note: "Skips Vulkan completely and uses Sati's dirty-tile CPU rasterizer over native Wayland SHM / Win32 DIB / Android surface.",
            code: `opts := sati.DEFAULT_WINDOW
opts.gpu = .CPU
// Can also switch live at runtime:
sati.set_gpu_preference(.CPU)`
          }
        ])}

        <h2>All <code>Frame_Rate</code> Modes</h2>
        <p><code>Frame_Rate :: union {f32, Frame_Mode}</code>. Pick the mode that fits your app's interaction profile:</p>
        <table class="doc-table">
          <thead><tr><th>Mode</th><th>Idle CPU</th><th>Input/Drag Latency</th><th>Best For</th></tr></thead>
          <tbody>
            <tr><td><code>.LowLatency</code></td><td>0% (event-driven)</td><td>Lowest (late input sample + up to 3 in-flight frames)</td><td>Interactive desktop apps with dragging, splitters, sliders, or typing (recommended).</td></tr>
            <tr><td><code>.OnDemand</code></td><td>0% (event-driven)</td><td>Standard (draws only on input, <code>request_frame</code>, or <code>schedule_frame_in</code>)</td><td>Static utility/settings apps where minimal power matters most.</td></tr>
            <tr><td><code>.Adaptive</code></td><td>Low (backs off)</td><td>Smooth animation pacing</td><td>Default general-purpose window mode.</td></tr>
            <tr><td><code>.Vsync</code></td><td>Active each vblank</td><td>Locked to monitor refresh</td><td>Continuous real-time visualizations / animations.</td></tr>
            <tr><td><code>.Uncapped</code></td><td>100% (max FPS)</td><td>Unbounded</td><td>Throughput benchmarking only.</td></tr>
            <tr><td><code>f32(60.0)</code></td><td>Fixed timer cadence</td><td>Target fixed Hz</td><td>Capped custom frame rate (e.g., 30 Hz or 60 Hz).</td></tr>
          </tbody>
        </table>

        ${R.renderCaseTabs([
          {
            label: "LowLatency (Recommended)",
            note: "Event-driven when idle, glued-to-cursor when dragging. Pair with <code>allowed_frames_in_flight = 3</code> on Wayland DMA-BUF.",
            code: `opts := sati.DEFAULT_WINDOW
opts.fps = .LowLatency
opts.allowed_frames_in_flight = 3
opts.app_id = "org.example.app"
opts.window_flags -= {.TRANSPARENT} // opaque window when translucency isn't needed`
          },
          {
            label: "OnDemand + Scheduled Animations",
            note: "Sleeps completely between events. Call <code>sati.request_frame()</code> for next frame or <code>sati.schedule_frame_in(secs)</code> for timers/spinners (automatically wakes Wayland poll &amp; Android Choreographer).",
            code: `opts := sati.DEFAULT_WINDOW
opts.fps = .OnDemand
// Inside draw_ui when a spinner/toast is active:
sati.schedule_frame_in(1.0 / 30.0)`
          },
          {
            label: "Custom Fixed Hz + 120Hz Android",
            note: "Pass a float to <code>opts.fps</code> for fixed cadence, or call <code>sati.set_preferred_refresh_rate(120)</code> on Android 11+ to opt into high-refresh displays.",
            code: `opts := sati.DEFAULT_WINDOW
opts.fps = f32(60.0)
// On Android, opt in to 120Hz (default stays power-saving 60Hz):
sati.set_preferred_refresh_rate(120)`
          },
          {
            label: "Headless Context (Unit Tests)",
            note: "Zero OS window, deterministic time &amp; input injection, exact layout/bounds/pixel verification.",
            code: `ctx: sati.Context
err := sati.init_headless(800, 600, ctx = &ctx)
defer sati.deinit(&ctx)

sati.begin_frame(&ctx)
draw_my_widget(&ctx)
sati.end_frame(&ctx)

bounds, ok := sati.previous_bounds("my_btn", &ctx)`
          }
        ])}

        <h2>All <code>Error</code> Return Values from <code>sati.init</code></h2>
        <p><code>Error</code> covers 13 explicit failure states: <code>.None</code>, <code>.Invalid_Options</code>, <code>.Out_Of_Memory</code>, <code>.Window_Create</code>, <code>.Window_Size</code>, <code>.Font_Init</code>, <code>.Font_Load</code>, <code>.Font_Table_Full</code>, <code>.Font_Not_Loaded</code>, <code>.Layout_Init</code>, <code>.Renderer_Init</code>, <code>.Already_Initialized</code> (plus legacy enum slot <code>.SDL_Init</code> kept for compatibility).</p>
      `;
    }
  });

  G.push({
    id: "input-and-outputs",
    title: "Interaction, Input & Every Output Case",
    summary: "Complete guide to Response flags, Interaction_Config policies, Text_Input_Result states, keyboard shortcuts, and touch drag rules.",
    keywords: "interact Response pressed held activated released captured dragging long_pressed secondary_pressed wheel_delta Text_Input_Result changed submitted composing touch",
    render(R) {
      return `
        <h2>Every <code>Response</code> Output Field Explained</h2>
        <p>Calling <code>sati.interact(id, cfg)</code> or <code>sati.open_control(id, cfg)</code> returns a <code>Response</code> struct describing everything that happened to that element on the current frame. Distinguishing <code>pressed</code> vs <code>activated</code> vs <code>captured</code> is essential:</p>
        <table class="doc-table">
          <thead><tr><th>Field</th><th>True When…</th><th>Typical Use</th></tr></thead>
          <tbody>
            <tr><td><code>hovered</code> / <code>hovered_within</code></td><td>Pointer is directly over this element (<code>hovered</code>) or over any descendant (<code>hovered_within</code>).</td><td>Hover highlight, cursor changes, revealing toolbar actions.</td></tr>
            <tr><td><code>pressed</code></td><td>Primary button (or touch) went down on this element <em>this frame</em>.</td><td>Immediate-activation controls (menus, tabs, drag anchor capture).</td></tr>
            <tr><td><code>held</code></td><td>Primary pointer is currently down and inside the element (or keyboard Space/Enter is held).</td><td>Pressed/sunken visual state.</td></tr>
            <tr><td><code>captured</code></td><td>Element currently owns pointer capture (even if cursor moved outside bounds while dragging).</td><td>Sliders, splitters, scrollbars, draggable panels, dials.</td></tr>
            <tr><td><code>dragging</code></td><td>Captured AND pointer moved past drag threshold.</td><td>Distinguishing clicks from drags, showing drag cursors.</td></tr>
            <tr><td><code>released</code></td><td>Captured pointer (or keyboard activation key) was released <em>this frame</em>.</td><td>Committing non-tracking drag values or release animations.</td></tr>
            <tr><td><code>activated</code></td><td>Complete click/tap (press + release inside) or Enter/Space keyboard press (configurable via <code>activate_on</code>).</td><td>Standard buttons, checkboxes, menu items, links.</td></tr>
            <tr><td><code>focused</code> / <code>focused_within</code></td><td>Element (or a descendant) currently holds keyboard focus.</td><td>Focus rings, keyboard navigation (<code>key_pressed</code>).</td></tr>
            <tr><td><code>long_pressed</code></td><td>Touch held stationary past long-press threshold (500 ms).</td><td>Touch context menus (non-text widgets) or touch drag/magnifier.</td></tr>
            <tr><td><code>secondary_pressed</code> / <code>secondary_clicked</code></td><td>Right mouse button down / click on this element.</td><td>Opening <code>context_menu</code>.</td></tr>
            <tr><td><code>middle_pressed</code> / <code>middle_clicked</code></td><td>Middle mouse button down / click.</td><td>Closing tabs, absolute slider seek, pasting primary selection.</td></tr>
            <tr><td><code>wheel_delta</code> / <code>wheel_modifiers</code></td><td>Scroll wheel ticks when <code>captures_wheel = true</code>.</td><td>Spin boxes, sliders, zoomers, tab strips (blocks parent scroll).</td></tr>
            <tr><td><code>press_origin</code> vs <code>pointer_position</code></td><td>Exact coordinates where press started vs current pointer position.</td><td>Exact grab-offset drag math (<code>pos - press_origin</code>).</td></tr>
          </tbody>
        </table>

        <h2>All <code>Interaction_Config</code> Patterns</h2>
        ${R.renderCaseTabs([
          {
            label: "Standard Button / Clickable",
            note: "Default config: activates on release inside bounds, focusable via Tab, keyboard Space/Enter activates.",
            code: `resp := sati.interact("my_btn")
if resp.hovered { sati.set_cursor(.Pointer) }
if resp.activated { do_action() }`
          },
          {
            label: "Draggable Control (Mouse + Touch)",
            note: "Set <code>captures_touch_drag = true</code> and <code>touch_drag_axis</code> so horizontal sliders/tabs drag cleanly on touch without fighting vertical page scrolling!",
            code: `elem, resp, ok := sati.open_control("h_slider", {
\tcaptures_touch_drag = true,
\ttouch_drag_axis     = .Horizontal, // vertical swipes still scroll parent!
\tcaptures_wheel      = true,
})`
          },
          {
            label: "Pointer-Only Auxiliary Button",
            note: "Use <code>pointer_only = true, keep_focus = true</code> for inline buttons (clear, password eye, combo dropdown arrow) so clicking them doesn't steal keyboard focus or pop up Android's soft keyboard.",
            code: `_, resp, ok := sati.open_control("dropdown_arrow", {
\tpointer_only = true,
\tkeep_focus   = true,
\tactivate_on  = .Press,
})`
          },
          {
            label: "Double-Click / Multi-Click",
            note: "Check <code>resp.click_count</code> or set <code>click_count = 2</code> in <code>Interaction_Config</code>.",
            code: `resp := sati.interact("file_row", {click_count = 2})
if resp.activated { open_file() } // triggers on double-click`
          }
        ])}

        <h2>All <code>Text_Input_Result</code> Outputs</h2>
        <p><code>sati.text_input(&amp;buf, cfg, id)</code> mutates your UTF-8 <code>[dynamic]u8</code> buffer in place and returns a <code>Text_Input_Result</code> with 8 distinct fields — handle each case cleanly:</p>
        ${R.renderCaseTabs([
          {
            label: "All Output Cases Handled",
            note: "Never confuse <code>changed</code> (buffer bytes mutated) with <code>submitted</code> (Enter pressed in single-line mode) or <code>composing</code> (active IME preedit).",
            code: `res := sati.text_input(&app.query, cfg, "search_box")

if res.gained_focus { /* started editing */ }
if res.composing    { /* IME composition in progress (e.g. CJK / Android Gboard) */ }
if res.changed      { filter_results(string(app.query[:])) }
if res.submitted    { run_search(string(app.query[:])) }
if res.lost_focus   { commit_or_validate(string(app.query[:])) }
if res.response.secondary_pressed { /* right-click */ }`
          },
          {
            label: "Single-line vs Multiline vs Password",
            note: "All text variants use the same <code>text_input</code> engine via <code>Text_Input_Config</code> fields.",
            code: `// Single-line (Enter sets res.submitted = true)
sati.text_input(&buf, {placeholder = "Username"}, "user")

// Multiline wrapped editor (Enter inserts '\\n')
sati.text_input(&notes, {multiline = true, wrap_words = true}, "notes")

// Password masked + read-only
sati.text_input(&secret, {password = true, read_only = false}, "pw")`
          }
        ])}
      `;
    }
  });

  G.push({
    id: "color-paint-media",
    title: "Colors, Effects, Fonts & SVG",
    summary: "Linear premultiplied RGBA vs sRGB, gradients, analytical shadows, GPU backdrop blur, fonts, images, and the Qt-ported SVG engine.",
    keywords: "RGBA color_hex rgba8 srgb Gradient Shadow backdrop_blur blur opacity load_font load_font_data load_image load_svg load_svg_layers draw_rect draw_line",
    render(R) {
      return `
        <h2>Color Representation: Plain sRGB (Qt / CSS Parity)</h2>
        <div class="callout tip">
          <div class="callout-title">Direct sRGB &amp; Premultiplied sRGB Blending</div>
          <p><code>sati.RGBA</code> is plain <strong>sRGB</strong> <code>[4]f32</code> in <code>[0, 1]</code>, blended in premultiplied sRGB (<code>ARGB32_Premultiplied</code>) identically to Qt <code>QPainter</code>, CSS, GTK, Dear ImGui, and egui. Pass normalized sRGB floats directly, or use <code>sati.rgba8(r, g, b, a)</code> / <code>sati.color_hex(0xRRGGBB, a)</code>.</p>
        </div>

        ${R.renderCaseTabs([
          {
            label: "Solid sRGB Colors (Direct, rgba8, hex)",
            note: "All three forms produce identical sRGB <code>RGBA</code> values with zero gamma conversion overhead.",
            code: `bg     := sati.RGBA{0.14, 0.16, 0.20, 1.0}
accent := sati.color_hex(0x0969da)
tint   := sati.rgba8(0, 0, 0, 115) // ~45% translucent black`
          },
          {
            label: "Linear & Radial Gradients",
            note: "<code>Color :: union {RGBA, Gradient}</code> works anywhere a color is accepted (backgrounds, borders, shadows, shapes).",
            code: `grad := sati.gradient_linear_solids(
\tsati.RGBA{0.20, 0.45, 0.95, 1},
\tsati.RGBA{0.55, 0.25, 0.90, 1},
\tangle_degrees = 135,
)
if sati.box({width = sati.fixed(200), height = sati.fixed(48), color = grad, corner_radius = sati.corners(8)}) {}`
          },
          {
            label: "Analytical Shadows (Outer & Inset)",
            note: "Computed analytically per pixel (exact closed-form blurred rounded-rect on both CPU and Vulkan GPU — fast even at large blur radii).",
            code: `shadows := [?]sati.Shadow{
\t{offset = {0, 6}, blur = 20, spread = 0, color = sati.RGBA{0, 0, 0, 0.28}},
\t{offset = {0, 1}, blur = 2,  inset = true, color = sati.RGBA{1, 1, 1, 0.15}},
}
if sati.box({width = sati.fixed(260), height = sati.fixed(120), shadow = shadows[:], corner_radius = sati.corners(10)}) {}`
          },
          {
            label: "Backdrop Blur (Frosted Glass) vs Transparency",
            note: "<code>backdrop_blur</code> runs a 2-pass separable Gaussian blur over whatever was drawn behind the box (hardware-accelerated on Vulkan via <code>backdrop_blur.comp</code> and on CPU via <code>cpu_gaussian_blur_argb</code>). Pair with translucent <code>color</code>.",
            code: `// Frosted glass panel (GPU-accelerated on Vulkan iGPU/dGPU)
if sati.box({
\twidth         = sati.fixed(360),
\theight        = sati.fixed(160),
\tbackdrop_blur = 10.0,
\tcolor         = sati.RGBA{0.12, 0.14, 0.18, 0.65},
\tcorner_radius = sati.corners(12),
}) {
\tsati.text("Frosted Glass")
}`
          }
        ])}

        <h2>Fonts, Images &amp; Qt-Ported SVG Engine</h2>
        ${R.renderCaseTabs([
          {
            label: "Fonts (File, Embedded, Default & Fallback)",
            note: "Call <code>set_default_font</code> so built-in widgets (including <code>text_input</code>'s right-click context menu) use your app's UI font instead of Sati's built-in fallback.",
            code: `// Load from disk or embedded #load bytes
ui_font, _   := sati.load_font_data(#load("assets/Inter-Regular.ttf"), 16)
mono_font, _ := sati.load_font("assets/JetBrainsMono.ttf", 14)
emoji_font, _ := sati.load_font_data(#load("assets/Symbols.ttf"), 16)

// Make ui_font the default for all Sati widgets & context menus
_ = sati.set_default_font(ui_font)
// Attach glyph fallback chain
_ = sati.add_font_fallback(mono_font, emoji_font)`
          },
          {
            label: "Images & Multi-Layer SVG Rasterization",
            note: "Sati ports Qt's SVG path/document rasterizer (cubic/quadratic/arc curves, non-zero &amp; even-odd winding). Rasterize once at startup into an <code>Image_Handle</code> and reuse every frame.",
            code: `// Raster image from disk
photo := sati.load_image("assets/banner.png")

// Multi-path vector SVG with explicit viewbox & output pixels
layers := [?]sati.Svg_Layer{
\t{path = "M12 2L2 22h20Z", color = sati.RGBA{0.95, 0.6, 0.1, 1}, opacity = 1.0},
}
icon := sati.load_svg_layers(layers[:], {0, 0, 24, 24}, 48, 48)

// Draw inside any box:
if sati.box({width = sati.fixed(24), height = sati.fixed(24), image = icon, image_fit = .Contain}) {}`
          }
        ])}
      `;
    }
  });

  G.push({
    id: "widgets-and-overlays",
    title: "Widgets, Overlays, Themes & KDE Kit",
    summary: "How Sati's built-in widgets own state, virtualized collections, z-stacked overlays, theme syncing, and the separate KDE Breeze kit.",
    keywords: "button checkbox toggle slider scrollbar scroll_pane virtual_list table tree popover modal dialog context_menu tooltip set_theme widgets_kde",
    render(R) {
      return `
        <h2>State Ownership Rule</h2>
        <p>Your application owns all domain values via pointers (<code>^bool</code>, <code>^f32</code>, <code>^int</code>, <code>^[dynamic]u8</code>). Sati owns transient UI state (scroll offset, hover animation progress, cursor blink, active drag anchor) internally in typed <code>Element_State</code> slots keyed by <code>Element_ID</code>.</p>

        <h2>Theme Syncing (Fixing Context Menus &amp; Built-in Widgets)</h2>
        <p>If your app uses custom colors/fonts alongside Sati built-in widgets like <code>text_input</code> (which embeds a right-click <code>context_menu</code>), call <code>sati.set_theme(...)</code> and <code>sati.set_default_font(...)</code> so popups and menus match your app seamlessly:</p>
        ${R.renderCodeBlock(`tp := sati.Theme_Palette{
\tcolor_background = my_bg,
\tcolor_menu       = my_popup_bg,
\tcolor_menu_border = my_border,
\tcolor_hovered    = my_hover,
\tcolor_text       = my_fg,
\tcolor_accent     = my_accent,
\t// ...
}
sati.set_theme(sati.Theme{name = "custom", dark = tp, light = tp}, .Dark)
_ = sati.set_default_font(my_ui_font)`, "odin", "Syncing custom app theme & font with Sati built-ins")}

        <h2>Collections, Scroll Panes &amp; Overlays (All Cases)</h2>
        ${R.renderCaseTabs([
          {
            label: "Scroll Pane + Custom Scrollbar",
            note: "<code>sati.scroll_pane</code> is lexical (<code>@(deferred_in_out)</code>) and automatically wires interactive thumb dragging, wheel scrolling, touch fling, and auto-hiding.",
            code: `cfg := sati.DEFAULT_SCROLL_PANE
cfg.scroll_bar_config = {
\tcolor_track         = {0, 0, 0, 0.15},
\tcolor_thumb         = {1, 1, 1, 0.35},
\tcolor_thumb_hovered = {1, 1, 1, 0.55},
\tthickness           = 10,
\tthumb_radius        = 4,
\tauto_hide           = true,
}
// Optional: make mouse wheel scroll 3x snappier (default is 36px/notch)
sati.set_scroll_step(108.0)

if sati.scroll_pane(cfg, "main_scroll") {
\tdraw_tall_settings_page()
}`
          },
          {
            label: "Virtualized List (10,000+ rows O(visible))",
            note: "Only lays out and paints rows inside the visible viewport window.",
            code: `list: sati.Virtual_List_Scope
if res, ok := sati.virtual_list(&list, len(rows), &selected_row, id = "vlist"); ok {
\tfor r in res.first ..< res.last {
\t\tink: sati.RGBA
\t\tif sati.list_row(&list, r, &ink) {
\t\t\tsati.text(rows[r], {color = ink})
\t\t}
\t}
}`
          },
          {
            label: "Popover, Modal & Context Menu",
            note: "All overlays create a <code>focus_scope</code> that traps Tab, dismisses on outside click / Escape / Android Back, and raises z-index automatically.",
            code: `// Popover anchored to a button
if sati.button("Options", id = "opt_btn") { show_pop = !show_pop }
if show_pop {
\tif h := sati.popover(&show_pop, "opt_btn", id = "opt_pop"); h.opened {
\t\tsati.text("Anchored cleanly inside viewport")
\t}
}

// Right-click (and touch long-press) context menu
items := [?]sati.Menu_Item{{label = "Copy", shortcut = "Ctrl+C"}, {separator = true}, {label = "Delete"}}
if idx, clicked := sati.context_menu("my_card", items[:]); clicked {
\thandle_menu(idx)
}`
          },
          {
            label: "KDE / Breeze Widget Kit",
            note: "Sati ships three standalone design-system kits under <code>src/widgets/</code>: KDE Breeze / Qt 6.12 (<code>src/widgets/kde/</code>), Material Design 3 + M3 Expressive (<code>src/widgets/material/</code>), and GNOME Libadwaita HIG 1.6/1.7 (<code>src/widgets/adwaita/</code>).",
            code: `style := sati.kde_style_light(ui_font, bold_font) // or kde_style_dark(...)
if sati.kde_button("Apply", style, id = "apply") { apply_changes() }
sati.kde_slider(&volume, 0, 100, style, id = "vol")
sati.kde_tabs(tabs[:], &active_tab, style, {movable = true}, "tabs")`
          }
        ])}
      `;
    }
  });

  G.push({
    id: "platform-features",
    title: "Platform Services, Portals, DnD & Android",
    summary: "Async native file/color dialogs, clipboard & primary selection, external Wayland/Win32 drag-and-drop, system tray, and Android integration.",
    keywords: "open_file_dialog save_file_dialog poll_file_dialog clipboard primary_selection start_external_drag tray open_url android SatiActivity back",
    render(R) {
      return `
        <h2>Async Native Dialogs (XDG Portal / Win32 / Android SAF)</h2>
        <p>File and color dialogs are non-blocking so your UI keeps rendering while the OS picker is open:</p>
        ${R.renderCodeBlock(`// 1. Trigger dialog on button click
if sati.button("Import JSON", id = "imp") {
\tapp.import_dlg = sati.open_file_dialog({title = "Import typing-data.json"})
}

// 2. Poll every frame until finished
if app.import_dlg != 0 {
\tif res, finished := sati.poll_file_dialog(app.import_dlg, context.temp_allocator); finished {
\t\tapp.import_dlg = 0
\t\tswitch res.status {
\t\tcase .Accepted:
\t\t\tif len(res.paths) > 0 { load_file(res.paths[0]) }
\t\tcase .Cancelled:
\t\t\t// User closed picker
\t\tcase .Failed, .Pending:
\t\t\tshow_error_toast("Could not open file dialog")
\t\t}
\t}
}`, "odin", "Async file dialog lifecycle (all result cases)")}

        <h2>Clipboard, Primary Selection, External DnD &amp; System Tray</h2>
        ${R.renderCaseTabs([
          {
            label: "Clipboard & Primary Selection",
            note: "Supports both standard clipboard (Ctrl+C/V) and Linux Wayland <code>zwp_primary_selection_v1</code> (middle-click paste), plus arbitrary MIME payloads.",
            code: `sati.set_clipboard_text("Hello world")
if txt, ok := sati.get_clipboard_text(context.temp_allocator); ok {
\t// use txt
}
// Linux Wayland primary selection:
sati.set_primary_selection("selected text")`
          },
          {
            label: "External Drag-and-Drop (Wayland / Win32)",
            note: "Attach a live Sati element as the compositor drag icon via <code>icon_element</code> (or <code>capture_only = true</code> box so it never paints into the main window).",
            code: `if resp.dragging {
\tsati.start_external_drag({
\t\tmime_types   = {"text/plain;charset=utf-8"},
\t\tprovide      = provide_drag_bytes,
\t\tuser_data    = &my_item,
\t\ticon_element = sati.get_element_id("drag_preview"),
\t})
}`
          },
          {
            label: "Android Integration & Back Interception",
            note: "On Android, Sati runs directly on the UI thread via <code>Choreographer</code> inside <code>SatiActivity</code>. Popovers/modals automatically call <code>setBackIntercept(true)</code> so the system Back gesture closes overlays instead of exiting the app.",
            code: `// Request 120Hz display refresh rate on Android 11+ (opt-in)
sati.set_preferred_refresh_rate(120)

// Check touch capability to adapt hit targets / IME behavior
caps := sati.get_platform_capabilities()
if .Touch_Screen in caps {
\t// widen hit targets or avoid unwanted focus-on-close
}`
          }
        ])}
      `;
    }
  });
})();
