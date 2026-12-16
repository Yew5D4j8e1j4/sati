# `src/platform`

**Status: Partial (backend-agnostic platform contract complete; concrete OS/host backends plug in separately).**

Defines the `Backend` vtable, `Capabilities`, `Metrics`, `Output`, `Text_Input_State`, `Haptic_Kind`, and clipboard/external-drag contract types.

- **Dependencies:** `../window`, `../input`, `../presentation` (strict DAG; zero OS, SDL, Wayland, or Raylib imports).
- **Supports both host models:**
  - *Owned loop* (native Wayland, SDL3, Win32, Cocoa): implements window management + `wait_events` / `wake_up`.
  - *Embedded host* (Raylib, game engines): leaves window/loop procs `nil`, pushes `input.Event`s into `input.Event_Queue`, and implements only `apply_output` / clipboard / presenter.
- **Tests:** `odin test src/platform -linker:lld`
