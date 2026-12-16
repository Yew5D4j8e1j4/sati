# Sati KDE showcase: visual and interaction parity plan

**Status: audit and implementation plan. Parity has not passed.** The target is the original Qt showcase on the same desktop, plus the requested movable tabs. A passing Sati-only input replay establishes neither an identical picture nor an identical Qt event sequence.

## Scope and evidence

- Keep reusable KDE behavior in `src/widgets_kde.odin`. Keep example data, page assembly, assets and window orchestration in `examples/kde_showcase/`. Keep optional Qt diagnostics outside the Odin package, under `tools/kde_showcase_reference/`. Preserve `odin run .` with no asset argument, Qt library or C++ build. Leave `src/widgets.odin` and unrelated framework code untouched.
- Sources below: **M/P** = `examples/kde_showcase/main.odin` / `pages.odin`; **K** = `src/widgets_kde.odin`; **C/F** = the example's `color_dialog.odin` / `font_dialog.odin`. **QM/QP** = `~/Projects/qt-widget-showcase/main.cpp` / `pages.cpp`. **Qt** = `~/Projects/lib/qtbase/src` v6.12.1; **B** = `~/Projects/lib/breeze/kstyle` v6.8.4; **KF** = `~/Projects/lib/kwidgetsaddons/src` v6.32.0. Line numbers refer to this audit, not future edits. Use the named functions after edits.
- **Observed** means visible in the supplied images. **Source** means a specific implementation difference; it need not affect every screenshot. **Probe** means measured on this machine. **Investigate** means the outcome or root cause still needs an experiment. A different internal implementation alone is not a failed visual test.
- Screenshot baseline: previous Qt probe reported `mommy` with `breeze` fallback, highlight `#949699`, inactive `#d9d9da`, text `#232627`. Fresh Wayland probe reported `breeze`, highlight `#95979a`, inactive `#d9d9da`, text `#232629`. Both showed Noto Sans 10 pt / 13 px, 22 px toolbar icons and U+25CF. The reason for the environment change is undetermined. Do not overwrite one reference with the other or hard-code either as universal.
- Image 1 compares different pages; compare chrome only. Image 2 is Editors, 3 Views, 4–7 dialogs, 8 KDE. In 7 the **lower left** question is Qt's independent dialog. In 8 Qt has a selected item, Sati does not. The fresh Qt page probe starts with no selection. Controls and Layouts need new matching captures. Compare focus, activation, hover and animation only in equivalent states.

## Step 0 — Establish a reference that can reject a bad port

### 01. Freeze the environment and the actual reference

**Problem / impact — Probe.** A different palette, theme, font, locale, window size or active window changes the expected image before any widget code runs. QM:15–57 sets a fallback theme, not a forced theme.

1. Hash QM, QP, the Odin inputs and assets. Record the three source tags, installed versions, platform backend, session, output scale, DPI, logical and physical client dimensions, Qt style, color groups and roles, font files/indices, icon theme and fallback, locale, dates, animation settings and drag threshold in the capture manifest.
2. Maintain separate `original-screenshots` and `live-desktop` references. Preserve the eight originals. Reproduce the screenshot profile in an isolated environment where possible; mark unavailable settings unknown. Never modify the user's desktop to make a test pass.
3. Run the original unmodified showcase for baseline captures. For instrumentation, build a separate reference using the original page factories; first verify its geometry and paint agree with the unmodified application. Keep the movable-tab variant separately labeled.
4. Capture at 1010×690, the measured tiled client size, a narrow size forcing overflow and a larger size. Repeat at a supported fractional scale and 2×. Use the same local date/time inputs and locale on both sides.

**Pass:** incompatible manifests reject comparison with a field-by-field reason. Screenshot-profile results are never inferred from live-profile results.

### 02. Replace screenshot eyeballing and one-sided replay with paired checks

**Problem / impact — Source.** M:229 onward captures offscreen pages; `verify-input.sh` checks selected Sati results. Neither verifies Qt equivalence, parent dimming, window decorations or intermediate states.

1. For both programs export stable control IDs, client-relative bounds, content rectangles, baseline, focus, enabled/checked/selected state, displayed text, values, scroll offsets and popup ownership. Keep tracing opt-in and exclude secret text.
2. Drive the same semantic sequence on both sides. First assert bounds, then send input at equivalent local positions, including edges and outside clicks. Record press, movement, release, key transitions and completion, not just final output. Use XWayland replay for repeatability and real Wayland captures for native window behavior.
3. Capture settled frames after resources are ready and animations finish; capture separate timed frames for transitions. Park the pointer consistently and control caret blink. Use client captures for paint, compositor captures for parent/child presentation. Align at client origins; never resize one image to fit the other.
4. Save lossless reference, actual, absolute difference, amplified difference and per-widget statistics: changed pixels, maximum channel error, bounds and sampled colors. Compare alpha against the same background. Include a small crop for every failure. Repeated Qt-vs-Qt runs identify unstable regions; list them explicitly and test them separately.
5. Prove the comparator fails on a one-pixel position shift, swapped palette role, wrong icon, wrong selection and incorrect event order. Do not auto-refresh reference images from Sati.

**Pass:** an exact visual claim requires zero unexplained pixel differences in every deterministic region and identical geometry for the named profile. Report residuals and untested states explicitly. A thresholded similarity score cannot be reported as 1:1.

## Step 1 — Correct the shared rendering and input foundations

### 03. Typography, weight and glyph placement

**Problem / impact — Observed; cause partially open.** Normal text looks thinner and has different advances even at the same nominal size. The Plain text label measured 53 vs 55 px in image 2. M:93,153–156 chooses fixed files and size. `src/font.odin:823–829,1160` uses SDL_ttf glyphs and styling; `src/text_edit.odin:2962` marks bold glyphs. This does not prove which rasterization stage causes the discrepancy.

1. Capture identical strings in regular, bold, disabled and selected states: `Plain text`, `Workspace`, `Release notes`, `42%`, punctuation, diacritics, ligatures and fallback characters. Resolve actual Qt face file, index, weight, variation axes and fallback per run, not just family name.
2. Compare glyph IDs, advances, kerning, ascent, descent, leading, baseline and fractional origins before painting. Find the first differing glyph. Distinguish point-to-pixel rounding from shaping and line-box placement.
3. Compare isolated glyph coverage masks at equal origins, then composite those masks over the same backgrounds. Test hinting, antialiasing, subpixel phase, alpha and color-space conversion individually. Do not darken the palette to simulate missing glyph coverage.
4. Use the matching real face for headings and bold runs. Implement KDE-specific text metrics and run placement through supported Sati APIs. If a required rasterizer control is unavailable, document the minimal reproducer and blocker rather than changing the generic renderer or painting screenshots.
5. Recompute text-dependent widths and line heights before tuning any form layout.

**Pass:** glyph runs, baselines, wraps, caret position, selection edges and pixel crops agree at each tested scale. A matching family name is insufficient.

**Measured:** Qt 6.12.1 resolved Noto Sans at 13 px with an 18 px rounded line box. Opt-in light hinting changed Sati's `Plain text` advance from 55 to 56 px (Qt 56.55) and `Workspace` from 65 to 67 px (Qt 67.02). Integer positioning and glyph rasterization differences remain.

### 04. Palette roles, activation and focus

**Problem / impact — Observed + source.** K:20–24,358–369 and M:368 use a fixed palette and reuse selection for several roles. B `breezestyle.cpp:4820–4868` chooses the active, inactive or disabled group. A selected navigation row and an unfocused list in the same window need not look alike.

1. Record Qt's actual style-option state and resolved role for sidebar, tree, table, lists, fields, highlights, text, tooltips and default buttons. Include window activation, view focus, keyboard focus visibility and disabled state independently.
2. Replace interchangeable accent/selection use with typed group and role lookup in K. Resolve the desktop colors at startup through native settings or a matched profile with a standalone fallback. Keep raw highlight separate from derived overlay colors.
3. Recompute state on focus transfer, parent blocking, hover, pressed, toggled, disabled and window activation changes. Apply Breeze's actual blend order and rounding; do not sample a dimmed parent as the base palette.
4. Test parent→dialog→parent, sidebar→editor→tree, switching windows and keyboard vs mouse focus.

**Pass:** every sampled fill, outline and text role matches Qt in each state. With the screenshot profile the two highlights resolve to `#949699` and `#d9d9da`, respectively.

**Live profile implementation:** The showcase now defaults to the measured BreezeGhost palette. The menu bar uses the active or inactive Header role; the page heading and search backdrop retain the active Header role, as in Breeze's `eventFilterPageViewHeader`. Editors, navigation and list surfaces use View base, and the file table uses View alternate base for striped rows. `--screenshot-palette` retains the older color preset. The six 1010×690 active XWayland comparisons went from 3,078,658 changed pixels to 768,011 in aggregate. This count includes small color differences as well as visible shape and layout differences; button and frame painting, font rasterization and individual focus states remain open.

### 05. Icon source, size, state and scaling

**Problem / impact — Observed + probe.** QM:21,55 and QP:172,371 request themed icons. M:27–35 loads named PNGs. The screenshot Layouts icon matched the bundled asset on the left and the desktop export on the right. The warning icon differs too. A missing 22 px toolbar asset cannot be repaired by scaling a 16 px icon.

1. Inventory every Qt request by icon name, logical size, scale, mode, checked state and palette. Include menu actions, symbolic actions, warning, rating, busy, dialog defaults, search and clear.
2. Resolve the configured theme, inheritance and Breeze fallback. Compare exported RGBA pixels after transparent-background normalization and after compositing. Distinguish a different shape from a one-channel recoloring difference.
3. Supply matching assets for each required size/state with provenance and redistribution rights. Resolve local theme assets without a Qt runtime where available; retain bundled Breeze fallback. Report an unavailable custom theme rather than claiming a match.
4. Select assets by logical size and density; verify optical placement including transparent padding. Match disabled and selected transformations instead of dimming every icon identically.

**Pass:** compare all six navigation icons, toolbar and warning individually at 1× and scaled sizes. Start from the example directory without arguments or a generated catalog.

### 06. Form layout, size hints and resizable panes

**Problem / impact — Source.** QP:18–25 uses `QFormLayout::AllNonFixedFieldsGrow`; QM:49–53 gives every page its own resizable scroll area. P:18–44 fixes label/row widths; M:89,320–326 uses fixed pane widths and one vertically scrolling content container. Matching one width can conceal clipping and incorrect growth.

1. Dump Qt minimum, preferred and allocated sizes, margins, spacings, alignment and stretch factors for shell, form groups, rows and field contents. Obtain Breeze metrics from `breezemetrics.h` and style sizing functions, then check actual rectangles.
2. Derive label-column widths from measured labels; compute control height from font, frame and content metrics. Implement shared form/group layout in K. Keep page-specific order and stretch choices in P.
3. Give each page independent scroll identity, derive horizontal/vertical overflow from content minimums and account for scrollbar space. Compare narrow forms and long result text.
4. Replace fixed splitter limits (P:217,360,520) with constraints derived from both panes and available space. Respect equal initial Editors sizes, Views `{200,530}`, Layouts `{190,450}` and actual stretch behavior. Preserve user adjustments across resize and page changes.

**Pass:** compare all child bounds at four sizes, drag each divider to both limits, shrink and expand again, and switch pages with different scroll positions. No hidden text or accidental state transfer.

### 07. Buttons, indicators, focus frames and transitions

**Problem / impact — Observed + source.** K:47–165 uses a fixed 34 px button, one rim and a few fills. B `breezehelper.cpp:675–735` distinguishes active defaults, checked, down, flat, hover, outline and shadow. In image 6 the OK fill was `#eff0f1` vs `#dddedf`.

1. Build a state table from Breeze's style options and helper calls. Separate default/auto-default, focus, hover, sunken, selected, checked, disabled and flat. Resolve icon/text spacing, optical edges and shadow separately.
2. Implement frame geometry, inset strokes, radii, fill, border, glyph and focus paint in the same order. Use distinct push/tool buttons, line-edit frames, checkboxes, mixed checks and radio indicators.
3. Match animation enablement, duration, easing, interruption and repaint scheduling to the corresponding Breeze animation engine. Preserve the existing tri-state cycle if paired tests confirm it.
4. Match focus traversal, exclusive radio-group arrow navigation, Space activation, mnemonic handling, drag-out cancellation and disabled input rejection.

**Pass:** state-by-state crops plus event traces for each control, including simultaneous hover/focus and a default button without focus.

**Implemented:** The live profile uses separate normal and disabled button roles and the Breeze focus decoration color. The frame is inset inside the hit box and draws a shadow for active, enabled, raised buttons. Disabled icons are faded; Qt's exact icon transformation and transition curves remain open.

## Step 2 — Rebuild navigation and page behavior

### 08. Search is filtering the wrong data

**Problem / impact — Source.** M:355–362 filters only page names. KF `kpageview.cpp:614–715` also searches labels, abstract buttons and combos, changes the current page when needed and highlights matching widgets and tabs. Searching `Increment` can hide the very page containing it.

1. Read KF's text-matching helper and record its treatment of case, mnemonic markers, combo entries, hidden pages and nested tabs.
2. Maintain searchable descriptors for all six pages, including undrawn pages, keyed to stable widget and tab IDs. Keep dynamic text in sync. Do not indiscriminately index editable or password contents.
3. Filter page rows, retain a still-valid current page or select the first match using KF's rules. Reproduce the no-match behavior. Draw overlays for matching controls/tabs and clear them when the query changes.

**Pass:** replay `Increment`, `Shared`, `Name`, a page name, a mixed-case query and an absent term. Compare visible pages, selected page and highlighted bounds after every keystroke and clear.

**Implemented:** The search uses the showcased pages' label, button and combo text, with a 400 ms delay, case-insensitive filtering and a clear action. The replay and Qt probe agree on selected and visible pages for the named terms, including retaining the current page with no results. Matching labels, buttons, combo boxes and hidden tab contents get highlight overlays; this uses the demo's descriptors rather than Qt's dynamic widget-tree search.

### 09. Go, View and Inspector are different controls

**Problem / impact — Source.** QM:46–74 creates menus with icon actions and a hidden `QDockWidget` displaying the page **header**. M:286–315,337–343 builds a button list, toggles Inspector directly on View and displays the short page **name**.

1. Implement menu-bar navigation, mnemonic cues, pointer switching, keyboard traversal, dismissal and focus return. Render Go actions with the correct icons and menu metrics.
2. Make View open a menu with a checked Inspector action; synchronize check state with closing the dock. Bind its text to `PAGE_HEADERS`.
3. Match the dock's minimum width, label margin, close, resize and floating/redocking affordances supported by the original. Verify actual enabled dock features before implementing them.

**Pass:** View alone opens a menu; Inspector on Controls says `Buttons and inputs`. Change pages while visible, close it, reopen it and test keyboard-only operation.

**Implemented:** Go has icon actions, and View has a checkable Inspector action. The Inspector is a closable, resizable side panel with the current page heading. Native floating and redocking remain open.

### 10. Editors: rich document semantics and toolbar

**Problem / impact — Observed + probe.** QP:141–189 uses `QTextEdit::setHtml` with `h2`, paragraph, bold span and `ul/li`. M:138–141 uses literal newlines, bullets and two bold ranges. Qt's measured heading is 15 pt vs 10 pt body; observed heading ink is 15 vs 10 px high. P:225–228 uses default 16 px icons vs 22 px Qt toolbar icons.

1. Model heading, paragraph and list-item blocks with margins, indents, marker geometry and character spans. Measure Qt block layouts and first text positions including list indentation. Do not use blank lines or spaces to fake block spacing.
2. Lay out real bold and regular faces, wrap to the content rectangle and map visual positions back to editing offsets. A wrapped list item must align under its text, not under the marker.
3. Coordinate selection, caret, IME, clipboard, Enter/Backspace at block boundaries and Undo/Redo across text and formatting. Preserve plain editor UTF-16 counting already present at P:211–213.
4. Use toolbar-sized icons, measure `QToolBar` spacing and disabled Undo rendering. Derive Bold from the cursor's current format and Undo from actual history; invoking a toolbar action must preserve editor selection and restore focus.

**Pass:** initial capture, narrow wrap, select across blocks, toggle Bold, type, split and merge a list item, Undo/Redo to the initial document. Check text, spans, selection and button state. Test emoji and trailing newline counts.

### 11. Views: tree connectors and row selection

**Problem / impact — Observed + isolated experiment.** P:343–347 paints branches on a parent; P:253 fills the child row. Removing that opaque fill in a temporary build restored continuous lines. That experiment does not prove correct selection or branch geometry for every row.

1. Compute each visible node's depth, ancestor continuation bits, following siblings, children and expansion state. Use B `breezestyle.cpp:5224–5295` for expander clearance, half-pixel placement and line color.
2. Separate the branch gutter from the label background or paint both in a single ordered row. Paint row base, selection, ancestor lines, tee/elbow, expander, icon and text in the verified order. Include folder rows, not just leaves.
3. Match rounded selection bounds, icon offsets, indentation, focus, arrow hit area, double click, keyboard traversal and collapse behavior using `QTreeView` as reference.
4. Keep current node independent of table selection; QP:240–260 recursively lists descendants even if a branch is collapsed.

**Pass:** compare the complete expanded tree and each branch collapsed; inspect first, middle, final and selected children. Assert continuous segments at the expected coordinates and no lines through the expander.

### 12. Views: table ordering, focus and scrolling

**Problem / impact — Source.** P:305–312,365–379 rebuilds indices and adds a filename tie-breaker to Type. Qt `qtablewidget.cpp:515,1448` uses stable sorting and `qabstractitemmodel.cpp:891–900` uses locale-aware string ordering. Equal-type rows can change order incorrectly after a previous sort. P renders rows manually inside clipped surfaces.

1. Keep a durable displayed row order keyed by file identity. On tree change rebuild in reference insertion order, then apply current sort exactly as QP:240–256 does.
2. Use the target locale comparator and stable order for equal values, without a new secondary key. Match first direction, repeated clicks, sort indicator, selected row and current cell across sorts.
3. Match stretched columns, header frame and separator placement, alternating backgrounds, row selection bounds, keyboard navigation and independent viewport scrolling. Keep table cells non-editable.

**Pass:** sort File ascending then Type descending, repeat from File descending, switch folders, select a leaf and return to root. Compare ordered identities at each stage. Include a narrow viewport and keyboard scrolling to the last row.

## Step 3 — Dialog windows and contents

### 13. Replace in-window modal presentation

**Problem / impact — Observed + source.** P:456–505, C:101 and F:229 use an overlay with transparent backdrop. Qt uses separate dialogs. The parent measured `#eff0f1` vs `#bebebe` in images 4–7. A darker overlay alone cannot provide independent window movement, decoration or window-manager modality.

1. First prototype a single title dialog using Sati's existing `open_window`, `next_window_frame`, `get_window_id` and `close_window` (`src/app.odin:383,885,942,1053`). M:219–226 currently draws the main UI for every returned frame. Dispatch by context and maintain one owner/child lifecycle.
2. Create a regular hidden top-level child, resolve SDL windows by ID, establish transient parent and modal relationship before showing where supported (`vendor/sdl3/sdl3_video.odin:375,423–424`). Check every return value. Do not use a popup-menu surface for a movable dialog.
3. Allocate fonts, images, preview resources and focus state for the correct context. Prevent parent interaction and shortcut interception while the child owns input. Route close, Escape, Return, result and resource cleanup exactly once, including parent shutdown.
4. On Wayland and XWayland verify transient ownership, blocking, decoration, shadow and movement. Measure whether the compositor supplies dimming; do not double-dim or fake window controls. If a backend cannot supply a required feature, record that gap.
5. After the prototype passes, migrate question, color and font. Keep file selection through the native provider and verify it independently.

**Pass:** move a child beyond the parent, attempt parent input, close with each supported exit, reopen 20 times, close the parent while open. Check focus restoration, no stale handles, no orphan windows and matching client and compositor captures. Absolute desktop placement is compositor-controlled.

### 14. Title, question, file and result handling

**Problem / impact — Observed + source.** P:441–505 fixes result height to 24 and dialog widths to 200/254. QP:269–309 uses selectable wrapped plain text and standard dialog layouts. A long path can expose a mismatch even when `No selection` looks correct.

1. Match field selection on open, label spacing, minimum widths, action order, default emphasis, focus transfer and standard icons from Qt's `qinputdialog.cpp`, `qmessagebox.cpp`, `qdialogbuttonbox.cpp` and Breeze metrics.
2. Compare Return, Escape, title-bar close, Tab and Shift+Tab. Preserve previous results on canceled title/file/color/font; the original question maps every non-Yes result to `Draft discarded`. Distinguish accepted empty text from cancellation.
3. Let result text wrap and expand with the form, remain selectable and treat markup literally. Check file chooser parent, title, selection and cancellation with the same desktop provider.

**Pass:** test `Untitled`, edited title, empty acceptance, both question buttons, close, canceled file, a long Unicode path and a literal `<b>title</b>`.

### 15. Color picker: initial color, input and custom wells

**Problem / impact — Observed + source.** P:409 chooses inactive selection; QP:289 reads the page highlight. C:30 accepts only `#rrggbb`; Qt `qcolordialog.cpp:1293,1384` accepts three or six digits with optional `#`. C:118–119 advances a persistent slot; Qt initializes `nextCust` on construction at line 1700.

1. Resolve the initiating page's highlight **before** blocking it. Preserve the KDE swatch's own last accepted color. Reset per-open dialog state separately from saved custom colors.
2. Drive RGB, HSV, HTML, preview, crosshair and value strip from one model. Compare Qt `QColor` rounding, achromatic hue and edge coordinates; allow intermediate typing without corrupting the committed color. Support shorthand and prefix insertion.
3. Preserve column-major well mapping; verify custom-slot reset, explicit slot selection, wrap after 16, cancel/reopen and process persistence against Qt. Match screen-pick accept, abort and focus return.
4. Measure well cells, margins, plane size, numeric spin controls and actions inside the client area. Do not compensate for the missing title bar with widget padding.

**Pass:** screenshot profile opens at RGB 148/150/153, HSV 216/8/153, `#949699`; live profile follows its own active role. Test `abc`, `#abc`, `00ff80`, invalid partial input, gray, black, saturated edges, multiple custom saves and both launchers.

### 16. Font picker: catalog and selection model

**Problem / impact — Observed + source.** F:67–104 sorts raw `fc-list` lines, drops nonzero indices, exposes only Any in discovery and uses fixed sizes. Qt `qfontdialog.cpp:489,564,624–645` queries families, styles and sizes by writing system and selected face. This changes available choices and order.

1. Dump Qt family, aliases, writing systems, style order, point sizes, actual file and face index. Compare discovery against the same machine, including collections, named instances and synthetic aliases. Use optional `fonts.tsv` as diagnostic evidence only.
2. Derive native catalog metadata and matching rules from Qt's platform font database and Fontconfig. Preserve usable face indices and distinguish display names from file matching. Do not alphabetize styles if the reference doesn't.
3. Open on the actual page font rather than hard-coded Noto Sans Regular 10. Preserve style and point size across family/filter changes according to Qt fallback rules. Guard empty results and stale indices.
4. Validate editable size input against Qt including bounds and temporary invalid states before converting to a pixel-size integer.

**Pass:** compare full ordered lists on the same installation, especially Noto Rashi Hebrew variants and Noto Sans styles. Test writing-system changes, a collection face, missing style, empty fallback and reopening without exported files.

### 17. Font picker: list geometry, scrolling and sample

**Problem / impact — Observed.** F:178–190 forces 24 px rows, dark selection and centered scrolling. F:295 uses fixed left/top padding. Qt centers the sample (`qfontdialog.cpp:224`); image 5 shows different visible rows, scrollbar orientation, group heights and selected fills.

1. Measure list frames, viewport, row height, current vs selected state, focus group, top visible index and horizontal range after layout. Match Qt's ensure-visible behavior instead of always centering.
2. Add horizontal overflow where needed, match Breeze scrollbar track/thumb shape, hover expansion, wheel and keyboard movement. Synchronize each editable field with its own list.
3. Lay out Effects, Writing System and Sample using measured group margins. Center the actual sample run on both axes using the chosen face and size. Verify underline/strike painting on that run; avoid hard-coded offsets.
4. Release superseded preview handles only after the owning frame no longer uses them.

**Pass:** match initial visible rows and scrollbars, then test 6/10/18/72 pt, long families, effects, sample editing, keyboard selection, accept and cancel. Compare both text bounds and returned family/point size.

## Step 4 — Controls and keyboard behavior

### 18. Decimal and integer spin boxes

**Problem / impact — Source + probe.** P:125–136 gives both fields a maximum of 100. QP:103–110 sets only the integer range. Qt `qspinbox.cpp:1173–1178` and the actual page probe confirm decimal 0–99.99, two decimals, step 0.25.

1. Give integer and decimal independent typed specifications. Use decimal hundredths or equivalent exact formatting, retaining integer 0–100. Test actual Qt stepping at the last partial step.
2. Match locale separator, displayed trailing zeros, intermediate draft, invalid input correction, focus commit, arrow disablement, wheel and press-and-hold.
3. Keep the decimal independent; integer, slider, dial and progress share one committed value without delayed stale frames.

**Pass:** compare entering `1`, `1.2`, `99.75`, `99.99`, `100`, negative, blank and excess precision; repeat step at both limits. Confirm decimal edits never move the dial.

### 19. Editable combo, Options and mnemonics

**Problem / impact — Source + probe.** P:110–119 compares exact strings. K:1310–1358 provides a field and list. Qt supplies case-insensitive completion and InsertAtBottom (`qcombobox.cpp:1549,1612,2142`). QP:50,68,96 uses mnemonics and InstantPopup; P:54–77 toggles a popover on activation.

1. Match prefix completion, selection suffix, duplicate matching and submission separately. Preserve current index while editing a draft and compare blur, Escape and invalid/no match.
2. Match popup highlight, keyboard movement, mouse press-drag-release, F4, Alt+Down, wheel and scrolling. Use the native menu behavior from issue 09 for Options.
3. Match press-time popup opening and drag into Reset count. Verify actual mnemonic assignment for Increment and Line edit before wiring shortcuts.

**Pass:** type `wo`, `work`, `Work`, `Travel` twice, cancel and reopen. Compare list contents, index, draft selection and count after every operation. Test held Options, outside dismissal and keyboard reset.

### 20. Slider, dial, progress and KDE capacity

**Problem / impact — Observed + source.** K:420–424 changes the middle-click value once but does not enter thumb drag there. Qt `qslider.cpp:325–409` assigns handle control after an absolute press; runtime hints are middle absolute and left page. K:169–178 uses solid rectangles where B `breezehelper.cpp:1204–1218` outlines and blends rounded grooves.

1. Trace button ownership, press offset, movement, capture loss, repeat target, stopping and release. Maintain a middle-button drag until release. Verify that Sati exposes held/released middle state; isolate any missing input primitive before promising support.
2. Derive hit rectangles and handle travel from style geometry. Match key, wheel, page, repeat and dial dead-zone behavior against Qt. Inspect actual Breeze dial paint before adding notches solely because QP calls `setNotchesVisible(true)`.
3. Route progress and capacity through shared Breeze groove/contents logic (`breezestyle.cpp:1430,6289–6304`). Derive outline, alpha, radius, tiny-fill clipping and text allocation from palette group and metrics. KF `kcapacitybar.cpp:155–190` uses a progress option, not a distinct data range.
4. Reproduce active and inactive states separately. In image 8 Sati filled/remainder pixels were `#949699/#c6c8c9`, Qt `#dfe0e1/#d2d3d4`; these are regression samples, not universal paint constants.

**Pass:** values 0, 1, 42, 63, 99, 100; hold page beyond the pointer, middle-drag across both ends, reverse, release outside, rotate the dial across the gap. Compare all linked values and settled crops.

**Progress/capacity implementation:** Both now use a 6 px rounded groove and contents, a 1 px outline at the reference frame contrast, and the Breeze alpha blend against the window palette role. The label reserves at least the width of “100%”, sits 4 px from the groove, and is inset 2 px from the right. The inactive outline and fill use the inactive accent. Qt truncates determinate fill widths to whole logical pixels; Sati's percentage sizing currently retains fractional widths. Slider and dial acceptance remains open.

**Measured:** The 330×22 fixture covered 0, 1, 42, 63, 99 and 100%, plus capacity at 63 GB of 100 GB, using the live reference palette and Noto Sans at scale 1. Sati's interior colors were within one RGB level of Breeze in both the active and inactive palettes. At 1%, Qt clipped the fill at 2 px and Sati at 2.91 px. Qt's repeated captures and Sati's focus-restored capture had zero differences against their respective baselines. Across apps the outline, label metrics/rasterization and fractional fill edges still differ.

**Slider behavior:** The live 344×20 Qt control returned false for `SH_Slider_StopMouseOverSlider`. Holding the groove at x=203 from value 42 ran 52, 62, 72, 82, 92, 100; the replay uses that sequence rather than stock-style assumptions about stopping at the pointer. Middle press now owns the thumb until release and uses Qt's 9 px absolute-set offset. The replay also covers both endpoints, reversal, and release outside the slider. Wheel behavior and exact slider/dial painting remain open.

### 21. Shortcuts, date, time and calendar

**Problem / impact — Source; some interactions unverified.** K:624–705 implements its own chord/timer logic; K:759–765 hard-codes US date/time patterns. Qt `qkeysequenceedit.cpp:309–420` handles finishing combinations and release timing; `qdatetimeedit.cpp:1345,1989–2003` uses locale and calendar rules.

1. Trace first key, modifier-only input, shifted punctuation, repeat, Tab/Backtab, focus loss, four chords, Backspace and the one-second release timer. Retain already matching paths. Scope the SDL event watcher to the owning active window.
2. Derive section order, separators, day/month padding, year interpretation, AM/PM or 24-hour display and first weekday from the target locale. Match digit buffering, section advance, Tab, arrows, wheel and invalid date correction.
3. Compare calendar opening month, today/current/selected states, month menu, year editing, adjacent-month days, week numbers and Escape rollback. Match popup bounds at screen edges.

**Pass:** replay Ctrl+K and multi-chords; test en_US and one 24-hour locale, noon/midnight, Jan 31, leap/non-leap February, year boundaries and cancel after navigation. Report unimplemented locales explicitly.

## Step 5 — Layouts and KDE-specific controls

### 22. Tabs: preserve requested movement and verify edge cases

**Problem / impact — Probe + investigate.** QP:319 creates stationary tabs; the page probe confirms `movable=false`. P:510 explicitly enables movement. K:237–354 is horizontal north/LTR. Treat movement as the requested extension, not evidence of stock behavior or an error to remove.

1. Compare normal paint, selection and focus to the stock showcase; compare dragging only to an otherwise identical reference with `setMovable(true)`. Store this flag in every trace.
2. Check `qtabbar.cpp:2051–2155,2207–2268,2373–2380` against tab hit testing, integer rounding, translated leading/trailing edge, strict Manhattan threshold, half-width crossing, displaced offsets and release duration.
3. Preserve selection by stable key. Compare time-stamped trajectories before adjusting the existing 250 ms easing. Test interruption, reverse movement, missed pointer events, jumping over two tabs, unequal widths, first/last boundaries and loss of capture.
4. Measure overflow buttons, clipping, keyboard navigation and RTL separately. Add supported cases deliberately and keep unsupported orientations outside any parity claim.

**Pass:** at the measured threshold 10, test distances 9/10/11 including diagonal motion; compare order while held, selected content after release, intermediate positions and final alignment. Repeat the existing drag replay.

### 23. Section browser, toolbox and scroll area

**Problem / impact — Source.** QP:322–361 uses `QTextBrowser`, `QToolBox` and `QScrollArea`. P:516–609 substitutes labels, a fixed 96 px boxed header with side lines and a generic pane. K:35 defaults to no wrapping. Breeze `breezehelper.cpp:743` draws a continuous curved toolbox path.

1. Reuse issue 10's heading/paragraph metrics for selectable wrapped section content. Match margins and blank area while dragging the splitter.
2. Compute toolbox title width from metrics and implement Breeze's continuous path, including corners, pixel alignment, selected/hover outline and panel spacing. Keep each Name draft independent.
3. Measure all 24 row positions, viewport, clipping, scrollbar policy and focus reveal. Restore scroll position and checked state by stable identity after changing or moving tabs.

**Pass:** visit every section, make the browser narrow enough to wrap, edit all three panels, check first and last items, then reorder tabs and return. Compare text, scroll state and images.

### 24. Password masking and reveal state

**Problem / impact — Observed + probe.** `src/text_edit.odin:471–479` masks with U+2022. Qt's style hint is U+25CF. The seven dots measured 3 vs 10 px high. QP:387–389 sets the password **before** changing reveal mode. KF `kpasswordlineedit.cpp:118–126,186–190` and the actual probe show the initial reveal action is hidden.

1. Implement mask selection via a KDE-specific editable display mapping in K, without changing generic password defaults. If no supported hook can preserve editing semantics, record the required API gap. Do not overlay circles over an independently laid-out text field.
2. Match Qt's display unit count for non-BMP and combining input by probing it. Map real offsets, masked advances, hit testing, selection, scrolling, IME and deletion consistently.
3. Reproduce reveal availability for this initialization order, then test clearing and retyping before deciding when to show a toggle. Preserve password clipboard restrictions. Never trace cleartext.

**Pass:** seven correctly sized circles at startup, matching width and cursor positions, hidden initial toggle, correct editing and no cleartext in artifacts.

### 25. KDE date combo and color button

**Problem / impact — Source + probe.** K:1446–1525 handles draft submission and popup controls but lacks KF's closed-field date-stepping logic. `kdatecombobox.cpp:363–387,449–462` maps Up/Down to ±day, PageUp/PageDown to ±month and wheel to ±day. The actual page advanced Jan 31, 2024 to Feb 29 on PageUp.

1. Route keys and wheel to the focused combo without also scrolling the page. Apply date range checks and month-end clamping; synchronize the draft, selected date and popup month.
2. Compare invalid text on blur, typed year, relative actions, week choices, menu acceptance and cancellation. Keep KDE's full-year format separate from Controls' short date.
3. Compare `KColorButton` frame, swatch inset, keyboard activation and accepted/canceled color with P:645–650 and K:1362–1371. Test changing the swatch twice and then opening the separate Dialogs picker.

**Pass:** Jan 31 leap case, both day directions, page keys, wheel, invalid entry and Escape. Canceled color changes never alter the previous swatch or Dialogs result.

### 26. Editable list: live rename, selection and action boundaries

**Problem / impact — Probe + source.** P:727–785 updates a selected value on Add/submit. KF `keditlistwidget.cpp:337–375` updates the selected model row on `textChanged`. The actual page showed `Renamed` before Add. The screenshot's differing selection is not itself a startup defect.

1. Model current index, selected index, draft and focus independently. On selection synchronize the edit field without writing back to the old row.
2. Apply edits to the selected row as typed. Mirror KF's signal blocking when clearing programmatically. Follow `addItem()` lines 431 onward for duplicate detection, clearing, deselection and post-action focus; the probed default `checkAtEntering` is false.
3. Match Add/Return, Remove, Move Up/Down and first/middle/last button states. Compare empty text, duplicate, case variant, renaming to an existing value and removal of the last item.
4. Give the list a scrolling viewport, keyboard navigation and selected-row reveal; match collapse/expand sizing and focus. Capture both empty and Screenshots-selected states.

**Pass:** compare model, draft, selection, focus and enabled actions after **each character** and operation. Add enough entries to exceed the viewport and move one across its boundary.

### 27. Warning, rating, busy indicator and LED

**Problem / impact — Source; visual impact varies.** P:614–629,681–700 toggles a Boolean banner and plays 30 fps frames. QP:369–372,403–425 uses `KMessageWidget::animatedShow`, `KBusyIndicatorWidget` and `KLed`. KF `kbusyindicatorwidget.cpp:23–35,103` rotates a themed icon over two seconds. The current 60-frame cycle also takes two seconds; timing alone does not establish matching frames.

1. Derive warning background, border, icon, close affordance, text inset and height from the reference. Trace show/hide geometry, easing, interrupted transitions and disabled animations. Reflow surrounding content during the transition.
2. Compare star hover, press, leave, repeated click and gap hit tests with KF `kratingwidget.cpp:128–186`. Preserve five whole stars at 22 px, initially three, and press-time updates if confirmed. Test theme-specific preview and empty assets.
3. Verify icon pivot, rotation direction, interpolation, first visible frame, pause/restart and scaling. Compare LED on/off and hidden busy-widget space. Replace pre-rendered frames only if they differ materially from the sampled reference; document any residual frame mismatch.

**Pass:** timed crops at 0/250/500/1000/1500/2000 ms; stop, restart, close and restore banner, collapse the list while animating. No idle repaint loop after stopping.

## Step 6 — Delivery and regression gates

1. **Baseline first:** archive issue 01–02 manifests, originals, paired images, traces and negative controls before fixes. Record a failing reproduction per confirmed issue. Track investigations as unresolved until an experiment identifies the first divergence.
2. **One dependency group per change:** shared paint/metrics → shell and views → window prototype and dialogs → controls → layouts and KF. Run affected checks after each group; rerun all consuming pages after a shared change. Do not silently change references.
3. **Independent build:** from `examples/kde_showcase` run `odin run .` without environment overrides or exported files. From the root run the checks below using a fresh output directory. Check runtime dependencies and launched subprocesses; optional oracle tools must not be needed to open a page or dialog.
4. **Interaction proof:** extend the existing replay to target independent child windows, semantic control rectangles and paired reference traces. Preserve real mouse tests for movement, splitters and screen picking. Include focus loss, keyboard-only use, tiny windows, resized dialogs and repeated open/close.
5. **Visual proof:** supply all six aligned pages, four dialog families plus file-provider evidence, each popup, icon/state sheets, tree close-ups and tab-drag frames. Include parent and child together. List unexplained pixels and states without evidence rather than averaging them away.
6. **Scope check:** compare pre/post hashes for protected and pre-existing modified files. Check the Odin example contains no C++ sources or generated executables. Record current source revisions and actual commands/results.

```sh
# From the Sati checkout, after implementation
set -eu
out=$(mktemp -d /tmp/opencode/sati-parity.XXXXXX)
mkdir -p "$out/pages"
odin check src -no-entry-point -warnings-as-errors
odin check src -no-entry-point -warnings-as-errors -define:SATI_SYSTEM_SDL=true
odin check examples/kde_showcase -warnings-as-errors
odin check examples/kde_showcase -warnings-as-errors -define:SATI_SYSTEM_SDL=true
odin test src -linker:lld
odin test src/layout -linker:lld
odin test src/renderer -linker:lld
odin build examples/kde_showcase -warnings-as-errors -linker:lld -out:"$out/showcase"
"$out/showcase" --capture "$out/pages"
examples/kde_showcase/verify-input.sh "$out/showcase" "$out/input"
git diff --check
```

These commands exercise Sati. They do **not** replace the paired Qt comparator specified in issue 02, which still needs implementation.

### Required status for each issue

Record `ID | exact fixture and profile | source revision | failing evidence | fix | post-fix evidence | remaining differences | status`. Allowed statuses: **unmeasured**, **reproduced**, **implemented/unverified**, **verified for named cases**, **blocked**. A screenshot-only match does not close a behavioral issue. A replay-only match does not close a painting issue. A missing reference or inaccessible renderer capability is a blocker, not a pass.
