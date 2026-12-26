# Qt behavior tests for Sati

## Buttons

The [QAbstractButton inventory](inventory/qabstractbutton-linux-offscreen.tsv) mirrors all 22 cases from the original Qt 6.12.1 suite, in its reported order. All 22 passed in unmodified Qt on Linux offscreen.

```sh
odin test tests/qt/auto/widgets/widgets/qabstractbutton -collection:sati=src \
  -linker:lld -warnings-as-errors
```

Five Qt ports and three Sati-specific regression tests now pass. The Qt ports exercise the real Sati button with normalized input through its public event API.

| Qt rows | What the passing tests verify |
|---|---|
| `pressed`, `released`, `setAutoRepeat` mode 2 | Space reports press and release and activates once on release. Holding it for a second does not activate it again. |
| `setAutoRepeat` mode 4 | With `disable_enter_activation`, keypad Enter does not press, release, or activate the button, matching Qt's offscreen abstract-button key policy. A separate test verifies that Sati's default still activates on keypad Enter. |
| `mouseReleased` | A right click does not interrupt a held left press. Moving outside releases the held button without a click. A separate test covers re-entry and checks there is no second release on mouse-up outside. |

The remaining rows are **10 blocked**, **6 no-equivalent**, and **1 deferred**. A missing button autorepeat timer is blocked. A retained `isCheckable()` getter on a plain button is no-equivalent: Sati deliberately models regular buttons and checkboxes as different declarations, so a test of an app-owned flag would be meaningless. The label/mnemonic case is deferred with the text work. These results concern the Qt offscreen/headless comparison; no native replay was performed for this batch.

### Push buttons

The [QPushButton inventory](inventory/qpushbutton-linux-offscreen.tsv) preserves all 21 cases enumerated by the original Linux offscreen suite. Qt passed 20; `defaultAndAutoDefault` failed its own reparenting assertion. The source also declares `sizeHint` rows for macOS and Windows Vista styles; those are outside this Linux reference, not passes or missing Linux rows.

```sh
odin test tests/qt/auto/widgets/widgets/qpushbutton -collection:sati=src \
  -linker:lld -warnings-as-errors
```

The five Odin ports share the abstract-button fixture. **Two pass:** mouse click transitions (including ten clicks) and drag exit/re-entry. **Three fail:**

- `pressed`: Space agrees, but enabling keypad Enter in Sati gives an activation without Qt's immediate press/release pair for an auto-default button.
- `touchTap`: Qt reports press on touch-down; Sati reports the tap's press, release and activation together on touch-up. This was tested through the normalized touch event path, not on touchscreen hardware.
- `emitReleasedAfterChange`: Tab changes keyboard focus while Sati leaves the first button held by the mouse. Qt clears held and reports release. Sati also does not report release when the held button is disabled.

The other 16 rows stay in the inventory with per-case reasons. These tests do not change widget behavior.

### Checkboxes

The [QCheckBox inventory](inventory/qcheckbox-linux-offscreen.tsv) preserves all 17 cases from the original Linux offscreen suite; all passed in Qt 6.12.1. Two exact ports pass in Sati: `setChecked` and `pressed`. Four rows are blocked, six have no equivalent retained API, and all five label rows are deferred.

```sh
odin test tests/qt/auto/widgets/widgets/qcheckbox -collection:sati=src \
  -linker:lld -warnings-as-errors
```

One **separately measured comparison** fails: Qt's tri-state checkbox cycles unchecked → mixed → checked → unchecked on three Space clicks. Sati cycles unchecked → checked → unchecked → checked; its mixed state can be supplied by the app but is not reached through the click cycle. This comparison was measured against a real Qt 6.12.1 checkbox and is not counted as an upstream `setTriState` port.

## Splitters

The [QSplitter inventory](inventory/qsplitter-linux-offscreen.tsv) preserves all 440 cases and data rows reported by the original Linux offscreen suite. All 440 passed in Qt 6.12.1.

```sh
odin test tests/qt/auto/widgets/widgets/qsplitter -collection:sati=src \
  -linker:lld -warnings-as-errors
```

The `taskQTBUG_102249_moveNonPressed` port passes: a pointer move indicating that the left button is held, without a preceding press, leaves the divider value and geometry unchanged and emits no change. Qt sends the event directly to a hidden handle; Sati sends it through the visible divider's hit region. One row is blocked and 438 have no equivalent contract, largely because Qt manages and redistributes a list of retained panes while Sati uses an app-owned divider value.

Two additional comparisons pass against measured Qt behavior: live resize changes pane geometry during the drag, while rubber-band resize commits on release. These are separate from the upstream case count and compare geometry and change notifications; preview rendering is untested.

## Scrollbars, sliders, progress bars, radio buttons, tabs, and spin boxes

All suites below were built and run unmodified against installed Qt 6.12.1 on Linux offscreen, with every enumerated row recorded in its inventory and no Sati production code changed.

| Qt suite | Inventory | Qt offscreen | Sati headless tests | Notes |
|---|---|---|---|---|
| `QScrollBar` | [qscrollbar-linux-offscreen.tsv](inventory/qscrollbar-linux-offscreen.tsv) (4 rows) | 4 pass | 0 pass, 0 fail, 4 blocked | Sati `scrollbar` has no add-line arrow buttons, autorepeat timer, `disabled` config, or direct wheel handling. |
| `QSlider` | [qslider-linux-offscreen.tsv](inventory/qslider-linux-offscreen.tsv) (1 row) | 1 pass | 0 pass, 0 fail, 1 no-equivalent | Only tests retained `tickPosition` / `tickInterval` getters/setters. |
| `QAbstractSlider` | [qabstractslider-linux-offscreen.tsv](inventory/qabstractslider-linux-offscreen.tsv) (150 rows) | 146 pass, 4 skip | **43 pass, 48 fail**, 16 blocked, 43 no-equivalent | Ported all 88 `keyPressed` rows, both `fineGrainedWheelEvent` rows, and `wheelEvent/With modifiers` against `kde_slider`. All 3 wheel tests pass; 48 `keyPressed` rows fail because `kde_slider` rejects `page_step == 0` and diverges on `PageUp` and symmetric key sequences. |
| `QProgressBar` | [qprogressbar-linux-offscreen.tsv](inventory/qprogressbar-linux-offscreen.tsv) (27 rows) | 27 pass | **2 pass, 0 fail**, 7 blocked, 18 no-equivalent | `minMaxSameValue` and `destroyIndeterminate` pass against `kde_progress`. Text/format rows are blocked because Sati has no public formatted-text query API. |
| `QRadioButton` | [qradiobutton-linux-offscreen.tsv](inventory/qradiobutton-linux-offscreen.tsv) (2 rows) | 2 pass | 0 pass, 0 fail, 1 blocked, 1 no-equivalent | `task190739_focus` requires an arbitrary `Ctrl+O` key-sequence shortcut API on radio controls. |
| `QTabBar` | [qtabbar-linux-offscreen.tsv](inventory/qtabbar-linux-offscreen.tsv) (113 rows) | 108 pass, 5 fail | **1 pass, 1 fail**, 29 blocked, 82 no-equivalent | `closeButton` passes on `kde_tabs`; `requestCloseOnMiddleClick` fails because `kde_tabs` does not emit `closed_key` on middle-click. |
| `QSpinBox` | [qspinbox-linux-offscreen.tsv](inventory/qspinbox-linux-offscreen.tsv) (432 rows) | 432 pass | **8 pass, 2 fail**, 387 blocked, 35 no-equivalent | `setWrapping` (`data0`–`data4`), `setReadOnly`, `adaptiveDecimalStep`, and `interpretOnLosingFocus` pass on `kde_spin_box`. `setWrapping` (`data5`, `data6`) fail because `kde_spin_box` wraps `PageUp`/`PageDown` modulo the range instead of clamping to the boundary first. |
| `QDial` | [qdial-linux-offscreen.tsv](inventory/qdial-linux-offscreen.tsv) (12 rows) | 12 pass | **1 pass, 1 fail**, 1 blocked, 9 no-equivalent | `minEqualMaxValueOutsideRange` passes on `kde_dial`. `wrappingCheck` fails because `kde_dial` wraps modulo `(max - min + 1)` instead of Qt's `(max - min)`. |
| `QDoubleSpinBox` | [qdoublespinbox-linux-offscreen.tsv](inventory/qdoublespinbox-linux-offscreen.tsv) (458 rows) | 458 pass | **8 pass, 0 fail**, 370 blocked, 80 no-equivalent | `setSingleStep` (all 6 rows including 0.1 rounding), `setReadOnly`, and `adaptiveDecimalStep` (4 decimals, `0..±10000`) all pass on `kde_double_spin_box`. |
| `QToolButton` | [qtoolbutton-linux-offscreen.tsv](inventory/qtoolbutton-linux-offscreen.tsv) (12 rows) | 12 pass | **1 pass, 0 fail**, 6 blocked, 5 no-equivalent | `deleteInHandler` passes on `kde_tool_button`. |
| `QScrollArea` | [qscrollarea-linux-offscreen.tsv](inventory/qscrollarea-linux-offscreen.tsv) (4 rows) | 4 pass | 0 pass, 0 fail, 1 blocked, 3 no-equivalent | Tests retained `setWidget()`, `ensureWidgetVisible()`, and `QWidget::heightForWidth()` overrides. |
| `QMenu` | [qmenu-linux-offscreen.tsv](inventory/qmenu-linux-offscreen.tsv) (72 rows) | 67 pass, 3 fail, 2 skip | **0 pass, 1 fail**, 58 blocked, 13 no-equivalent | `mouseActivation` on `context_menu` activates on left-click, but fails because right-clicking a menu item does not activate/close it as Qt does on Linux. |

(`tst_QComboBox` requires Qt developer-build `Q_AUTOTEST_EXPORT` symbols not exported by the installed release `libQt6Widgets.so`.)

Run each new package from the Sati root:

```sh
odin test tests/qt/auto/widgets/widgets/qabstractslider -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qprogressbar -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qtabbar -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qspinbox -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qdial -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qdoublespinbox -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qtoolbutton -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qmenu -collection:sati=src -linker:lld -warnings-as-errors
```

## Non-widget suites (`widgets/kernel`, `gui/kernel`, `gui/painting`, `gui/text`, `wayland`)

All buildable Qt 6.12.1 suites across the five non-widget subsystems were compiled and run unmodified on Linux offscreen; every enumerated row is recorded in its per-suite inventory under `tests/qt/inventory/`. Four Qt suites (`qgridlayout`, `qwindow`, `qpathclipper`, `qtextdocument`) failed to build standalone against release headers/libs, and the 14 `wayland/` suites require Qt's `SharedClientTest` mock compositor (all 99 upstream Wayland test functions are cataloged from source and marked `blocked` on a deterministic Odin test Wayland compositor).

| Area | Suites inventoried | Total rows | Sati headless tests ported | Notes |
|---|---|---|---|---|
| `widgets/kernel/` | 7 (`qboxlayout`, `qlayout`, `qshortcut`, `qtooltip`, `qwidget`, `qgesturerecognizer`, `qwidgetrepaintmanager`) | 570 | **9 pass, 4 fail** (`qboxlayout`) | Ported all 13 `tst_QBoxLayout::testLayoutEngine` rows against `sati.box` (`tests/qt/auto/widgets/kernel/qboxlayout/boxlayout_test.odin`). 9 pass; 4 fail (`Too much space`, `Empty`, `Exp + non-exp`, `Less than minimum`) reflecting real layout-distribution differences. |
| `gui/kernel/` | 12 (`qmouseevent`, `qmouseevent_modal`, `qkeyevent`, `qtouchevent`, `qkeysequence`, `qshortcut`, `qclipboard`, `qdrag`, `qcursor`, `qhighdpi`, `qinputmethod`, `qpalette`) | 298 | **1 pass, 0 fail** (`qmouseevent_modal`) | Ported `tst_qmouseevent_modal::mousePressRelease` (`tests/qt/auto/gui/kernel/qmouseevent_modal/mouseevent_modal_test.odin`) driving `sati.open_button` + `sati.dialog` across 4 press/modal-close cycles. |
| `gui/painting/` | 8 (`qcolor`, `qcolorspace`, `qcolortransform`, `qpainter`, `qpainterpath`, `qregion`, `qtransform`, `qpolygon`) | 11,746 | 0 pass, 0 fail (9,566 blocked, 2,180 no-equivalent) | `qpainter` / `qpainterpath` are blocked on a visual pixel-baseline harness and public path API; value-type suites (`qcolor`, `qregion`, `qtransform`, `qpolygon`, etc.) are no-equivalent. |
| `gui/text/` | 6 (`qtextlayout`, `qtextcursor`, `qfont`, `qfontmetrics`, `qglyphrun`, `qinputcontrol`) | 982 | 0 pass, 0 fail (888 blocked, 94 no-equivalent) | Text layout, rich-text cursor, font metrics, and input-control filtering are blocked on public query/shaping APIs or rich-text support. |
| `wayland/` | 14 (`seat`, `seatv4`, `seatv7`, `xdgshell`, `xdgdecorationv1`, `xdgoutput`, `surface`, `scaling`, `cursor`, `datadevicev1`, `primaryselectionv1`, `inputcontext`, `output`, `reconnect`) | 99 functions (source catalog) | **23 pass, 0 fail**, 67 blocked, 9 no-equivalent | Pure-Odin in-process mock Wayland wire-protocol compositor (`tests/qt/support/wayland/mock_compositor.odin`) driving Sati's production Wayland backend across 12 protocol packages (`xdgshell`, `seat`, `seatv4`, `seatv7`, `surface`, `scaling`, `xdgdecorationv1`, `cursor`, `datadevicev1`, `primaryselectionv1`, `output`, `xdgoutput`). All 23 ported tests pass after porting Qt's `QWaylandScreen` (`wl_output` v4 + `zxdg_output_manager_v1` v3 + `global_remove`), `QWaylandInputDevice` (`wl_seat` v10 + v3+/v5+ `.release` + cursor-on-enter + monotonic `wl_touch`), and `QWaylandXdgShell` v6 (`configure_bounds`, `wm_capabilities`, `suspended`/tiling states). |

```sh
odin test tests/qt/auto/widgets/kernel/qboxlayout -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/gui/kernel/qmouseevent_modal -collection:sati=src -linker:lld -warnings-as-errors
for pkg in xdgshell seat seatv4 seatv7 surface scaling xdgdecorationv1 cursor datadevicev1 primaryselectionv1 output xdgoutput; do
  odin test "tests/qt/auto/wayland/$pkg" -collection:sati=src -linker:lld -warnings-as-errors -define:ODIN_TEST_THREADS=1
done
```

## Remaining widgets, dialogs, item views, and utilities

Enumerated all 51 remaining standalone-buildable Qt 6.12.1 suites across `widgets/widgets/` (26 suites), `widgets/dialogs/` (7 suites), `widgets/itemviews/` (15 suites), and `widgets/util/` (3 suites) — **4,881 additional rows** across 51 new inventory TSVs (115 total inventories under `tests/qt/inventory/`). Nine suites (`qmainwindow`, `qopenglwidget`, `qrhiwidget`, `qtoolbar`, `qfiledialog`, `qsidebar`, `qwizard`, `qcolumnview`, `qlistwidget`) failed standalone compilation/linking against release headers/libs.

New Odin behavioral test ports:
- `qtabwidget` (`keyboard_navigation`): **pass** (`Ctrl+Tab` / `Ctrl+Shift+Tab` wrapping + disabled-tab skipping on `kde_tabs`).
- `qbuttongroup` (`exclusive`, `arrow_key_navigation`): **1 pass, 1 fail** (`exclusive` passes; `arrow_key_navigation` fails because `kde_radio_group` arrow keys do not move focus between radio items as Qt does).
- `qdialog` (`reject`): **pass** (Escape dismisses `sati.dialog`).
- `qlistview` (`move_cursor`): **pass** (`Up`/`Down`/`Home`/`End` on `sati.virtual_list`).
- `qtableview` (`move_cursor`): **pass** (`Up`/`Down`/`Home`/`End` on `sati.table`).
- `qtreeview` (`expand_and_collapse`): **pass** (`Right` expands, `Left` collapses, `Down` visits expanded children on `sati.tree`).

```sh
odin test tests/qt/auto/widgets/widgets/qtabwidget -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/widgets/qbuttongroup -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/dialogs/qdialog -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/itemviews/qlistview -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/itemviews/qtableview -collection:sati=src -linker:lld -warnings-as-errors
odin test tests/qt/auto/widgets/itemviews/qtreeview -collection:sati=src -linker:lld -warnings-as-errors
```

## Line editor (paused)

See [the plan](PLAN.md) for overall scope. The headless line-editor suite is pinned to Qt Base `5af1a37e31a869cd6eb8a73d82e2c71a450e6634` (6.12.1). The [case inventory](inventory/qlineedit-linux-offscreen.tsv) follows the original suite's order and preserves the exact data tags emitted by the unmodified Qt Test binary.

Run from the Sati root:

```sh
odin test tests/qt/auto/widgets/widgets/qlineedit -collection:sati=src \
  -linker:lld -warnings-as-errors
```

Append `-define:ODIN_TEST_NAMES=qlineedit.delete_end_from_first_no_selection` to run the initial word-deletion regression alone. The suite is independent of keybr and does not require Qt to run.

| Qt case in `tests/auto/widgets/widgets/qlineedit/tst_qlineedit.cpp` | Odin test | Linux result |
|---|---|---|
| `upperAndLowercase` | `upper_and_lowercase` in `text_test.odin`: the full original key sequence, including shifted punctuation | Pass |
| `text` | All 7 rows in `text_test.odin`, including empty text, newlines and a nonbreaking space | Pass |
| `maxLength` | All 8 named rows in `constraints_test.odin` | 5 pass; 3 fail when the shorter limit must truncate an existing or app-supplied value |
| `isReadOnly` | `is_read_only` in `constraints_test.odin` | Pass headless: navigation and focus still work; Delete and typing do not edit |
| `noCursorBlinkWhenReadOnly` | `qlineedit_native.no_cursor_blink_when_read_only` | Pass on native Wayland CPU: 2 editable pixel repaints, 0 read-only, 3 after re-enabling |
| `returnPressed` | `return_pressed` in `submission_test.odin` | Pass |
| `deleteWordByKeySequence` | All 19 individually selectable cases in `word_deletion_test.odin`; each preserves its Qt data tag | 18 pass; 1 fails |
| `cursorPosition` | `cursor_position` in `caret_test.odin` | Fails at the two forward word stops (expected 16 and 20; got 15 and 19) |
| `undo_keypressevents` | All 7 named rows in `history_test.odin` | 3 pass; 4 fail. One failing row also failed in the original Qt suite. |
| `task248948_redoRemovedSelection` | `redo_removed_selection` in `history_test.odin` | Pass |

**Current Sati total: 38 pass (37 headless, 1 native), 9 fail, 147 blocked, 198 pending.** The suite preserves the upstream assertions, so the command currently exits nonzero.

- **Word deletion:** `Delete end from first, no selection` leaves `Text` in Qt and ` Text` in Sati. Both keep the caret at zero. The cursor-position case exercises the same boundary difference via navigation. See [the word-scan map](WORD-SCAN-MAP.md).
- **Length limits:** Qt truncates `this is a test.` to `this is a ` when the limit becomes 10 after input, and when it receives the value programmatically under an existing limit of 10. Sati enforces `max_bytes` on typed input but leaves the full value in those other cases. Lowering the limit also produces no `changed` result. All eight rows passed in the unmodified Qt reference. These rows are ASCII; no claim about equivalence between UTF-16 character units and UTF-8 byte limits follows.
- **Undo grouping:** In the cursor-movement row, the first undo clears the buffer instead of removing just the last insertion. In the selection-overwrite row, undo restores `A` instead of `123`.
- **Undo and subsequent edits:** In the overwrite-after-undo row, Sati produces `ab12346cd` instead of `ab6cd`. In `Inserts,moving,selection, delete and undo`, Sati produces `AB1`. The original Qt suite on the offscreen backend produced `A2` against upstream's `AB`; the row is a reference discrepancy too, so it is not counted as evidence of a Sati-only regression.

The fixture declares `sati.text_input` each frame and uses `sati.push_event` with key down/up and text-commit events. It selects the field via Tab and sets selections by navigation, checking the selection before testing deletion. This exercises the library's real editor and event routing. It does not exercise hardware, Wayland, or painting; `end_frame` publishes the layout without an offscreen raster pass. The initial experiment with `end_frame_offscreen` separately surfaced outstanding CPU renderer allocations on headless teardown (reported by Odin's memory tracking); that path is not part of these widget behavior tests.

## Native read-only cursor blink

Run from the Sati root in an empty focused Niri workspace other than workspace 1. Leave the test window focused until it closes. Restore the original workspace and focus after the run.

```sh
timeout 45s odin test tests/qt/native/widgets/widgets/qlineedit -collection:sati=src \
  -o:speed -linker:lld -warnings-as-errors -define:ODIN_TEST_THREADS=1
```

The test waits for real window and editor focus and observes normal on-demand scheduling. It counts CPU frames that produce pixels, with the transition and end-of-observation frames excluded. This checks the Qt scenario's three observations: blink repaints while editable, none while read-only, and repaints resume when editable again. It does not measure display presentation or validate a GPU path.

## Reference and coverage

The unmodified Qt suite was built from the pinned source against the installed Qt 6.12.1 libraries. `QT_QPA_PLATFORM=offscreen ... -datatags` enumerated **99 test functions and 392 cases/data rows** (fixture setup/teardown hooks excluded). Running it produced **370 ordinary passes, 4 expected failures, 2 failures and 16 skips** for those rows. The inventory records outcomes independently from Sati and keeps each skipped or failing Qt row. It covers this Linux configuration; platform-only branches and developer-build-only behavior still need their own runs.

Reviewed in Qt's declaration order from `getSetCheck` through `noCursorBlinkWhenReadOnly`. **Blocked** means the exact Qt case is inventoried but lacks a capability or a faithful observation path in Sati today. Examples: no generic field input mask, and no display-text query for the password display cases. It is neither a pass nor a failure. **Pending** means no counterpart has been written or adjudicated yet. The next pending rows are `cursorPositionChanged`, which check both cursor transition notifications and input-method position queries. Earlier ports further down the list remain mapped.

To reproduce the Qt catalog with the installed private development headers on this machine:

```bash
src="$HOME/Projects/lib/qtbase/tests/auto/widgets/widgets/qlineedit"
out=$(mktemp -d /tmp/opencode/qt-lineedit.XXXXXX)
includes=()
for module in Core Gui Widgets Test; do
  root="$(qmake6 -query QT_INSTALL_HEADERS)/Qt$module/6.12.1"
  includes+=("-I$root" "-I$root/Qt$module")
done
read -ra cflags <<< "$(pkg-config --cflags Qt6Widgets Qt6Test)"
read -ra libs <<< "$(pkg-config --libs Qt6Widgets Qt6Test)"
"$(qmake6 -query QT_HOST_LIBEXECS)/moc" "${cflags[@]}" "${includes[@]}" \
  "$src/tst_qlineedit.cpp" -o "$out/tst_qlineedit.moc"
c++ -std=c++17 -fPIC "${cflags[@]}" "${includes[@]}" -I"$out" \
  "$src/tst_qlineedit.cpp" "${libs[@]}" -o "$out/tst_qlineedit"
QT_QPA_PLATFORM=offscreen "$out/tst_qlineedit" -datatags
QT_QPA_PLATFORM=offscreen "$out/tst_qlineedit"
```

Earlier harness verification: changing a passing expectation in a temporary copy made the corresponding Odin case fail. The stricter combined style check is blocked by pre-existing violations in Sati sources.

The translated Qt fixtures retain Qt attribution and use [GPL-3.0-only](LICENSE-GPL-3.0-only.txt).
