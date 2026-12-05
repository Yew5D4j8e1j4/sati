# The Sati Book

Build desktop GUIs in Odin with Sati Phoenix, from a single-window counter to searchable virtualized collections, overlays, and custom controls. The chapters assume familiarity with Odin structs, slices, dynamic arrays, pointers, and lexical scopes (`@(deferred_in_out)`).

| Chapter | What you will build or learn |
| --- | --- |
| [1. Getting started](01-getting-started.md) | Build and run the demo, write a first counter window, and choose a frame loop. |
| [2. State, identity, and layout](02-state-and-layout.md) | Understand the two-frame model, stable IDs, `element_state`, flex layout, and floating boxes. |
| [3. Controls, forms, and custom interaction](03-controls-and-forms.md) | Own widget values, compose a form with `text_input` and `number_input`, and use `interact`. |
| [4. Navigation and collections](04-collections.md) | Build tabs and disclosures, virtual lists, sortable/resizable tables, and hierarchical trees. |
| [5. Popups, focus, and drag-and-drop](05-overlays-and-input.md) | Use `popover`, `modal`, `tooltip`, `dropdown`, `context_menu`, focus scopes, shortcuts, and DnD. |
| [6. Painting, typography, and motion](06-paint-and-motion.md) | Style boxes with themes, gradients, multi-ring borders, shadows, SDF shapes, fonts, images, and `animate_f32`. |
| [7. Frames, resources, and troubleshooting](07-integration.md) | Configure frame pacing, multi-window loops, headless testing, custom titlebars, and lifetimes. |
| [8. Project: a searchable inventory](08-project-inventory.md) | Combine `search_input`, `virtual_list`, stable source indices, and `modal` in one complete app. |

For procedure signatures and defaults, use the [API reference](api/README.md). For detailed pointer/keyboard state machines and edge-case behavior per widget, see the [Widget Behavior Specs](widgets/README.md). See the [4-tab interactive demo](../examples/demo).
