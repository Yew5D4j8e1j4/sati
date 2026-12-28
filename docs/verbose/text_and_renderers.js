// Pillar 2 (Chapters 5-8): Text/Fonts/IME, CPU Tile Rasterizer, Vulkan Compute + Shaders, Zero-Swapchain DMA-BUF & DComp
(function () {
  const V = window.SATI_DOCS.verbose;

  V.push({
    num: 5,
    id: "text-and-fonts",
    group: "Text & Renderers",
    shortTitle: "Text, Shaping & IME",
    title: "Typography, Shaping, Glyph Atlas & Rich Text Editing",
    files: ["src/font.odin", "src/font_cpu_linux.odin", "src/font_cpu_windows.odin", "src/font_dwrite_windows.odin", "src/font_colr_windows.odin", "src/text_edit.odin", "src/rich_blocks.odin"],
    summary: "How Sati shapes text with HarfBuzz/DirectWrite, rasterizes and caches glyphs in CPU & GPU atlases, handles UTF-8 grapheme/word editing, undo stacks, rich spans, and IME composition.",
    keywords: "font harfbuzz freetype directwrite colr cpal glyph atlas text cache fallback text_edit ime preedit composition undo selection magnifier rich_blocks",
    render(R) {
      return `
        <h2>Dual-Engine Native Typography (Zero SDL3_ttf)</h2>
        <p>Sati abstracts text measurement, shaping, and glyph rasterization behind <code>Text_Backend</code> (<code>src/font.odin</code>) with two platform-native engines:</p>
        <ul>
          <li><strong>Linux &amp; Android (<code>src/font_cpu_linux.odin</code>):</strong> Calls C <strong>HarfBuzz</strong> (<code>hb_shape</code>) for full OpenType ligatures, kerning, bidirectional runs, and complex scripts, paired with <strong>FreeType</strong> (<code>FT_Load_Glyph</code> / <code>FT_Render_Glyph</code>) for hinted grayscale and color (SBIX/CBDT/COLR) bitmap rasterization. On Android, Sati links static cross-compiled <code>libharfbuzz.a</code> + <code>libfreetype.a</code> directly into the app <code>.so</code> — eliminating JNI round-trips during text layout/shaping for 10–20× faster text frames.</li>
          <li><strong>Windows (<code>src/font_dwrite_windows.odin</code>, <code>font_cpu_windows.odin</code>, <code>font_colr_windows.odin</code>, <code>font_fallback_windows.odin</code>):</strong> Uses native <strong>DirectWrite</strong> for system font discovery, fallback chains, shaping, and COLR/CPAL multi-layer color emoji rendering.</li>
        </ul>

        <h2>Text Measurement Cache &amp; Glyph Atlas</h2>
        <p>Immediate-mode UIs re-declare every visible label every frame, so naive per-frame shaping would dominate CPU time. Sati solves this at two layers:</p>
        <ol>
          <li><strong>Shaped Run Cache (<code>src/font.odin</code>):</strong> Caches shaped glyph arrays and bounding boxes keyed by <code>(font, pixel_size, text_hash)</code> so repeated strings skip HarfBuzz/DirectWrite completely on steady-state frames.</li>
          <li><strong>Multi-Page Glyph Atlas (CPU &amp; Vulkan):</strong> Rasterized glyph bitmaps are shelf-packed into <code>1024×1024</code> atlas pages (<code>VK_ATLAS_PAGE_PX = 1024</code>, separate monochrome alpha and RGBA color emoji pages). Newly rasterized glyphs are queued in <code>atlas_uploads</code> and uploaded via a single staging-buffer copy at the start of the Vulkan command buffer; subsequent frames sample the cached atlas texture directly.</li>
        </ol>

        <h2>Text Editing Engine (<code>src/text_edit.odin</code> &amp; <code>src/rich_blocks.odin</code>)</h2>
        <p><code>text_input</code> and <code>selectable_text</code> share a unified editing kernel that operates directly on the caller's UTF-8 <code>[dynamic]u8</code> buffer:</p>
        <ul>
          <li><strong>UTF-8 &amp; Grapheme Safety:</strong> Caret movement, Backspace/Delete, word navigation (Ctrl+Left/Right), and double-click word selection never split multi-byte UTF-8 code points.</li>
          <li><strong>IME Composition Isolation:</strong> Active preedit/composition text is tracked on <code>state.text_edit.composition</code> tagged with its owning <code>Element_ID</code> — ensuring preedit text can never bleed into an unfocused input when switching fields.</li>
          <li><strong>Undo / Redo &amp; Coalescing:</strong> Sequential typed characters coalesce into natural undo steps while preserving selection anchors; per-field undo history can be suspended and resumed when focus moves between editors (<code>suspended_undo</code>).</li>
          <li><strong>Mobile Selection &amp; Magnifier:</strong> On Android, Sati publishes live caret/selection anchor coordinates and surrounding text to <code>SatiTextBridge</code> and <code>SatiSelectionOverlay</code>, driving native teardrop handles, floating Cut/Copy/Paste/Smart-Action toolbars, and Android's hardware <code>Magnifier</code> loupe on long-press drag.</li>
        </ul>
      `;
    }
  });

  V.push({
    num: 6,
    id: "cpu-renderer",
    group: "Text & Renderers",
    shortTitle: "CPU Tile Rasterizer",
    title: "CPU Tile Rasterizer & Dirty-Rect Architecture",
    files: ["src/renderer/cpu.odin", "src/renderer_backend.odin"],
    summary: "How Sati's CPU backend achieves high frame rates via spatial tile hashing, incremental damage rects, Qt-style front-buffer copy-back, analytical SDF shapes, and separable Gaussian blurs.",
    keywords: "cpu renderer dirty rects tile hash cpu_compute_dirty_rects finalizeBackBuffer SDF shadow cpu_gaussian_blur_argb backdrop_blur",
    render(R) {
      return `
        <h2>Why Sati Has a First-Class CPU Renderer</h2>
        <p>Even though Sati defaults to Vulkan iGPU, a high-quality CPU renderer is essential for headless automated tests, virtual machines/containers without Vulkan ICDs, software fallback, and exact pixel-reference validation against Vulkan shaders. <code>src/renderer/cpu.odin</code> implements 1:1 visual parity with <code>paint_tiles.comp</code>.</p>

        <h2>Dirty-Rect Tile Hashing &amp; Front-Buffer Copy-Back</h2>
        <p>Rasterizing 1440×900×4 bytes (~5 MB) every frame on the CPU when only a blinking caret or one button changed wastes ~99% of CPU work. Sati's CPU backend avoids full-frame repaints using two cooperating mechanisms:</p>
        <ol>
          <li><strong>Spatial Command Hashing (<code>cpu_compute_dirty_rects</code>):</strong> Divides the viewport into a fixed tile grid and hashes every <code>Render_Command</code> intersecting each tile. Tiles whose hash matches the previous frame are skipped completely. Adjacent dirty tiles coalesce into minimal <code>damage_clips</code>.</li>
          <li><strong>Front-Buffer Copy-Back (<code>cpu_backend_render</code> in <code>src/renderer_backend.odin</code>):</strong> Wayland SHM uses double/triple buffering, meaning the newly acquired back buffer may be 1–2 frames stale on regions that changed last frame (<code>slot_dirty_dmg</code>). Mirroring Qt's <code>QWaylandShmBackingStore::finalizeBackBuffer</code>, Sati simply <code>memcpy</code>s unchanged stale pixels from the front buffer instead of re-rasterizing them, and reports exact damage rectangles via <code>wl_surface_damage_buffer</code>.</li>
        </ol>

        <h2>Analytical SDF Primitives &amp; CPU Blur</h2>
        <ul>
          <li><strong>1:1 Math with Vulkan:</strong> Rounded rectangles, borders, circles, rings, arcs, triangles, diamonds, and analytical rounded-rect shadows (<code>cpu_prepare_blurred_rect</code>) use the exact same signed-distance formulas as <code>paint_tiles.comp</code>.</li>
          <li><strong>2-Pass Separable Gaussian (<code>cpu_gaussian_blur_argb</code>):</strong> Used for <code>backdrop_blur</code> and blurred alpha barriers. Performs a horizontal pass into a pooled scratch buffer followed by a vertical pass, clamping kernel radius to <code>ceil(sigma * 3)</code> (max 64). Because this is scalar per-pixel on CPU, large frosted-glass panels are dramatically faster on the Vulkan iGPU backend.</li>
        </ul>
      `;
    }
  });

  V.push({
    num: 7,
    id: "vulkan-compute",
    group: "Text & Renderers",
    shortTitle: "Vulkan Compute & Shaders",
    title: "Vulkan Compute Renderer, Tile Binning & GPU Shaders",
    files: ["src/renderer/vk_core.odin", "src/renderer/vk_shared.odin", "src/renderer/vk_collect.odin", "src/renderer/vk_painter.odin", "src/renderer/shaders/bin_coarse.comp", "src/renderer/shaders/bin_fine.comp", "src/renderer/shaders/paint_tiles.comp", "src/renderer/shaders/backdrop_blur.comp"],
    summary: "Why Sati uses a 3-stage Vulkan compute tile rasterizer instead of traditional triangle meshes, how iGPU device scoring works, tile-hash caching, and GPU 2-pass separable Gaussian backdrop blur.",
    keywords: "vulkan compute shader bin_coarse bin_fine paint_tiles backdrop_blur iGPU integrated discrete tile hash indirect dispatch VK_HEADROOM_ALIGN",
    render(R) {
      return `
        <h2>Why a Compute Tile Rasterizer Instead of Vertex/Fragment Pipelines?</h2>
        <p>Traditional 2D UI renderers built on rasterization pipelines suffer from constant pipeline state switches (solid rect vs gradient vs glyph vs image vs clip stencil vs shadow), expensive MSAA/stencil-mask management for nested rounded clips, and overdraw on overlapping panels. Sati's Vulkan renderer replaces the entire graphics pipeline with a <strong>3-stage compute tile rasterizer</strong>:</p>
        <ol>
          <li><strong><code>bin_coarse.comp</code> (128×128 px coarse tiles):</strong> Tests every <code>GPU_Command</code> bounding box against 128px coarse tiles in parallel, emitting compact 32-bit bitmasks (<code>coarse_buf</code>) of commands touching each coarse region.</li>
          <li><strong><code>bin_fine.comp</code> (16×16 px fine tiles):</strong> Each workgroup scans only the bit-flagged commands for its parent coarse tile, builds the exact ordered command list for its 16×16 tile (<code>tile_list_buf</code>), and computes a deterministic <strong>per-tile content hash</strong> (<code>tile_hash_buf</code>). If a tile's hash matches the previous frame and <code>cache_ok</code> is true, that tile is <em>not</em> appended to <code>dirty_tile_buf</code>! Finally, <code>bin_fine</code> atomically increments <code>indirect_buf.x</code> so the paint stage dispatches <strong>only dirty tiles</strong>.</li>
          <li><strong><code>paint_tiles.comp</code> (Indirect Dispatch):</strong> Runs <code>vkCmdDispatchIndirect</code> strictly over dirty 16×16 tiles. Each pixel thread evaluates commands front-to-back with early-out at opaque coverage (<code>acc.a &gt;= 0.999</code>), handling rounded rects, arbitrary gradients, SDF strokes/arcs/circles, glyph atlas sampling, offscreen layers, nested alpha barriers (up to depth 4), and analytical closed-form shadows in a single uber-pass with zero render-pass restarts!</li>
        </ol>

        <h2>iGPU-First Device Selection (<code>src/renderer/vk_core.odin</code>)</h2>
        <p>On hybrid laptops (e.g., AMD Radeon 760M iGPU + NVIDIA RTX 4050 dGPU), naively preferring <code>DISCRETE_GPU</code> wakes the dGPU from D3cold on every GUI app launch, spiking idle power by 10–20W. Sati defaults to <code>GPU_Preference.Integrated</code> (scoring <code>INTEGRATED_GPU = 100</code>, <code>DISCRETE_GPU = 50</code>) and scores <code>.Default</code> as <code>INTEGRATED_GPU = 90</code> vs <code>DISCRETE_GPU = 80</code> — giving full hardware shader acceleration on the iGPU while keeping the dGPU asleep unless an app explicitly requests <code>.Discrete</code>.</p>

        <h2>Chunk Splitting &amp; GPU 2-Pass Separable Gaussian <code>backdrop_blur.comp</code></h2>
        <p><code>backdrop_blur</code> must read pixels that were already painted <em>behind</em> the frosted-glass box. Rather than doing a full-screen copy or CPU readback, Sati splits the Vulkan command stream at each <code>Paint_Backdrop_Blur</code> boundary:</p>
        <ol>
          <li><code>vk_collect.odin</code> attaches a <code>GPU_Backdrop_Blur_Op</code> (clipped pixel region, box shape, corner radii, scaled <code>sigma</code>) to the current <code>GPU_Painter_Chunk</code> and starts a new chunk for subsequent foreground commands.</li>
          <li>In <code>vk_painter.odin</code>, once <code>paint_tiles.comp</code> finishes the background chunk, Sati lazily allocates <code>p.blur_scratch</code> (only when blur is actually used!) and runs <code>backdrop_blur.comp</code> twice over the tight region:
            <ul>
              <li><strong>Pass 0 (Horizontal):</strong> Reads <code>output_image</code> → writes horizontally blurred pixels into <code>blur_scratch</code> across <code>[x0..x1, y0-rad..y1+rad]</code>.</li>
              <li><strong>Pass 1 (Vertical + SDF Mask):</strong> Reads <code>blur_scratch</code> → evaluates exact anti-aliased rounded-rect SDF coverage and writes blurred pixels back into <code>output_image</code> only inside the box.</li>
            </ul>
          </li>
          <li>The next chunk runs <code>paint_tiles.comp</code> with <code>params.flags.z = 1</code> (blend over existing <code>output_image</code> pixels), compositing the translucent panel tint, borders, and text directly over the GPU-blurred background.</li>
        </ol>

        <h2>256px Headroom Alignment &amp; Deferred Resource Retirement</h2>
        <p><code>output_image</code> and <code>blur_scratch</code> allocate dimensions rounded up to multiples of <code>VK_HEADROOM_ALIGN = 256</code> pixels. Resizing a window smoothly within that 256px cushion triggers <strong>zero GPU image reallocations</strong>. When a buffer or image must grow, <code>vk_retire_shared()</code> pushes the old Vulkan object onto <code>retired_resources</code> tagged with the current GPU timeline point and destroys it only once the GPU has passed that point — completely eliminating <code>vkDeviceWaitIdle()</code> stalls.</p>
      `;
    }
  });

  V.push({
    num: 8,
    id: "zero-swapchain",
    group: "Text & Renderers",
    shortTitle: "Why No Swapchain & DMA-BUF",
    title: "Zero-Swapchain Presentation: Wayland DMA-BUF, Explicit Sync & Win32 DComp",
    files: ["src/renderer/vk_dmabuf_linux.odin", "src/renderer/vk_dmabuf_ready_linux.odin", "src/renderer/vk_dcomp_windows.odin", "src/platform/dcomp_presenter_windows.odin"],
    summary: "Why Sati deliberately avoids VkSwapchainKHR on desktop Linux and Windows, and how the 5-slot DMA-BUF ring, DRM syncobj timelines, incremental stale-rect blitting, and Win32 DirectComposition work.",
    keywords: "no swapchain VkSwapchainKHR dmabuf zwp_linux_dmabuf_v1 explicit sync wp_linux_drm_syncobj_v1 timeline semaphore stale_rects DirectComposition dcomp",
    render(R) {
      return `
        <h2>Why Sati Does NOT Use <code>VkSwapchainKHR</code> on Desktop</h2>
        <p><code>VkSwapchainKHR</code> was designed for fullscreen games, not resizable desktop GUI windows. On Wayland and Windows desktop compositors, <code>VkSwapchainKHR</code> creates four severe problems:</p>
        <ul>
          <li><strong>Resize stalls &amp; flicker:</strong> Every single pixel change during an interactive window drag triggers <code>VK_ERROR_OUT_OF_DATE_KHR</code>, forcing <code>vkDeviceWaitIdle()</code> + full swapchain teardown and recreation.</li>
          <li><strong>Forced full-frame redraws &amp; opaque FIFO queuing:</strong> Swapchain drivers often queue 2–3 frames internally in FIFO mode (adding 33–50ms of drag lag) and hide buffer age/damage ownership.</li>
          <li><strong>No headroom pooling:</strong> You cannot keep a 256px-aligned GPU image and present a sub-rectangle of it via <code>wp_viewporter</code>.</li>
          <li><strong>Fragile multi-driver quirks:</strong> NVIDIA/AMD/Intel WSI layers diverge wildly on Wayland resize synchronization and alpha premultiplication.</li>
        </ul>
        <p><em>(Note: Android IS the one platform where SurfaceFlinger mandates <code>VK_KHR_android_surface</code> + <code>VkSwapchainKHR</code>, so <code>src/renderer/vk_android_linux.odin</code> uses it there with <code>VK_PRESENT_MODE_MAILBOX_KHR</code> preferred.)</em></p>

        <h2>How Sati's 5-Slot Wayland DMA-BUF Ring Works</h2>
        <div class="widget-box" id="widget-dmabuf-ring">
          <div class="widget-title">Interactive 5-Slot Zero-Swapchain DMA-BUF Ring</div>
          <div class="widget-sub">Step through frame submissions, compositor releases, and window resizes to see how Sati avoids <code>vkDeviceWaitIdle()</code> and tracks per-slot incremental damage.</div>
          <div class="widget-controls">
            <button class="widget-btn" data-ring-act="submit">Submit Frame</button>
            <button class="widget-btn" data-ring-act="release">Compositor Release Slot</button>
            <button class="widget-btn" data-ring-act="resize">Toggle Resize (+70px inside 256px headroom)</button>
          </div>
          <div id="dmabuf-slots" class="ring-slots"></div>
          <div id="dmabuf-log" class="stage-detail"></div>
        </div>

        <ol>
          <li><strong>DMA-BUF Export (<code>vk_dmabuf_linux.odin</code>):</strong> Sati allocates <code>VK_DMABUF_RING_SLOTS = 5</code> Vulkan images with <code>VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT</code> (and DRM modifiers negotiated directly with the compositor's <code>zwp_linux_dmabuf_v1</code> feedback), exports their Linux file descriptors via <code>vkGetMemoryFdKHR</code>, and wraps each as a Wayland <code>wl_buffer</code>.</li>
          <li><strong>Explicit Sync via <code>wp_linux_drm_syncobj_v1</code>:</strong> Instead of implicit kernel fence stalls, Sati exports a DRM syncobj timeline fd per slot. On submit, Vulkan signals timeline point <code>acq_pt</code> when the compute + blit finishes and hands <code>(acquire_timeline, acq_pt)</code> + <code>(release_timeline, rel_pt)</code> to the Wayland compositor. The compositor reads the DMA-BUF the microsecond the GPU finishes and signals <code>rel_pt</code> when it no longer needs the buffer.</li>
          <li><strong>Incremental Damage Blits (<code>vk_build_slot_blits</code>):</strong> Because <code>output_image</code> persists across frames, Sati only blits the current frame's <code>damage_rects</code> PLUS any <code>stale_rects</code> accumulated on the chosen ring slot since it was last presented, then attaches exact <code>wl_surface_damage_buffer</code> rects to the Wayland commit.</li>
          <li><strong>Isolated Per-Slot Command Buffers &amp; Descriptor Pools:</strong> Each of the 5 slots owns its own <code>VK_Frame_Resources</code> (command buffer, fence, descriptor pool, cmd/aux/params/staging buffers), so up to 3 frames can be in flight simultaneously with zero CPU/GPU data races.</li>
        </ol>

        <h2>Windows Equivalent: DirectComposition + External Memory</h2>
        <p>On Windows (<code>src/renderer/vk_dcomp_windows.odin</code> + <code>src/platform/dcomp_presenter_windows.odin</code>), Sati uses the exact same zero-swapchain architecture: Vulkan exports shared D3D11/DXGI handles via <code>VK_KHR_external_memory_win32</code> into a DirectComposition visual tree, enabling tear-free, per-pixel transparent, flicker-free resizing without <code>VkSwapchainKHR</code>.</p>
      `;
    }
  });
})();
