// Pillar 2 (Chapters 1-4): Core Lifecycle, Box/Layout Engine, Color/Paint/Effects, Input/Focus/Touch/DnD
(function () {
  const V = window.SATI_DOCS.verbose;

  V.push({
    num: 1,
    id: "lifecycle",
    group: "Core & Layout",
    shortTitle: "Contexts & Frame Loop",
    title: "Contexts, Lifecycles & Frame Pacing",
    files: ["src/app.odin", "src/app_wayland_linux.odin", "src/app_windows.odin", "src/app_android_linux.odin"],
    summary: "How Sati manages windows, event-driven sleep, LowLatency late input sampling, frame wake timers, multi-window modal dialogs, and headless deterministic testing.",
    keywords: "State Context init run step_frame OnDemand LowLatency Adaptive Vsync Uncapped allowed_frames_in_flight late_input_sampling captured_move_followup frame_wake_at_ns headless",
    render(R) {
      return `
        <h2>Why Sati Uses an Explicit <code>Context</code> + <code>State</code> Split</h2>
        <p>Every public Sati call accepts an optional trailing <code>ctx: ^Context = nil</code>. When omitted, Sati resolves the global <code>default_ui_context</code> so single-window applications stay concise. When passed explicitly, multiple independent windows (such as modal child dialogs, popups, or parallel unit-test headless contexts) operate with complete isolation — separate layout trees, interaction state, focus scopes, font tables, image caches, and renderer backends.</p>
        <p>Internally, <code>Context</code> holds an opaque pointer to a heap-allocated <code>State</code> (<code>src/app.odin</code>). Keeping <code>State</code> private means callers cannot accidentally depend on internal layout arenas, dirty-tile state, or platform handles, and Sati can destroy/recreate renderer backends (such as live-switching from Vulkan to CPU via <code>set_gpu_preference</code>) without invalidating the caller's <code>Context</code> handle.</p>

        <h2>Interactive Frame Pipeline &amp; Pacing Modes</h2>
        <div class="widget-box" id="widget-frame-pipeline">
          <div class="widget-title">Interactive Sati Frame Pipeline</div>
          <div class="widget-sub">Switch frame pacing modes and click each pipeline stage to inspect what Sati actually executes.</div>
          <div class="widget-controls">
            <button class="widget-btn active" data-fp-mode="LowLatency">.LowLatency</button>
            <button class="widget-btn" data-fp-mode="OnDemand">.OnDemand</button>
            <button class="widget-btn" data-fp-mode="Adaptive">.Adaptive</button>
            <button class="widget-btn" data-fp-mode="Vsync">.Vsync</button>
            <button class="widget-btn" data-fp-mode="Uncapped">.Uncapped</button>
          </div>
          <div id="fp-mode-note" style="font-size:13.5px;margin-bottom:10px"></div>
          <div id="fp-stages" class="pipeline-stages"></div>
          <div id="fp-detail" class="stage-detail"></div>
        </div>

        <h2>Why <code>.OnDemand</code> Wasn't Enough — And Why <code>.LowLatency</code> Exists</h2>
        <p>Traditional desktop IMGUI frameworks either spin at 60–144 FPS forever (burning laptop battery) or sleep until an OS event arrives and render one frame per vblank. That simple event-driven model has a subtle trap during pointer drags (like dragging a splitter, slider, or Keybr's keyboard):</p>
        <ul>
          <li><strong>The stale-sample trap:</strong> If the app wakes at vblank <em>N</em>, processes a pointer move from 12ms ago, and submits a frame that displays at vblank <em>N+1</em>, the dragged widget sits 1–2 frames behind the OS hardware cursor.</li>
          <li><strong>How <code>.LowLatency</code> solves it:</strong> When idle, <code>.LowLatency</code> sleeps at 0% CPU just like <code>.OnDemand</code>. When active, Sati enables <code>late_input_sampling</code> (draining the freshest Wayland/Win32 pointer coordinates right before building the UI) and permits up to <code>allowed_frames_in_flight = 3</code> into the 5-slot DMA-BUF ring so submission never blocks on a compositor release.</li>
          <li><strong><code>captured_move_followup</code>:</strong> Normally, after any pointer event, Sati schedules 1 follow-up frame (<code>redraw_frames = 1</code>) so hover states or secondary layout reactions settle. During a live captured drag where only <code>.Pointer_Move</code> events arrived (<code>ev_count == pm_count</code>), Sati marks <code>captured_move_followup = .Pending</code>. Controls that update their own geometry inline (like <code>splitter</code> with <code>skip_drag_followup = true</code> or <code>open_control</code> + <code>configure_box</code>) resolve the visual in a single pass, preventing redundant double-frames.</li>
        </ul>

        <h2>Timers, Animations &amp; <code>frame_wake_at_ns</code></h2>
        <p>Two distinct timers keep event-driven modes (<code>.OnDemand</code>, <code>.LowLatency</code>, and Android's single-thread <code>Choreographer</code> loop in <code>step_frame()</code>) alive without polling:</p>
        <ul>
          <li><code>request_frame(ctx)</code> increments <code>state.redraw_frames</code> so the very next vblank renders immediately.</li>
          <li><code>schedule_frame_in(delay_seconds, ctx)</code> computes an absolute monotonic deadline <code>state.frame_wake_at_ns</code> via <code>request_frame_at()</code>. The event loop passes <code>frame_wake_at_ns - now</code> as the exact timeout to Wayland's <code>poll()</code>, Win32's <code>MsgWaitForMultipleObjects</code>, or Android's <code>Choreographer</code> — so spinners, caret blink, hover timeouts, and toast expirations wake on time and never freeze when the user stops touching the screen.</li>
          <li><code>frame_retry_at_ns</code> handles transient <code>.Swapchain_Busy</code> / compositor-backpressure retries without tight busy-spinning.</li>
        </ul>

        <h2>Headless Mode &amp; Deterministic Testing</h2>
        <p><code>init_headless(width, height, options, &amp;ctx)</code> initializes the exact same layout engine, interaction router, text editor, focus scopes, and CPU/offscreen paint pipeline with a mock <code>headless_platform</code> (no OS window, no display server). Tests inject synthetic <code>Input_Event</code> streams and assert exact <code>previous_bounds</code>, focus transitions, IME composition state, clipboard payloads, and rendered ARGB pixels.</p>
      `;
    }
  });

  V.push({
    num: 2,
    id: "box-and-layout",
    group: "Core & Layout",
    shortTitle: "Boxes, Scoping & Layout",
    title: "Box Model, Scoping, IDs & 2-Pass Layout Solver",
    files: ["src/ui.odin", "src/layout/layout.odin"],
    summary: "Why Sati has box vs open_box vs open_control, how the building/completed double-buffered tree works, ID hashing, Element_State persistence, 2-pass layout, floating anchoring, and elastic scroll.",
    keywords: "box open_box close_box open_control configure_box deferred_in_out layout solver previous_bounds Element_State floating anchor flip clamp scroll elastic spring",
    render(R) {
      return `
        <h2>Why Three Box APIs Exist (And How They Work)</h2>
        <div class="widget-box" id="widget-box-scoping">
          <div class="widget-title">Interactive Box Scoping &amp; Drag Latency Visualizer</div>
          <div class="widget-sub">Compare what happens inside a single frame across Sati's three container APIs.</div>
          <div class="widget-controls">
            <button class="widget-btn" data-bs-mode="box">sati.box()</button>
            <button class="widget-btn" data-bs-mode="open_box">sati.open_box()</button>
            <button class="widget-btn active" data-bs-mode="open_control">sati.open_control() + configure_box()</button>
          </div>
          <div id="bs-out"></div>
        </div>
        <p><code>sati.box()</code> uses Odin's <code>@(deferred_in_out = box_end)</code> attribute. The compiler rewrites <code>if sati.box(cfg, id) { ... }</code> so <code>box_end(..., opened)</code> runs automatically at the closing brace of the <code>if</code> statement, calling <code>close_box()</code> if and only if <code>opened == true</code>. This eliminates unbalanced-stack bugs for normal containers.</p>
        <p>However, because <code>sati.box(cfg, id)</code> calls both <code>open_element</code> AND <code>configure_open_element(cfg)</code> before entering the <code>if</code> body, any pointer drag handled <em>inside</em> the body mutates coordinates too late for that frame's <code>Box_Config</code>. <code>open_control(id, icfg)</code> solves this by splitting element creation + interaction from box configuration: it opens the element slot, registers its <code>Interaction_Config</code>, immediately returns the current frame's <code>Response</code>, lets your widget mutate its position/size, and then you call <code>configure_box(cfg)</code> with the fresh numbers.</p>

        <h2>Double-Buffered Trees: <code>building</code> vs <code>completed</code></h2>
        <p>Inside <code>Layout</code> (<code>src/ui.odin</code>), Sati maintains two flat-array trees:</p>
        <ul>
          <li><strong><code>building</code>:</strong> Populated linearly during <code>draw_ui</code> (zero pointer chasing, arena/reused dynamic arrays). If a frame violates an invariant (unclosed box, extra <code>close_box</code>, <code>percent &gt; 1.0</code>, duplicate ID collision), Sati marks <code>layout_failed = true</code> and rejects the frame cleanly without corrupting the last good frame.</li>
          <li><strong><code>completed</code>:</strong> Swapped in only after layout solves cleanly at <code>end_frame()</code>. Hit testing for the next frame and queries like <code>previous_bounds(id)</code> and <code>get_scroll_info(id)</code> always read <code>completed</code>, which is why geometry queries are 100% consistent even before the current frame finishes laying out.</li>
        </ul>

        <h2>ID Hashing &amp; Typed <code>Element_State</code> Persistence</h2>
        <p>Every element gets a deterministic 64-bit <code>Element_ID</code> hashed from <code>(parent_id, key_name, key_index)</code> (or the parent's incrementing auto-child counter when <code>id == {}</code>). To avoid forcing applications to manage transient widget state (hover animation clocks, scroll momentum, combo popup flags, undo stacks), Sati provides <code>element_state(T, id, ctx)</code>:</p>
        <ul>
          <li>Stores an arbitrarily typed struct <code>T</code> keyed by <code>(Element_ID, typeid_of(T))</code>.</li>
          <li>Automatically marks entries touched during the current frame; any state belonging to an element that was not emitted is pruned at <code>element_state_store_publish()</code> so closed popups/pages never leak memory.</li>
        </ul>

        <h2>How the 2-Pass Layout Engine Solves Geometry (<code>src/layout/layout.odin</code>)</h2>
        <p>Sati's standalone layout package avoids DOM-style exponential reflows by running deterministic linear passes over flat parent-before-child arrays:</p>
        <ol>
          <li><strong>Bottom-up Intrinsic Fit Pass (X axis):</strong> Computes each element's minimum and preferred width from children, text line measurements, padding, and <code>child_gap</code>, clamping to <code>[min, max]</code>.</li>
          <li><strong>Top-down Distribution Pass (X axis):</strong> Resolves <code>percent()</code> widths and distributes remaining horizontal space across <code>grow(weight)</code> children (iteratively respecting <code>min</code>/<code>max</code> constraints so constrained children lock and remaining surplus redistributes fairly).</li>
          <li><strong>Text Wrap &amp; Height Pass (Y axis):</strong> Now that every box's exact width is known, wrapped text computes its exact wrapped line count and height, followed by bottom-up Y fit and top-down Y grow distribution.</li>
          <li><strong>Position &amp; Floating Placement Pass:</strong> Assigns final <code>(x, y, width, height)</code>, applies scroll offsets, and positions <code>floating</code> overlays relative to <code>.Parent</code>, <code>.Viewport</code>, or <code>.Element</code> with optional <code>flip_on_overflow</code> (e.g., combo dropdown flipping upward when near the bottom edge) and <code>clamp_to_viewport</code>.</li>
        </ol>

        <h2>Scroll Containers, Momentum &amp; Elastic Overscroll</h2>
        <p>Any box with <code>scroll = {vertical = true}</code> (or <code>horizontal</code>) tracks content extent vs viewport extent across frames. Wheel ticks multiply by <code>state.scroll_step</code> (default <code>36.0</code>, configurable via <code>set_scroll_step</code>). Touch drags feed velocity history into exponential fling momentum (<code>FLING_MIN_VELOCITY</code>) and rubber-band spring overscroll when <code>scroll_elastic</code> is enabled.</p>
      `;
    }
  });

  V.push({
    num: 3,
    id: "color-and-paint",
    group: "Core & Layout",
    shortTitle: "Color Space, Paint & Blurs",
    title: "Color Spaces, Blending, Paint Stream & Visual Effects",
    files: ["src/paint.odin", "src/style.odin", "src/renderer/renderer.odin"],
    summary: "Why Sati computes all blending in linear premultiplied RGBA instead of sRGB, how analytical shadows and separable Gaussian blurs work, and how the theme/Widget_Style cascade resolves.",
    keywords: "RGBA linear srgb premultiplied alpha gamma blending color_from_srgb linear_to_srgb shadow analytical gaussian backdrop_blur gradient clip mask alpha barrier",
    render(R) {
      return `
        <h2>Why Colors Must Be Converted: Linear Premultiplied <code>RGBA</code> vs sRGB</h2>
        <p>Monitor hardware displays light nonlinearly (approximately $\\gamma \\approx 2.2$, formally the IEC 61966-2-1 piecewise sRGB transfer curve). If a renderer blends two sRGB-encoded colors directly (e.g., 50% red over pure green, or dark anti-aliased text over a light background), the math averages <em>gamma-compressed voltages</em> instead of <em>photons</em> — creating muddy dark fringes around text, thin hairlines, and color transitions.</p>
        <p>Sati therefore enforces a strict color pipeline:</p>
        <ul>
          <li><strong>Input:</strong> Callers convert sRGB UI colors via <code>color_from_srgb({r, g, b, a})</code> into linear-light <code>RGBA</code> floats in <code>[0, 1]</code>.</li>
          <li><strong>Blending:</strong> Both the CPU rasterizer and Vulkan shaders premultiply RGB by alpha (<code>rgb * a</code>) and composite in linear space (<code>src + (1 - src.a) * dst</code>), eliminating dark fringe artifacts completely on anti-aliased SDF edges, glyphs, and translucent gradients.</li>
          <li><strong>Output:</strong> Only at final pixel store into the 8-bit sRGB framebuffer does the renderer encode linear light back to sRGB (<code>linear_to_srgb</code>).</li>
        </ul>

        <div class="widget-box" id="widget-color-lab">
          <div class="widget-title">Interactive sRGB ↔ Linear Premultiplied Color Explorer</div>
          <div class="widget-sub">Try saturated complements (e.g. Red <code>#ff0000</code> over Green <code>#00ff00</code> at alpha <code>0.50</code>) to see why Sati's linear blending avoids the dark muddy band of naive sRGB blending.</div>
          <div class="widget-controls">
            <label>Foreground sRGB: <input id="cl-fg" type="color" value="#ff1a1a"></label>
            <label>Background sRGB: <input id="cl-bg" type="color" value="#00e640"></label>
            <label>Alpha: <input id="cl-alpha" type="range" min="0" max="1" step="0.01" value="0.50"> <code id="cl-alpha-val">0.50</code></label>
          </div>
          <div class="color-swatch-row">
            <div class="swatch-card">
              <div id="cl-linear-bar" class="swatch-bar">Linear Blend (Sati)</div>
              <div class="swatch-caption">Physically accurate photon energy — bright, clean yellow transition.</div>
            </div>
            <div class="swatch-card">
              <div id="cl-srgb-bar" class="swatch-bar">Naive sRGB Blend</div>
              <div class="swatch-caption">Darkened muddy olive fringe caused by averaging gamma-encoded bytes.</div>
            </div>
          </div>
          <pre id="cl-code" style="margin-top:12px;border:1px solid var(--border);border-radius:6px"></pre>
        </div>

        <h2>The <code>Paint_Frame</code> Command Stream</h2>
        <p>During <code>prepaint()</code> (<code>src/paint.odin</code>), Sati walks the solved layout tree in z-sorted painter's order (respecting floating <code>z_index</code> and <code>inherit_clip</code>) and emits a compact, renderer-agnostic <code>Paint_Frame</code> containing flat arrays of <code>Render_Command</code>s, <code>Clip_Rect</code>s (including rounded-rect clip radii), <code>Gradient</code> definitions, and glyph runs. Neither the CPU nor Vulkan renderer ever touches layout structs — they consume only <code>Paint_Frame</code>.</p>

        <h2>Drop Shadows vs Backdrop Blur vs Layer Blur</h2>
        <table class="doc-table">
          <thead><tr><th>Effect</th><th>Algorithm</th><th>CPU Cost</th><th>Vulkan GPU Cost</th></tr></thead>
          <tbody>
            <tr><td><code>box.shadow</code> (outer &amp; inset)</td><td>Closed-form analytical Gaussian integral of a rounded rectangle (<code>prepare_blurred_rounded_rect</code> / <code>blurred_rounded_rect</code>)</td><td>Fast — O(1) per pixel, no kernel loop</td><td>Ultra-fast — evaluated inline inside <code>paint_tiles.comp</code></td></tr>
            <tr><td><code>box.backdrop_blur</code></td><td>Real 2-pass separable Gaussian blur over pixels already drawn behind the box</td><td>Heavy on large regions (scalar 2-pass <code>cpu_gaussian_blur_argb</code>)</td><td>Fast — 2-pass compute shader <code>backdrop_blur.comp</code> clipped to tight box bounds with rounded-rect SDF mask</td></tr>
            <tr><td><code>box.blur</code> / <code>box.opacity</code></td><td><code>Paint_Alpha_Barrier_Begin/End</code> offscreen group compositing</td><td>Full offscreen buffer + separable Gaussian on CPU</td><td>Opacity barrier inline in <code>paint_tiles.comp</code> (nested up to depth 4)</td></tr>
          </tbody>
        </table>

        <h2>Themes &amp; <code>Widget_Style</code> Cascade (<code>src/style.odin</code>)</h2>
        <p>Sati resolves widget appearance in a deterministic 4-level cascade: (1) explicit per-call config field → (2) per-widget override in <code>Widget_Theme.widgets[kind]</code> → (3) global defaults in <code>Widget_Theme</code> → (4) active <code>Theme_Palette</code> (via <code>set_theme</code>, supporting Dark, Light, or live OS <code>.System</code> theme tracking via Linux XDG Settings Portal / Win32 / Android config).</p>
      `;
    }
  });

  V.push({
    num: 4,
    id: "input-and-focus",
    group: "Core & Layout",
    shortTitle: "Input, Focus & Touch",
    title: "Input Routing, Focus Scopes, Touch Gestures & Drag-and-Drop",
    files: ["src/input.odin"],
    summary: "Hit-test geometry and pointer_hit_slop, pointer capture, the full touch state machine, focus scopes & Android Back routing, keyboard shortcuts, and internal/external DnD.",
    keywords: "input hit_test pointer_hit_slop touch Pending_Tap Control_Drag Scroll_Drag Long_Pressed DOUBLE_TAP_SLOP_DP focus_scope navigation_back_targeted dnd capture_only",
    render(R) {
      return `
        <h2>Hit Geometry &amp; <code>pointer_hit_slop</code></h2>
        <p>After layout finishes, <code>prepare_hit_geometry()</code> builds a flat, z-ordered table of interactive targets intersected with their ancestor clip bounds. Controls can expand their invisible hit rectangle without changing visual layout via <code>element.pointer_hit_slop</code> (for example, a 1px visual <code>splitter</code> expands to <code>5px</code> on mouse and <code>24px</code> on <code>.Touch_Screen</code>, and table column resize handles &amp; color value strips add touch slop automatically).</p>

        <h2>Mouse Capture vs Touch Gesture State Machine</h2>
        <p>Desktop mouse events route directly through <code>route_pointer_down</code> / <code>route_pointer_move</code> / <code>route_pointer_up</code>. Touch input requires disambiguating taps, double-taps, long-presses, scroll drags, and control drags (like sliders or horizontal tabs inside a vertical scroll view). Sati implements a dedicated touch state machine in <code>src/input.odin</code>:</p>
        <ol>
          <li><strong><code>.Pending_Tap</code> (on touch down):</strong> Records <code>touch.origin</code>, resolves both the hit target and the nearest scrollable ancestor (<code>touch.scroll_owner</code>), stops any active fling momentum, and schedules a <code>LONG_PRESS_NS</code> wake timer.</li>
          <li><strong>Movement past <code>TOUCH_SLOP_DP</code>:</strong>
            <ul>
              <li>If the target sets <code>captures_touch_drag = true</code> AND the drag direction matches <code>touch_drag_axis</code> (<code>.Any</code>, <code>.Horizontal</code>, or <code>.Vertical</code>) → transitions to <strong><code>.Control_Drag</code></strong> (locks pointer capture to the control and redraws every move).</li>
              <li>Else if a scrollable container exists → transitions to <strong><code>.Scroll_Drag</code></strong> (scrolls smoothly, and computes release velocity over the recent sample window to launch fling momentum on touch up).</li>
              <li>Otherwise → transitions to <strong><code>.Touch_Track</code></strong>.</li>
            </ul>
          </li>
          <li><strong>Touch Up in <code>.Pending_Tap</code>:</strong>
            <ul>
              <li>If finger lifted over the same target: detects single, double, or triple tap (<code>DOUBLE_TAP_SLOP_DP = 48.0</code>, <code>DOUBLE_TAP_NS = 350ms</code>) and dispatches down + up + activation.</li>
              <li>If finger lifted over empty background (<code>target_id == 0</code>): dispatches empty <code>route_pointer_down/up</code> to <strong>blur any focused text input and hide the soft keyboard</strong>.</li>
            </ul>
          </li>
          <li><strong>Timer expires in <code>.Pending_Tap</code> → <code>.Long_Pressed</code>:</strong> Fires <code>resp.long_pressed</code> (opening <code>context_menu</code> on non-text widgets, or engaging Android's native Magnifier + drag-caret selection on text inputs).</li>
        </ol>

        <h2>Focus Scopes &amp; Back-Navigation Routing</h2>
        <p>Overlays (<code>popover</code>, <code>modal</code>, <code>dialog</code>, <code>context_menu</code>) call <code>begin_focus_scope(backdrop_id, ctx, z)</code>. The highest-z active scope becomes <code>interaction.active_scope_id</code>, which:</p>
        <ul>
          <li>Restricts Tab/Shift+Tab cycling to focusable controls inside the overlay.</li>
          <li>Routes <code>.Navigation_Back</code> (Android Back gesture/button) directly to <code>navigation_back_targeted(scope_id)</code> after clearing any active IME composition.</li>
          <li>Signals <code>set_back_intercept(true)</code> to Android's <code>OnBackInvokedDispatcher</code> while any scope is open (or <code>app_handles_back</code> is set), and unregisters it when all scopes close so Back exits the activity normally.</li>
        </ul>

        <h2>Internal &amp; External Drag-and-Drop</h2>
        <p>Sati supports both in-app drag-and-drop (<code>drag_source</code> / <code>drop_target</code>) and cross-application OS drag-and-drop (<code>start_external_drag</code> on Wayland <code>wl_data_device</code> and Win32 OLE). To render a crisp native drag preview attached to the OS cursor without duplicating it in the main window, mark the preview box with <code>capture_only = true</code> and pass its ID as <code>icon_element</code>; Sati rasterizes that subtree offscreen into the compositor drag icon surface.</p>
      `;
    }
  });
})();
