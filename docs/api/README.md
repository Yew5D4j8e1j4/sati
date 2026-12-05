# Sati Phoenix API reference

For a tutorial walkthrough, start with [The Sati Book](../README.md). Use this reference for contracts, defaults, state ownership, and return values. The [declaration index](declarations.md) mirrors `odin doc sati -in-source-order` across public package declarations, and [Widget Behavior Specs](../widgets/README.md) documents pointer/keyboard/IME state machines and edge cases per widget.

| API area | Look here |
| --- | --- |
| Windows, contexts, frames, hit testing | [Core](core.md#contexts-and-frames) |
| Boxes, sizing, geometry, scrolling, standalone layout | [Core](core.md#layout-and-geometry) |
| Interaction, focus, keys, cursors, DnD, clipboard | [Core](core.md#interaction-and-focus) |
| Basic controls, tabs, disclosures, sliders, progress | [Widgets](widgets.md#controls-and-navigation) |
| Text inputs, selectable text, search, numbers | [Widgets](widgets.md#text-and-numeric-inputs) |
| Virtual lists, tables, trees, multi-selection | [Widgets](widgets.md#collections) |
| Popovers, modals, tooltips, dropdowns, context menus | [Widgets](widgets.md#overlays) |
| Themes, colors, gradients, borders, shapes, fonts, images, motion | [Rendering](rendering.md) |

## Conventions

- **`ctx = nil`**: Context-taking procedures accept `ctx: ^Context = nil` last and default to Sati's built-in default context. Pass an explicit `^Context` everywhere when managing multiple windows or headless test contexts.
- **`ID`**: `union {string, Element_Key, Scoped_Element_Key, Element_ID}`. Passing `{}` to a declaration (`box`, `button`, etc.) generates an automatic parent-scoped sibling slot; passing `{}` to a query (`interact`, `get_response`, `get_element_id`, `previous_bounds`, `get_scroll_info`) refers to the currently open box.
- **Lexical scopes (`@(deferred_in_out)`)**: `box`, `popover`, `modal`, `scroll_pane`, `virtual_list`, `list_row`, `table`, `table_row`, `table_cell`, `tree`, and `tree_row` defer cleanup to the end of their enclosing lexical scope. Always keep children inside the successful branch (`if ...`) when used in conditionals, or pair explicit `open_*`/`close_*` procedures in LIFO order.
- **Values and results**: Application code owns mutable data via pointers (`^bool`, `^int`, `^f32`, `^f64`, `^[dynamic]u8`). Action results (`button` `bool`, `Response.activated`) are distinct from mutation results (`changed`, `submitted`, `composing`).
- **Coordinates**: Window sizes, bounds, padding, and pointer positions are logical units unless a font/image pixel API states otherwise. Geometry queries (`previous_bounds`, `get_scroll_info`) read the last successfully presented (`completed`) layout.
