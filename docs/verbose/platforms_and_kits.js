// Pillar 2 (Chapters 9-14): Wayland, Linux Portals/Tray, Windows, Android + Java Bridge, SVG Engine, Widgets & KDE Kit
(function () {
  const V = window.SATI_DOCS.verbose;

  V.push({
    num: 9,
    id: "wayland-backend",
    group: "Platforms & Kits",
    shortTitle: "Native Wayland Backend",
    title: "Native Wayland Platform Backend (Zero-SDL)",
    files: ["src/platform/wayland_linux.odin", "src/platform/wayland_screen_linux.odin", "src/platform_wayland_linux.odin"],
    summary: "Pure-Odin libwayland-client bindings implementing xdg_shell, fractional scaling, wp_viewporter, xkbcommon, v120 high-res scroll, zwp_text_input_v3 IME, clipboard, primary selection, and Qt-parity protocol handling.",
    keywords: "wayland libwayland-client xdg_shell xdg_decoration xdg_output fractional scale wp_viewporter xkbcommon axis_value120 zwp_text_input_v3 wl_data_device primary_selection shm",
    render(R) {
      return `
        <h2>Pure-Odin Wayland Protocol Stack</h2>
        <p><code>src/platform/wayland_linux.odin</code> (~4,362 lines) talks directly to <code>libwayland-client.so</code> and <code>libxkbcommon.so</code> with zero C wrapper libraries or SDL. Every protocol version is bound cleanly to the compositor's advertised version (matching Qt 6's Wayland platform plugin architecture and validated against a full Wayland test suite):</p>
        <table class="doc-table">
          <thead><tr><th>Protocol / Global</th><th>What Sati Uses It For</th></tr></thead>
          <tbody>
            <tr><td><code>wl_compositor</code> + <code>wl_surface</code> + <code>wl_shm</code></td><td>Window surfaces, cursor surfaces, drag icon surfaces, and multi-buffered CPU SHM pixel pools.</td></tr>
            <tr><td><code>xdg_wm_base</code> + <code>xdg_toplevel</code> + <code>xdg_popup</code></td><td>Top-level windows, <code>app_id</code> (matches <code>.desktop</code> icons), maximize/fullscreen/minimize, interactive move/resize, and positioned popup/tooltip surfaces.</td></tr>
            <tr><td><code>zxdg_decoration_manager_v1</code></td><td>Negotiates server-side decorations (SSD) vs client-side decorations (CSD) cleanly on KDE/KWin, Niri, Sway, and GNOME.</td></tr>
            <tr><td><code>wp_fractional_scale_manager_v1</code> + <code>wp_viewporter</code></td><td>Crisp fractional HiDPI rendering (125%, 150%, 175%) and presenting sub-rectangles of 256px-headroom DMA-BUF surfaces without reallocation.</td></tr>
            <tr><td><code>wl_seat</code> (pointer, keyboard, touch) + <code>xkbcommon</code></td><td>Full keymap compilation, dead keys, key repeat, touch points, and high-resolution scroll wheels via <code>axis_value120</code> (<code>dx = -v120 / 120.0</code>).</td></tr>
            <tr><td><code>zwp_text_input_manager_v3</code></td><td>Native Wayland IME preedit/commit/delete-surrounding-text and live cursor rectangle updates so CJK/emoji candidate popups track the caret.</td></tr>
            <tr><td><code>wl_data_device_manager</code> + <code>zwp_primary_selection_device_manager_v1</code></td><td>Copy/paste clipboard, Linux middle-click primary selection, and cross-app drag-and-drop with live compositor drag icon surfaces.</td></tr>
            <tr><td><code>zwp_linux_dmabuf_v1</code> + <code>wp_linux_drm_syncobj_manager_v1</code></td><td>Zero-swapchain Vulkan DMA-BUF buffer import and explicit timeline synchronization.</td></tr>
          </tbody>
        </table>
      `;
    }
  });

  V.push({
    num: 10,
    id: "linux-portals-tray",
    group: "Platforms & Kits",
    shortTitle: "XDG Portals & System Tray",
    title: "Linux XDG Desktop Portals, System Tray & D-Bus Integration",
    files: ["src/portal_linux.odin", "src/portal_tray_menu_linux.odin"],
    summary: "Direct D-Bus communication with org.freedesktop.portal (FileChooser, ColorPicker, live Settings color-scheme watcher, OpenURI) and StatusNotifierItem + DBusMenu tray icons.",
    keywords: "dbus portal xdg FileChooser ColorPicker Settings OpenURI dark mode StatusNotifierItem DBusMenu tray",
    render(R) {
      return `
        <h2>Why Direct XDG Portals Instead of GTK/Qt Dialog Dependencies</h2>
        <p>Linking GTK or Qt just to show a file picker drags in hundreds of megabytes of dependencies and fails inside Flatpaks/AppImages. Instead, <code>src/portal_linux.odin</code> speaks directly to <code>org.freedesktop.portal.Desktop</code> over the user's session D-Bus (<code>libdbus-1</code>), so apps automatically get the user's native KDE Dolphin or GNOME Files dialog with zero GUI toolkit dependencies:</p>
        <ul>
          <li><strong><code>FileChooser</code> (<code>open_file_dialog</code> / <code>save_file_dialog</code>):</strong> Dispatches <code>OpenFile</code> / <code>SaveFile</code> asynchronously on a worker thread and listens for the portal <code>Response</code> signal, returning accepted file paths cleanly on the next <code>poll_file_dialog()</code> call.</li>
          <li><strong><code>ColorPicker</code>:</strong> Invokes the compositor's native eyedropper via <code>org.freedesktop.portal.Screenshot.PickColor</code>.</li>
          <li><strong><code>Settings</code> Live Theme Watcher:</strong> Reads <code>org.freedesktop.appearance.color-scheme</code> on startup and subscribes to <code>SettingChanged</code> D-Bus signals so switching system Dark/Light mode updates Sati's <code>.System</code> theme instantaneously.</li>
          <li><strong><code>OpenURI</code>:</strong> Launches URLs/files safely in the user's default browser/handler without spawning shell commands.</li>
        </ul>

        <h2>System Tray &amp; DBusMenu (<code>src/portal_tray_menu_linux.odin</code>)</h2>
        <p>Exports a standard KDE/Freedesktop <code>org.kde.StatusNotifierItem</code> object plus <code>com.canonical.dbusmenu</code> hierarchy over D-Bus, supporting custom RGBA tray icons, tooltips, checked/disabled menu items, separators, submenus, and live menu revision updates (<code>LayoutUpdated</code>).</p>
      `;
    }
  });

  V.push({
    num: 11,
    id: "windows-backend",
    group: "Platforms & Kits",
    shortTitle: "Windows Native Backend",
    title: "Windows Native Backend (Win32, DirectComposition, OLE DnD & Portals)",
    files: ["src/platform/win32_windows.odin", "src/platform/win32_extra_windows.odin", "src/platform/presenter_windows.odin", "src/platform/dcomp_presenter_windows.odin", "src/platform/dnd_windows.odin", "src/portal_windows.odin", "src/app_windows.odin"],
    summary: "How Sati runs natively on Windows with PerMonitorV2 DPI, Win32 message loop, DirectComposition Vulkan sharing, DirectWrite typography, OLE drag-and-drop, and native dialogs.",
    keywords: "win32 windows DirectComposition dcomp OLE drag drop PerMonitorV2 DirectWrite Shell_NotifyIcon COM",
    render(R) {
      return `
        <h2>Zero-Dependency Native Win32 Architecture</h2>
        <ul>
          <li><strong>Windowing &amp; DPI (<code>win32_windows.odin</code>):</strong> Registers native Win32 window classes with PerMonitorV2 DPI awareness, custom <code>WM_NCHITTEST</code> support (enabling borderless custom titlebars with native Aero Snap), raw mouse/pen/touch input, and Win32 IME (<code>WM_IME_COMPOSITION</code> / <code>ImmSetCompositionWindow</code>).</li>
          <li><strong>Presentation:</strong> Uses DirectComposition + <code>VK_KHR_external_memory_win32</code> (<code>vk_dcomp_windows.odin</code> + <code>dcomp_presenter_windows.odin</code>) for Vulkan, and a fast DIB-section presenter (<code>presenter_windows.odin</code>) for CPU fallback. Also persists Vulkan pipeline caches across launches (<code>vk_pipeline_cache_windows.odin</code>).</li>
          <li><strong>OLE Drag-and-Drop (<code>dnd_windows.odin</code>):</strong> Full COM <code>IDropTarget</code> / <code>IDropSource</code> / <code>IDataObject</code> implementation for dragging files and text into and out of Sati windows.</li>
          <li><strong>Native Dialogs &amp; Tray (<code>portal_windows.odin</code>):</strong> Native Win32 Common Item Dialogs (<code>IFileOpenDialog</code> / <code>IFileSaveDialog</code>), color pickers, <code>ShellExecuteW</code>, and <code>Shell_NotifyIconW</code> system tray menus.</li>
        </ul>
      `;
    }
  });

  V.push({
    num: 12,
    id: "android-backend",
    group: "Platforms & Kits",
    shortTitle: "Android & Java Bridge",
    title: "Android Native Backend, Vulkan Swapchain & Java Bridge",
    files: ["src/platform/android_linux.odin", "src/platform/android_input.odin", "src/renderer/vk_android_linux.odin", "src/app_android_linux.odin", "src/accessibility.odin", "src/android_bridge/java/org/sati/SatiActivity.java", "src/android_bridge/java/org/sati/SatiTextBridge.java", "src/android_bridge/java/org/sati/SatiSelectionOverlay.java", "src/android_bridge/java/org/sati/SatiAccessibilityView.java"],
    summary: "Single UI-thread Choreographer architecture (matching Jetpack Compose), Vulkan VK_KHR_android_surface with MAILBOX, unbuffered touch dispatch, JNI text/IME/Magnifier/TextClassifier bridge, SAF, Back interception, and opt-in 120Hz.",
    keywords: "android jni Choreographer SatiActivity SatiTextBridge SatiSelectionOverlay SatiAccessibilityView Magnifier TextClassifier MAILBOX requestUnbufferedDispatch set_preferred_refresh_rate SAF Back",
    render(R) {
      return `
        <h2>Single UI-Thread <code>Choreographer</code> Architecture (Why Not NativeActivity?)</h2>
        <p>Android's legacy <code>NativeActivity</code> runs native code on a separate thread from the Android UI thread, forcing awkward synchronization with Java IME, <code>Magnifier</code>, <code>ActionMode</code>, <code>TextClassifier</code>, and SAF file pickers. Inspired by Jetpack Compose Multiplatform, Sati runs directly on Android's UI thread inside <code>SatiActivity</code>:</p>
        <ul>
          <li><strong>Event-driven <code>Choreographer</code>:</strong> Touch, key, Back, insets, and native dialog callbacks enqueue events and call <code>scheduleFrame()</code>, which posts a single <code>Choreographer.FrameCallback</code> that invokes Odin's <code>step_frame()</code>. When idle, zero callbacks are posted. When <code>step_frame()</code> sees <code>redraw_frames &gt; 0 || frame_wake_at_ns != 0 || frame_retry_at_ns != 0</code>, it keeps <code>Choreographer</code> ticking smoothly for animations and spinners!</li>
          <li><strong>Zero-lag Drag Dispatch:</strong> <code>SatiSurfaceView</code> calls <code>requestUnbufferedDispatch(event)</code> on <code>ACTION_DOWN</code> so Android delivers every raw touch move immediately instead of batching until the next vsync.</li>
          <li><strong>Vulkan Presentation (<code>vk_android_linux.odin</code>):</strong> Renders straight onto <code>SatiSurfaceView</code>'s <code>ANativeWindow</code> via <code>VK_KHR_android_surface</code>, preferring <code>VK_PRESENT_MODE_MAILBOX_KHR</code> (or <code>minImageCount = caps.minImageCount</code>) so SurfaceFlinger always displays the newest frame instead of queuing 2–3 stale frames. Rendering directly onto the View surface also enables Android's hardware <code>Magnifier</code> loupe to capture live rendered pixels!</li>
          <li><strong>Opt-in High Refresh Rate:</strong> Apps remain power-friendly by default; calling <code>sati.set_preferred_refresh_rate(120)</code> configures <code>Surface.setFrameRate(..., FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)</code> and <code>WindowManager.LayoutParams.preferredDisplayModeId</code> on Android 11+.</li>
        </ul>

        <h2>The 4 Java Bridge Classes (<code>src/android_bridge/java/org/sati/</code>)</h2>
        <ul>
          <li><strong><code>SatiActivity.java</code>:</strong> Hosts <code>SatiSurfaceView</code>, Choreographer loop, touch/mouse/stylus/S-Pen <code>PointerIcon</code>, hardware dead-key combining, window/IME insets, SAF <code>ACTION_OPEN_DOCUMENT</code> / <code>ACTION_CREATE_DOCUMENT</code>, haptics, and Android 13+ <code>OnBackInvokedCallback</code> (calling <code>nativeOnBackPressed() + scheduleFrame()</code>).</li>
          <li><strong><code>SatiTextBridge.java</code>:</strong> Full <code>BaseInputConnection</code> supporting Gboard/Samsung Keyboard swipe/autocorrect/composing spans, <code>ExtractedText</code>, cursor/selection sync, <code>TextClassifier</code> smart selection &amp; smart actions, and hardware <code>Magnifier</code>.</li>
          <li><strong><code>SatiSelectionOverlay.java</code>:</strong> Native teardrop selection handles &amp; floating Cut/Copy/Paste/Select All ActionMode toolbar positioned directly from Odin layout bounds.</li>
          <li><strong><code>SatiAccessibilityView.java</code> + <code>src/accessibility.odin</code>:</strong> Virtual TalkBack accessibility node tree exported from Sati's completed layout tree.</li>
        </ul>
      `;
    }
  });

  V.push({
    num: 13,
    id: "svg-engine",
    group: "Platforms & Kits",
    shortTitle: "Qt-Ported SVG Engine",
    title: "Qt-Ported SVG Path & Document Rasterizer",
    files: ["src/svg.odin", "src/svg_doc.odin"],
    summary: "Idiomatic Odin 1:1 port of Qt's SVG path grammar, Bezier/elliptical-arc tessellation, anti-aliased scanline winding rasterizer, and full SVG document parser.",
    keywords: "svg path bezier arc scanline winding non-zero even-odd load_svg load_svg_layers svg_doc",
    render(R) {
      return `
        <h2>Why Sati Includes Its Own SVG Engine</h2>
        <p>Apps need crisp icons (like Material Design <code>@mdi/js</code> paths) and vector backgrounds/illustrations (like Keybr's 37-path hand overlays and SVG theme backgrounds) at arbitrary DPI without shipping massive PNG sprite sheets or pulling in <code>librsvg</code> / Cairo.</p>
        <ul>
          <li><strong>Full Path Grammar (<code>src/svg.odin</code>):</strong> Parses all SVG 1.1 path commands (<code>M/m</code>, <code>L/l</code>, <code>H/h</code>, <code>V/v</code>, <code>C/c</code>, <code>S/s</code>, <code>Q/q</code>, <code>T/t</code>, <code>A/a</code>, <code>Z/z</code>), converting elliptical arcs to center parameterization and adaptively flattening cubic/quadratic Beziers to sub-pixel tolerance.</li>
          <li><strong>Anti-Aliased Scanline Rasterizer:</strong> Computes exact analytical edge coverage with both <code>NonZero</code> and <code>EvenOdd</code> fill rules, plus miter/round/bevel stroke expansion.</li>
          <li><strong>Full SVG Document Support (<code>src/svg_doc.odin</code>):</strong> Parses XML <code>&lt;svg&gt;</code>, <code>&lt;g&gt;</code>, <code>&lt;path&gt;</code>, <code>&lt;rect&gt;</code>, <code>&lt;circle&gt;</code>, <code>&lt;ellipse&gt;</code>, <code>&lt;polygon&gt;</code>, <code>&lt;polyline&gt;</code>, <code>&lt;line&gt;</code>, <code>viewBox</code>, affine <code>transform</code> matrices, fills, strokes, and opacity — rasterizing directly into a reusable <code>Image_Handle</code> uploaded once to CPU/Vulkan texture memory.</li>
        </ul>
      `;
    }
  });

  V.push({
    num: 14,
    id: "widgets-and-kde",
    group: "Platforms & Kits",
    shortTitle: "Widgets, Motion & Design Kits",
    title: "Built-in Widgets, Motion, 2D Transforms & Standalone Design Kits",
    files: ["src/widgets.odin", "src/animation.odin", "src/locale.odin", "src/widgets/kde/", "src/widgets/material/", "src/widgets/adwaita/"],
    summary: "How Sati's core widgets, virtualized collections, easing/keyframe/spring animations, 2D visual transforms, locale formatting, and standalone KDE Breeze, Material 3 Expressive, and Libadwaita widget kits are engineered.",
    keywords: "widgets virtual_list table tree popover modal animation spring easing keyframe cubic_bezier transform_2d rotate scale translate locale kde material adwaita breeze qt parity",
    render(R) {
      return `
        <h2>Built-in Core Widgets (<code>src/widgets.odin</code>)</h2>
        <p>Sati's built-in widget library provides theme-aware, keyboard-accessible, touch-friendly controls built purely on Sati's own primitives (<code>open_box</code>, <code>interact</code>, <code>configure_box</code>, <code>element_state</code>, <code>focus_scope</code>, and SDF paint commands):</p>
        <ul>
          <li><strong>Controls:</strong> <code>button</code>, <code>icon_button</code>, <code>checkbox</code>, <code>toggle</code>, <code>slider</code>, <code>range_slider</code>, <code>radio_group</code>, <code>segmented_control</code>, <code>tabs</code>, <code>disclosure</code>, <code>splitter</code>, <code>progress</code>, <code>progress_circle</code>, <code>spinner</code>, <code>badge</code>, <code>chip</code>, <code>color_picker</code>.</li>
          <li><strong>Inputs:</strong> <code>text_input</code> (with transparent selected-text external drag-and-drop), <code>selectable_text</code>, <code>search_input</code>, <code>number_input</code>, <code>dropdown</code>, <code>picker</code>.</li>
          <li><strong>Virtualized Collections (O(visible) cost):</strong> <code>scroll_pane</code>, <code>virtual_list</code>, <code>table</code> (sortable columns + touch-slopped column resize handles), and <code>tree</code> (expandable hierarchies).</li>
          <li><strong>Overlays:</strong> <code>popover</code>, <code>modal</code>, <code>dialog</code>, <code>context_menu</code> (right-click + non-text touch long-press), <code>tooltip</code>, <code>toast_stack</code>, <code>banner</code>.</li>
        </ul>

        <h2>Motion, Keyframes &amp; 2D Visual Transforms (<code>src/animation.odin</code>, <code>Transform_2D</code>)</h2>
        <p>Provides <code>animate_f32</code>, <code>animate_bool</code>, <code>animate_vec2</code>, <code>animate_color</code>, analytical physics springs (<code>step_spring</code> / <code>animate_spring_f32</code>), CSS/Material cubic-bezier easing curves (<code>Easing</code>, <code>Cubic_Bezier</code>, <code>eval_cubic_bezier</code>, <code>eval_easing</code>, <code>animate_eased</code>), and multi-stop keyframe timelines (<code>Keyframe</code>, <code>Keyframe_Mode</code>: <code>.Once</code> / <code>.Loop</code> / <code>.Ping_Pong</code>, <code>animate_keyframes</code>). Every active animation calls <code>request_frame(ctx)</code> until settled, then drops back to 0% idle CPU, and respects OS <code>reduced_motion</code>.</p>
        <p><code>Rich_Box_Config.transform = sati.Transform_2D{translate, scale, rotate, origin}</code> applies visual-only 2D affine transforms (without reflowing siblings) by isolating the element subtree into a <code>Paint_Layer</code> and applying an inverse 2&times;2 matrix + analytic edge AA in both Vulkan (<code>paint_tiles.comp</code> <code>CMD_FLAG_TRANSFORMED</code>) and CPU (<code>blit_layer_transformed</code>).</p>

        <h2>Locale Engine (<code>src/locale.odin</code>)</h2>
        <p>Formats dates, times, weekday/month names, and decimal separators per locale.</p>

        <h2>Standalone Design System Kits (<code>src/widgets/</code>)</h2>
        <ul>
          <li><strong>KDE Breeze / Qt 6.12 (<code>src/widgets/kde/</code>):</strong> <code>kde_button</code>, <code>kde_tool_button</code>, <code>kde_check</code> (tri-state), <code>kde_radio</code>, <code>kde_tabs</code>, <code>kde_slider</code>, <code>kde_dial</code>, <code>kde_spin_box</code>, <code>kde_combo_box</code>, <code>kde_date_edit</code>, <code>kde_password_field</code>, <code>kde_rating</code>, <code>kde_color_plane</code>, <code>kde_menu_bar</code>, <code>kde_splitter</code>, <code>kde_busy_indicator</code> (22 unit tests).</li>
          <li><strong>Material Design 3 &amp; M3 Expressive (<code>src/widgets/material/</code>):</strong> HCT dynamic color engine + <code>Contrast_Level</code> (Standard/Medium/High), morphing expressive buttons &amp; button groups, split button, FAB (Small/Regular/Medium/Large/Extended) &amp; FAB menu, wavy progress &amp; GPU SDF <code>loading_indicator</code>, floating &amp; docked toolbars, M3 2024+ sliders (continuous/discrete/centered/vertical/range), standalone &amp; exposed dropdown menus, plain &amp; rich tooltips, calendar date/range picker, draggable analog clock time picker, modal &amp; standard navigation drawer, bottom app bar, search bar &amp; search view, multi-browse carousel, pull-to-refresh, modal &amp; standard bottom/side sheets with interactive drag handles, dialogs &amp; full-screen dialogs.</li>
          <li><strong>GNOME Libadwaita HIG 1.6/1.7 (<code>src/widgets/adwaita/</code>):</strong> System accent palettes, symbolic SVG icon loader (<code>icons.odin</code>), header bars, view switchers, toggle groups, split buttons, boxed preferences groups/rows (<code>action_row</code>, <code>switch_row</code>, <code>combo_row</code>, <code>spin_row</code>, <code>entry_row</code>, <code>password_entry_row</code>, <code>expander_row</code>, <code>button_row</code>), avatars, search entry, banners, toasts, status pages, alert dialogs, and bottom sheets with interactive drag handles.</li>
        </ul>
      `;
    }
  });
})();
