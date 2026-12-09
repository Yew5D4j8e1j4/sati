# Card canvas

Run `./build.nu run --card_canvas` from the repository root. Scroll to zoom around the pointer, drag to pan, or click to send a colour wave from that spot. Waves also start on their own.

The desktop demo draws a fullscreen triangle through SDL_GPU. The fragment shader uses each cell’s world coordinate to determine its identity and the current time to evaluate its switch, slider and three-digit readout. Panning or zooming back to a card reveals the same card at its current point in the animation.

As controls become smaller than a pixel, their detail blends into colour computed from the live switch and slider values. At the widest view each pixel blends neighbouring cells, so motion continues across the field without a cached image or a half-million CPU-side widgets.

To measure your machine, run `./build.nu --card_canvas`, then `./card_canvas --benchmark`. Compare the reported frame times with **6.94 ms** for 144 Hz. The benchmark waits for GPU completion and includes swapchain backpressure; the compositor and monitor determine how many frames actually reach the display.
