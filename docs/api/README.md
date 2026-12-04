# Sati API reference

For a first project or a worked example, start with [The Sati Book](../README.md). Use this reference for defaults, state ownership, and return values. The [declaration index](declarations.md) lists the call signatures by source file, including overloads.

| API area | Look here |
| --- | --- |
| Windows, contexts, FPS, frames | [Core](core.md#contexts-and-frames) |
| Boxes, sizing, geometry, grid, tiles, scrolling, split panes | [Core](core.md#layout-and-geometry) |
| Custom controls, shortcuts, focus, cursors, drag-and-drop | [Core](core.md#interaction-and-focus) |
| Buttons, choices, ranges, navigation | [Widgets](widgets.md#controls-and-navigation) |
| Text, search, passwords, number inputs | [Widgets](widgets.md#text-and-number-inputs) |
| Lists, trees, tables, selection | [Widgets](widgets.md#collections) |
| Popups, menus, dialogs, tooltips | [Widgets](widgets.md#overlays) |
| Themes, paint, fonts, images, canvas, motion | [Rendering](rendering.md) |

## Conventions

- `ui_context = nil` uses the default context. Use the same explicit context for initialization, frames, resources, and widgets when managing your own contexts.
- `ID` accepts a string or a Sati `Element_ID`. The meaning of an omitted ID depends on the call. An element declaration can use an automatic sibling ID, while a query can refer to the open element.
- A scope handle belongs to a single frame and lexical scope. Declare its children before leaving that scope.
- A value pointer identifies application storage. Results report what happened in the current frame. In particular, a `changed` flag and an action's activation are separate concepts. `Response.activated` reports that the user invoked the action; `press_count` and `click_count` describe pointer input only.
- Sizes and input positions are logical window coordinates unless a call refers to image pixels. Geometry queries read published layout.
