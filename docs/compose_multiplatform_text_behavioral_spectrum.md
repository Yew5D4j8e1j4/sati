# Compose Multiplatform Text Subsystem: Complete Behavioral Specification

**Repositories & Commits Inspected**
- **Wrapper, Tutorials & Release History**: [`compose-multiplatform`](file:///home/antigravity/compose-multiplatform/CHANGELOG.md) (`efaaa127cd3dcbc1c684cbadb8be32bae5f3c905`, 1.12.0 cycle)
- **Core Runtime & Platform Engines**: [`compose-multiplatform-core`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicTextField.kt) (`16508274fd94da8d3404e73c2e3e3961515ddb64`)

---

## Table of Contents
1. [Architecture Overview & Feature Flags](#1-architecture-overview--feature-flags)
2. [Text State, Gap Buffer, Rich Styles, Transformations & Wedge Mapping](#2-text-state-gap-buffer-rich-styles-transformations--wedge-mapping)
3. [Pointer, Touch & Multi-Widget Selection Gestures](#3-pointer-touch--multi-widget-selection-gestures)
4. [Cursor, Selection Handles, Auto-Scroll & Drag-and-Drop](#4-cursor-selection-handles-auto-scroll--drag-and-drop)
5. [Magnification & Clamping the Magnifier to the Text Axis](#5-magnification--clamping-the-magnifier-to-the-text-axis)
6. [Selection Toolbar & Context Menu System](#6-selection-toolbar--context-menu-system)
7. [Undo & Redo Architecture](#7-undo--redo-architecture)
8. [Hardware Keyboard Navigation, Shortcuts & Unicode Deletion](#8-hardware-keyboard-navigation-shortcuts--unicode-deletion)
9. [Secure/Password Fields, Stylus Handwriting, Links, AutoSize & Semantics](#9-securepassword-fields-stylus-handwriting-links-autosize--semantics)
10. [Master Cross-Platform Behavioral & Constants Reference](#10-master-cross-platform-behavioral--constants-reference)

---

## 1. Architecture Overview & Feature Flags

Compose Multiplatform maintains **three distinct text interaction pipelines** inside `androidx.compose.foundation.text`:

```mermaid
flowchart TD
    subgraph BTF2["1. State-Based Editable Text (BTF2)"]
        TFS["TextFieldState\n(PartialGapBuffer + TextUndoManager + TextStyleBuffer)"] --> TTFS["TransformedTextFieldState\n(Input / Output / Codepoint Transformations + OffsetMappingCalculator)"]
        TTFS --> DecMod["TextFieldDecoratorModifierNode\n(Focus, IME Session, Key/Pointer Input, DnD, Semantics)"]
        TTFS --> CoreMod["TextFieldCoreModifierNode\n(Scroll, Cursor, Selection Draw, Auto-Scroll, Magnifier, Toolbar)"]
        DecMod <--> TFSS["TextFieldSelectionState\n(Gestures, Handles, Clipboard, Smart Selection)"]
        CoreMod <--> TFSS
    end

    subgraph BTF1["2. Value-Based Editable Text (Legacy BTF1)"]
        TFV["TextFieldValue / String"] --> EP["EditProcessor + LegacyTextFieldState + text/UndoManager"]
        EP --> VT["VisualTransformation + OffsetMapping"]
        VT --> TFSM["TextFieldSelectionManager\n(CoreTextField Gestures, Handles, Toolbar, Magnifier)"]
    end

    subgraph StaticSel["3. Static Multi-Widget Selection"]
        SC["SelectionContainer / DisableSelection"] --> Reg["SelectionRegistrarImpl"]
        Reg --> SM["SelectionManager\n(Cross-Widget Sorting, Anchor/Focus Layout, Auto-Scroll)"]
        SM --> BT["BasicText + SelectionController + MultiWidgetSelectionDelegate"]
    end
```

### 1.1 The Three Pipelines
1. **BTF2 (`BasicTextField(state: TextFieldState)`)** — Defined in [BasicTextField.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicTextField.kt#L166-L558). Hoists mutable state via [`TextFieldState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L81-L580), separates input filtering ([`InputTransformation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/InputTransformation.kt#L46-L78)) from visual formatting ([`OutputTransformation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/OutputTransformation.kt#L37-L58)), avoids async round-trip race conditions with the IME, supports `SpanStyle`/`ParagraphStyle` ranges, and drives selection via [`TextFieldSelectionState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L92-L2011).
2. **Legacy BTF1 (`BasicTextField(value: TextFieldValue / String)` -> `CoreTextField`)** — Defined in [BasicTextField.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicTextField.kt#L720-L1108) and [CoreTextField.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/CoreTextField.kt#L180-L790). Uses immutable `TextFieldValue` callbacks (`onValueChange`), `VisualTransformation` + manual `OffsetMapping`, character-budgeted snapshot [`UndoManager`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/UndoManager.kt#L35-L111), and [`TextFieldSelectionManager`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/TextFieldSelectionManager.kt#L95-L1506).
3. **Static Multi-Widget Selection (`SelectionContainer` + `BasicText`)** — Defined in [SelectionContainer.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionContainer.kt#L51-L185) and [SelectionManager.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L87-L1812). Aggregates arbitrary numbers of read-only [`BasicText`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicText.kt) nodes via `LocalSelectionRegistrar` ([`SelectionRegistrarImpl`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionRegistrarImpl.kt)), sorting them geometrically at selection time (`2D` `y` then `x`) and managing cross-widget selection handles, copy, auto-scroll, and magnification. [`DisableSelection`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionContainer.kt#L68-L73) provides `LocalSelectionRegistrar provides null` for subtrees that must be excluded.

### 1.2 Runtime Feature Flags & Platform Defaults
All runtime flags live in [ComposeFoundationFlags.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L1-L444), [ComposeFoundationFlags.android.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.android.kt#L1-L21), [ComposeFoundationFlags.skiko.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.skiko.kt#L1-L21), and [IosComposeUiTextFlags.ios.kt](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui-text/src/iosMain/kotlin/androidx/compose/ui/text/IosComposeUiTextFlags.ios.kt#L1-L35):

| Flag | Default Value | Behavioral Effect |
| :--- | :--- | :--- |
| [`isNewContextMenuEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L87) | **`true` on Android**; **`false` on Skiko** (Desktop, iOS, Web) | Switches between the legacy `LocalTextToolbar` / `ContextMenuArea` pipeline and the new modifier-stack `TextContextMenuDataNode` + `TextContextMenuToolbarProvider` pipeline. |
| [`isSmartSelectionEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L73) | `true` | Enables [`PlatformSelectionBehaviors`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/PlatformSelectionBehaviors.kt#L40-L85) (`TextClassifier` smart word expansion & action classification on Android API 28+). |
| [`isSelectionAutoScrollEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L350) | `true` | Enables continuous edge auto-scrolling when dragging selection outside a [`SelectionContainer`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L688-L772) inside a scrollable container without jiggling the pointer. |
| [`isMouseSelectionBetweenTextEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L365) | `true` | Allows starting and dragging a mouse selection in empty whitespace *between* `BasicText` children inside a `SelectionContainer`. |
| [`isBasicTextFieldStyledTextEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L316) | `true` | Enables rich `SpanStyle` and `ParagraphStyle` interval tracking in `TextFieldState` / `TextFieldBuffer`. |
| [`isBasicTextFieldOutputTransformationOnlyEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L291) | `true` | Uses [`SingleLineOutputTransformation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/SingleLineOutputTransformation.kt#L27-L53) instead of `SingleLineCodepointTransformation` when `codepointTransformation == null`. |
| [`isTextFieldWaitWindowFocusForInputSessionEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L244) | `true` | Waits for `WindowInfo.isWindowFocused == true` before starting a platform IME text input session. |
| [`isBasicTextFieldSizeOptimizationEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L261) | `true` | Replaces three stacked size modifiers (`heightForSingleLineField`, `heightInLines`, `textFieldMinSize`) with a single `Modifier.textFieldSize`. |
| [`IosComposeUiTextFlags.isNativeTextInputEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui-text/src/iosMain/kotlin/androidx/compose/ui/text/IosComposeUiTextFlags.ios.kt#L33) | **`true` (iOS)** | Routes iOS `BasicTextField` (both BTF1 and BTF2) through a synchronized transparent UIKit text view (`usingNativeTextInput`) unless overridden per field via [`PlatformImeOptions`](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui-text/src/iosMain/kotlin/androidx/compose/ui/text/input/PlatformImeOptions.ios.kt#L68-L135). |

> [!IMPORTANT]
> **iOS Dual Execution Modes (`usingNativeTextInput`)**: On iOS, [BasicTextField.ios.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/BasicTextField.ios.kt#L77-L269) checks `keyboardOptions.shouldUseNativeTextInput()` (which reads `PlatformImeOptions.usingNativeTextInput`, defaulting to `IosComposeUiTextFlags.isNativeTextInputEnabled == true`). When **`true`**, a native UIKit `UITextField`/`UITextView` overlay ([`TextInputContainer`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/BasicTextField.ios.kt#L170-L246)) renders the live caret, selection highlight, native handles, loupe magnifier, Apple Pencil Scribble, spell-check (`spellCheckingType`, automatically disabled when `KeyboardOptions.autoCorrectEnabled == false`), and `UIEditMenuInteraction` while Compose draws the text glyphs (hiding Compose glyphs during multiline native scrolling to prevent desync). When **`false`**, Compose's Skia-rendered Cupertino implementation (`SelectionHandles.ios.kt`, `TextFieldMagnifierNode.ios.kt`, `TextFieldSelectionState.ios.kt`) executes everything directly on the Compose canvas.

---

## 2. Text State, Gap Buffer, Rich Styles, Transformations & Wedge Mapping

### 2.1 `TextFieldState`, `PartialGapBuffer`, and Edit Lifecycle
[`TextFieldState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L81-L580) owns the canonical `TextFieldCharSequence` (`text`, `selection`, `composition`, `highlight`, `textStyleBuffer`).
- **Storage**: Backed by [`PartialGapBuffer`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/GapBuffer.kt#L196) inside [`TextFieldBuffer`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldBuffer.kt#L68-L995) for $O(1)$ localized insertions/deletions around the cursor, plus a [`ChangeTracker`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/ChangeTracker.kt) recording non-overlapping `(preRange, postRange)` deltas.
- **Public Mutation Modes**:
  1. [`edit { ... }`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L211-L237): Opens a `TextFieldBuffer` transaction, commits text/selection/style changes, clears any active IME `composition`, **bypasses `InputTransformation`**, and records a non-merging (`canMerge = false`) undo entry (`TextUndoBehavior.NeverMerge`). Re-entrant `edit` calls throw `IllegalStateException`.
  2. [`setTextAndPlaceCursorAtEnd(text)`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L583-L589) & [`setTextAndSelectAll(text)`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L596-L602): Replace all text via `edit`.
  3. [`clearText()`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L609-L614): Deletes `0..length` via `edit`.
  4. [`onTextChanged` Constructor Callback](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L118-L135): Invoked synchronously after committed text content changes (both user and programmatic edits, including undo/redo), **not** on selection-only or composition-only changes, within `Snapshot.withoutReadObservation` unless already in a write observer.

### 2.2 Selection Adjustment on Programmatic/External Edits (`adjustTextRange`)
When text is mutated inside [`TextFieldBuffer.replace`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldBuffer.kt#L252-L295) without explicitly setting `selection`, [`adjustTextRange`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldBuffer.kt#L1042-L1119) updates existing `selection` (and `composition`/`highlight`) ranges deterministically relative to replaced `[replaceStart, replaceEnd)` of new length `newLength` ($\Delta = \text{newLength} - (\text{replaceEnd} - \text{replaceStart})$):
- **Disjoint before edit** (`range.max <= replaceStart`, except collapsed insertion at exact cursor): unchanged.
- **Disjoint after edit** (`range.min >= replaceEnd` and not both collapsed at `replaceStart`): shifted by $+\Delta$.
- **Edit strictly inside range** (`range.min <= replaceStart && replaceEnd <= range.max`, non-identical): end expands/shrinks by $+\Delta$.
- **Edit completely covers range** (`replaceStart <= range.min && range.max <= replaceEnd`): collapses to the **end** of the newly inserted text (`replaceStart + newLength`).
- **Partial overlap on start**: `min` snaps to `replaceStart + newLength`, `max` shifts by $+\Delta$.
- **Partial overlap on end**: `max` snaps to `replaceStart`.

### 2.3 Rich Styled Text, `TrackedRange`, and `ExpandPolicy`
When `isBasicTextFieldStyledTextEnabled == true`, [`TextFieldBuffer`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldBuffer.kt#L570-L988) and [`TextStyleBuffer`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextStyleBuffer.kt#L42-L295) maintain `SpanStyle` and `ParagraphStyle` intervals inside a mutable interval tree (`IntIntervalTree`), exposed read-only via [`TextFieldState.textStyles`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldTextStyles.kt#L43-L125).

[`ExpandPolicy`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TrackedRange.kt#L59-L105) controls whether inserting text exactly at the boundary of a [`TrackedRange`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TrackedRange.kt#L28-L55) (or style) expands that range:

| `ExpandPolicy` | Bitmask | Insertion at `range.start` | Insertion at `range.end` | Default Usage |
| :--- | :--- | :--- | :--- | :--- |
| `InsideOnly` | `0b00` | Shifts start right (excluded) | Excluded | Closed tokens/mentions; returned when range is removed |
| `AtStart` | `0b01` | Included in range | Excluded | Prefix-sticky ranges |
| `AtEnd` | `0b10` | Shifts start right (excluded) | **Included in range** | Default for [`addStyle(SpanStyle, range)`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldBuffer.kt#L617) & `ParagraphStyle` (typing at end of bold text continues bold) |
| `AtBoth` | `0b11` | Included in range | Included in range | Sticky formatting on both edges; allows **0-length collapsed style markers** at the cursor so typing immediately adopts the toggled style! |

### 2.4 Transformation Pipeline (`Input` -> `Output` -> `Codepoint`)
[`TransformedTextFieldState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TransformedTextFieldState.kt#L58-L795) mediates four coordinate spaces:

```mermaid
flowchart LR
    U["1. Untransformed Text\n(TextFieldState.text)"] -- "User Edit Only:\nInputTransformation.transformInput()" --> U
    U -- "OutputTransformation.transformOutput()\n+ OffsetMappingCalculator" --> O["2. Output Text\n(Formatted / SingleLine)"]
    O -- "CodepointTransformation.transform()\n(1:1 codepoint -> codepoint)" --> V["3. Visual Text\n(Laid out by TextLayoutState)"]
    U <-- "IME / Platform View\n(Untransformed or Output)" --> IME["Platform IME"]
```

1. **[`InputTransformation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/InputTransformation.kt#L46-L333)** (runs **only** on user-initiated edits: IME, hardware typing, paste, cut, drag-and-drop, handwriting, accessibility `SetText` — **never** on `state.edit {}` or undo/redo):
   - [`InputTransformation.allCaps(locale)`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/InputTransformation.kt#L151-L198): Uppercases only newly inserted/replaced substrings and provides `KeyboardOptions(capitalization = Characters)`.
   - [`InputTransformation.maxLength(maxLength)`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/InputTransformation.kt#L211-L265): Rejects user edits via `revertAllChanges()` if `length > maxLength` (`maxLengthInChars` / `maxLengthInCodepoints`).
   - [`InputTransformation.byValue { current, proposed -> ... }`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/InputTransformation.kt#L117-L143): Value-diffing adapter.
   - Chaining: `first.then(second)` merges `keyboardOptions` and `applySemantics` in order; if `first` reverts all changes or leaves zero changes, `second` still runs against the buffer.
2. **[`OutputTransformation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/OutputTransformation.kt#L37-L58)**:
   - Mutates a copy of `untransformedText` on read (derived state) to insert/remove decorative prefix/suffix/separators (e.g., phone formatting `(123) 456-7890`) or styles, without mutating `TextFieldState`.
   - [`SingleLineOutputTransformation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/SingleLineOutputTransformation.kt#L27-L53): Applied automatically when `lineLimits == TextFieldLineLimits.SingleLine`: replaces every `\n` (`U+000A`) with `' '` (`U+0020`) and every `\r` (`U+000D`) with zero-width no-break space `'\uFEFF'` so line count stays `1` while preserving 1:1 character offsets.
3. **[`CodepointTransformation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/CodepointTransformation.kt)** (internal, used by `BasicSecureTextField` and legacy single-line fallback): Maps `(codepointIndex, codepoint) -> transformedCodepoint`. Even if a supplementary 2-`Char` UTF-16 surrogate pair maps to a 1-`Char` BMP bullet `'\u2022'` (changing `Char` length!), [`OffsetMappingCalculator`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/OffsetMappingCalculator.kt#L42-L418) tracks exact UTF-16 `Char` offset deltas.

### 2.5 Bidirectional Offset Mapping & `SelectionWedgeAffinity`
[`OffsetMappingCalculator`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/OffsetMappingCalculator.kt#L42-L418) records a flat array of symmetric `[untransformedStart, untransformedLen, transformedLen]` operations:
- **`mapFromSource(offset): TextRange`** (Untransformed -> Visual):
  - An insertion of decorative text (e.g., `"-"`, where `untransformedLen == 0, transformedLen == 1`) at source index $k$ maps source offset $k$ to a **2-endpoint wedge** `TextRange(visualStart, visualEnd)`.
  - A deletion (`untransformedLen > 0, transformedLen == 0`) collapses all interior source offsets to a single visual point.
  - A N-to-M replacement (`untransformedLen > 0, transformedLen > 0`) maps interior source offsets to `TextRange(visualStart, visualEnd)`.
- **`mapFromDest(offset): TextRange`** (Visual -> Untransformed): Symmetric inverse! Tapping or arrow-keying onto an uneditable decorative `" - "` inserted by an `OutputTransformation` maps to the single untransformed offset between the digits, **and** sets [`SelectionWedgeAffinity`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TransformedTextFieldState.kt#L733-L751) (`WedgeAffinity.Start` vs `WedgeAffinity.End`):
  - If the user taps or arrows onto the **left** side of a decorative wedge, `WedgeAffinity.Start` renders the visual cursor before the wedge (`visualStart`).
  - If the user taps or arrows onto the **right** side of the wedge, `WedgeAffinity.End` renders the visual cursor after the wedge (`visualEnd`).
  - Cursor **never** lands inside an inserted `OutputTransformation` wedge, and typing/deleting operates seamlessly on the underlying untransformed characters.

---

## 3. Pointer, Touch & Multi-Widget Selection Gestures

### 3.1 Input Mode Detection (`Touch` vs `Mouse`)
[`SelectionGestures.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionGestures.kt#L81-L125) inspects every pointer stream on `PointerEventPass.Initial` via `awaitDown()`:
- **`PointerEvent.isMouseOrTouchPad()`**:
  - **Skiko** ([SelectionGestures.skiko.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/selection/SelectionGestures.skiko.kt#L22-L24)): `changes.fastAll { it.type == PointerType.Mouse }`.
  - **Android** ([SelectionGestures.android.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/selection/SelectionGestures.android.kt#L24-L34)): `changes.fastAll { it.type == PointerType.Mouse } || motionEvent.isFromSource(InputDevice.SOURCE_MOUSE) || motionEvent.isFromSource(InputDevice.SOURCE_TOUCHPAD)` (crucial because Android laptops emit `TOOL_TYPE_FINGER` with `SOURCE_MOUSE` for 1-finger trackpad drags).
- **`isInTouchMode` / `isDirectTouchInteraction`**:
  - Switching to mouse immediately hides touch selection handles and floating touch toolbars (`isDirectTouchInteraction = false`).
  - Touching the screen flips `isDirectTouchInteraction = true`.

### 3.2 Multi-Click & Multi-Tap Detection (`ClicksCounter`)
[`ClicksCounter`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionGestures.kt#L341-L368) increments `clicks` (`1 -> 2 -> 3 -> ...`) iff **both** conditions hold between consecutive presses:
$$\Delta t = \text{newClick.uptimeMillis} - \text{prevClick.uptimeMillis} < \text{viewConfiguration.doubleTapTimeoutMillis}$$
$$\|\text{newClick.position} - \text{prevClick.position}\|_2 < \text{viewConfiguration.pointerSlop}(\text{newClick.type})$$
Note: Touch Slop is scaled by pointer type (`PointerType.Mouse` uses a tiny mouse slop `0.125.dp`, `PointerType.Stylus` uses stylus slop, `PointerType.Touch` uses full touch slop `18.dp` on Android / `10.dp` on iOS).

### 3.3 Complete Mouse Selection Matrix
Implemented in [`mouseSelection`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionGestures.kt#L158-L227) (primary button only: `event.buttons.isPrimaryPressed`):

| Mouse Gesture | Initial Selection Action (on `Down`) | Drag Adjustment Mode (on `Move`) | Notes |
| :--- | :--- | :--- | :--- |
| **Single Click (`clicks == 1`)** | Places collapsed cursor at clicked offset (`SelectionAdjustment.None`) | `SelectionAdjustment.None` (character-by-character) | Clears previous selection immediately on press |
| **Double Click (`clicks == 2`)** | Selects word at offset (`SelectionAdjustment.Word`) | `SelectionAdjustment.Word` (word-by-word) | On Android API 28+, also launches async `suggestSelectionForLongPressOrDoubleClick` when release occurs without drag! |
| **Triple+ Click (`clicks >= 3`)** | Selects paragraph (`SelectionAdjustment.Paragraph`, `\n`-bounded) | `SelectionAdjustment.Paragraph` (paragraph-by-paragraph) | Includes trailing content up to `\n` |
| **`Shift + Click`** | [`onExtend`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L884-L903): Preserves existing `selection.start` anchor, moves `selection.end` to clicked offset (`SelectionAdjustment.None`) | [`onExtendDrag`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L1582-L1606): Continuously updates `end` in `SelectionContainer` & BTF1 | **Subtle BTF2 Quirk**: In [`TextFieldMouseSelectionObserver.onExtendDrag`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L905-L908), `onExtendDrag` currently logs and returns `true` without updating selection (so `Shift+Click` works on `Down`, while `Shift+Drag` does not continuously track in BTF2). |
| **Right-Click (Secondary)** | Opens Desktop/Web Context Menu | None | On **macOS**, right-clicking outside an existing selection automatically selects the word under the pointer first ([`ContextMenu.macos.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/macosMain/kotlin/androidx/compose/foundation/text/ContextMenu.macos.kt#L26-L40) & [`ContextMenu.desktop.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/ContextMenu.desktop.kt#L172-L176)). |

### 3.4 Complete Touch & Stylus Selection Matrix (Android, Desktop, Web vs iOS)
Touch behavior diverges deliberately between **Android/Desktop/Web** and **iOS** ([`FirstLongPressSelectionAdjustment`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/selection/SelectionGestures.ios.kt#L20) and [`detectTextFieldTapGestures` / `detectSelectionHandleDragGestures`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.ios.kt#L58-L295)):

| Touch Gesture | Android / Desktop / Web (`BasicTextField`) | iOS Skia Mode (`usingNativeTextInput = false`) | Static `SelectionContainer` |
| :--- | :--- | :--- | :--- |
| **Single Tap** | Requests focus & IME; calls `placeCursorAtNearestOffset`; sets `TextToolbarState.None`; shows `CursorHandle` (Android only, if non-empty & writable). | Calls Cupertino [`determineCursorDesiredOffset`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/TextFieldDelegate.skiko.kt#L80-L136) (snaps to word start/end for Latin/Cyrillic; stays character-exact for CJK!). If already focused and cursor **did not move**, toggles `TextToolbarState.Cursor` ON! | Clears active selection (`onRelease`) and hides toolbar. |
| **Long Press on Text** | Fires `HapticFeedbackType.LongPress`; selects word (`SelectionAdjustment.Word`); activates `draggingHandle = SelectionEnd` (or `SelectionStart` if dragged backward in BTF1/`SelectionContainer`); triggers magnifier; on release runs Android `TextClassifier` smart selection + sets `TextToolbarState.Selection`. | [`IosTextFieldTextDragObserver`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.ios.kt#L166-L270): Places **collapsed caret** (`Handle.Cursor`) at finger, shows iOS Loupe Magnifier (`TextToolbarState.None`). Releasing *without* moving caret opens `TextToolbarState.Cursor` edit menu! | **Android/Desktop/Web**: `SelectionAdjustment.Word`. **iOS**: `FirstLongPressSelectionAdjustment == SelectionAdjustment.None` (selects character at offset, expands smoothly as finger drags). |
| **Long Press on Blank Space** (past line end / empty field) | Places collapsed cursor at nearest line end; sets `draggingHandle = Handle.Cursor`; shows magnifier; on release shows `TextToolbarState.Cursor`. | Moves collapsed caret (`Handle.Cursor`) with iOS Loupe; shows `Cursor` menu on stationary release. | Selects nearest edge offset if inside bounds (`SelectionMode.Vertical`). |
| **Long-Press + Drag** | **BTF2**: Extends word selection via `SelectionAdjustment.Word`, **prevents reversal** (`if (newSelection.reversed) newSelection = newSelection.reverse()`) so initial word stays included, and fires `TextHandleMove` haptics when selection changes. | Scrubs **collapsed caret** character-by-character (`placeCursorAtNearestOffset`) with live Loupe magnifier; hides edit menu on release if caret moved during drag. | Extends selection across all `Selectable` widgets using `SelectionAdjustment.Word` (or `None` on iOS). |
| **Double Tap** | Selects word (`SelectionAdjustment.Word`); shows `Selection` handles & toolbar on release. If dragged past touch slop before `longPressTimeoutMillis`, immediately drags selection by word! | Selects word (`SelectionAdjustment.Word`), fires `HapticFeedbackType.TextHandleMove`, shows iOS selection handles + `UIEditMenuInteraction` (`TextToolbarState.Selection`). Dragging extends by word. | Supported inside `SelectionGestures.touchSelectionSubsequentPress` (`clicks == 2` -> `Word`). |
| **Triple+ Tap** | Selects paragraph (`SelectionAdjustment.Paragraph`); draggable by paragraph if dragged immediately. | Selects paragraph (`SelectionAdjustment.Paragraph`), fires haptic, shows handles + edit menu; draggable by paragraph. | `clicks >= 3` -> `SelectionAdjustment.Paragraph`. |

### 3.5 Cupertino Smart Tap Caret Placement & CJK Exemption (`determineCursorDesiredOffset`)
On iOS (when `usingNativeTextInput == false` and `untransformedText == visualText`), single-tapping a `BasicTextField` runs [`determineCursorDesiredOffset`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/TextFieldDelegate.skiko.kt#L80-L136) with Unicode helpers in [StringHelpers.skiko.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/StringHelpers.skiko.kt#L244-L337):
1. **Line Edges**: If `offset == lineStart` or `offset == lineEnd`, returns `offset` unchanged.
2. **CJK Script Exemption ([`Int.isNeutralScript()`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/StringHelpers.skiko.kt#L262-L283))**: Checks codepoints at `offset` and `offset - 1`. If either belongs to CJK Radicals/Ideographs (`U+2E80..U+312F`, `U+3400..U+4DBF`, `U+4E00..U+9FFF`, `U+F900..U+FAFF`, `U+20000..U+3134F`), Hangul (`U+3130..U+318F`, `U+AC00..U+D7AF`), Bopomofo (`U+31A0..U+31FF`), CJK Compatibility Forms (`U+FE30..U+FE4F`), or Halfwidth/Fullwidth Forms (`U+FF00..U+FFEF`, including CJK punctuation — fixed in PR #3342), **returns exact character `offset`** without snapping to word boundaries!
3. **Whitespace & Non-Word Punctuation**: If tapping on whitespace or punctuation (`wordBoundary.length == 0`), scans forward along the current line to the start of the next non-whitespace word (or `lineEnd` if trailing whitespace).
4. **Half-Word Midpoint Snap**: Counts actual Unicode codepoints (`symbolsCount`) inside `wordBoundary`. If tapped codepoint index $\le \lfloor \text{symbolsCount} / 2 \rfloor$, snaps to `wordBoundary.start`; otherwise snaps to `wordBoundary.end`.

### 3.6 The Five `SelectionAdjustment` Algorithms
Defined in [SelectionAdjustment.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionAdjustment.kt#L42-L416):

1. **`None`**: Raw character offsets (`startOffset`, `endOffset`) directly from hit-testing.
2. **`Character`**: Identical to `None` unless the selection is single-widget, had a non-null `previousSelection`, and `rawStartOffset == rawEndOffset` (collapsed). In that case, [`ensureAtLeastOneChar`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionAdjustment.kt#L298-L353) expands by **1 grapheme cluster** (`findFollowingBreak` at index `0`, `findPrecedingBreak` at `lastOffset`, or preserves `previousSelection.handlesCrossed` direction in the middle) so dragging can never collapse an active selection to 0 length.
3. **`Word`**: Snaps both anchors via `textLayoutResult.getWordBoundary(offset)`:
   - For the start anchor: chooses `word.start` if `!handlesCrossed`, else `word.end`.
   - For the end anchor: chooses `word.end` if `!handlesCrossed`, else `word.start`.
4. **`Paragraph`**: Snaps both anchors via `inputText.getParagraphBoundary(offset)` (scans backward for `\n` after `offset - 1` and forward for `\n` from `offset`), using the same `isStart xor crossed` rule.
5. **`CharacterWithWordAccelerate`** (used exclusively when **dragging selection handles**):
   - Calls [`updateSelectionBoundary`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionAdjustment.kt#L170-L287) only for the handle currently being dragged (`isStartHandle == true` or `false`), keeping the opposite anchor strictly fixed!
   - **Shrinking selection** (dragging inward toward the other handle, or inside a word whose boundary wasn't previously snapped): moves **character-by-character** (grapheme-clamped via `ensureAtLeastOneChar` so handles can cross cleanly without collapsing to 0).
   - **Expanding selection** (dragging outward when the previous anchor was already on a word boundary, or jumping across lines / `Selectable` widgets): snaps **word-by-word**!
   - **Soft-wrap / Hyphenation Guard**: If `getWordBoundary` spans across soft-wrapped lines (`lineStart` / `lineEnd`), clamps the snapped word boundary to the **current visual line's start/end** so dragging a handle never unexpectedly jumps to an adjacent line!

### 3.7 Cross-Widget `SelectionContainer` Mechanics
Inside [`SelectionManager`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L250-L1150) and [`SelectionMode.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionMode.kt#L26-L110):
- **2D Geometric Sorting (`SelectionRegistrarImpl.sort`)**: Before multi-widget selection or `Select All` (`Ctrl/Cmd+A`), all registered `Selectable`s are sorted in container coordinates: if `rectA.top` and `rectB.top` differ (or do not vertically overlap), sorts top-to-bottom (`y`); otherwise sorts left-to-right (`x`).
- **`SelectionMode.Vertical` (default) vs `Horizontal`**: Determines whether a pointer dragged outside a `Selectable`'s bounding box includes that `Selectable` (`containsInclusive`) and determines `handlesCrossed` across widgets by comparing start vs end coordinates on the primary axis first, then the secondary axis.
- **LazyLayout Pinning**: When an anchor (`start` or `end`) lies inside a `LazyColumn` / `LazyRow` item, `SelectionManager` pins `LocalPinnableContainer.current?.pin()` on the anchor composables ([SelectionManager.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L168-L207)) so scrolling far away does not dispose the selection anchor!

---

## 4. Cursor, Selection Handles, Auto-Scroll & Drag-and-Drop

### 4.1 Cursor Rendering, Pixel Snapping & Blink State Machine
Implemented in [`CursorAnimationState.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/CursorAnimationState.kt#L35-L98), [`TextFieldCoreModifier.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldCoreModifier.kt#L260-L535), and [`TextFieldCursor.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/TextFieldCursor.kt#L45-L110):

- **Visibility Preconditions (`showCursor`)**:
  $$\text{showCursor} = \text{writeable} \land (\text{isFocused} \lor \text{isDragHovered}) \land \text{windowInfo.isWindowFocused} \land \text{selection.collapsed} \land \text{cursorBrush.isSpecified}$$
  *(On iOS with `usingNativeTextInput == true`, [`shouldShowCursor`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldCoreModifier.ios.kt#L58-L62) returns `false` because UIKit draws the native caret.)*
- **Blink Timing (`CursorAnimationState.snapToVisibleAndAnimate`)**:
  - Controlled by [`LocalCursorBlinkEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui/src/commonMain/kotlin/androidx/compose/ui/platform/CompositionLocals.kt) (defaults to `true`; tests can set `false` for solid `cursorAlpha = 1f`).
  - Infinite coroutine loop: **`cursorAlpha = 1f` -> `delay(500)` -> `cursorAlpha = 0f` -> `delay(500)`** (`1000ms` full period, square-wave step).
  - Any edit or cursor offset change restarts the coroutine via `AtomicReference<Job?>`, **immediately snapping `cursorAlpha = 1f`** so the caret stays solid while typing or moving!
- **Thickness (`DefaultCursorThickness`)**:
  - **Android & Native (iOS/macOS)**: **`2.dp`** ([`TextFieldCursor.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/TextFieldCursor.android.kt#L21), [`TextFieldCursor.native.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/nativeMain/kotlin/androidx/compose/foundation/text/TextFieldCursor.native.kt#L21)).
  - **Desktop & Web**: **`1.dp`** ([`TextFieldCursor.desktop.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/TextFieldCursor.desktop.kt#L21), [`TextFieldCursor.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/TextFieldCursor.web.kt#L21)). *(Note: BTF2's [`DefaultCursorThickness`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldCoreModifier.kt#L630) in `TextFieldCoreModifier.kt` uses `2.dp` in common code, whereas BTF1's `Modifier.cursor` uses the platform `expect val DefaultCursorThickness`.)*
- **Sub-Pixel Anti-Blur Snapping ([`getCursorRectInScroller`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldCoreModifier.kt#L637-L685))**:
  - Converts thickness to integer pixels: `cursorWidth = floor(thickness.toPx()).coerceAtLeast(1f)`.
  - Clamps horizontal center inside `[halfWidth, layoutWidth - halfWidth]`.
  - If `cursorWidth.toInt() % 2 == 1` (an **odd** pixel width like `1px` or `3px`), snaps center to **`floor(cursorCenterX) + 0.5f`**; if **even** (`2px`, `4px`), snaps to **` round(cursorCenterX)`** so the stroke edges fall on exact integer device pixels with zero anti-aliasing blur!

### 4.2 Cursor Handle & Selection Handles Across All Platforms
All handles receive `minTouchTargetSize = DpSize(40.dp, 40.dp)` ([`MinTouchTargetSizeForHandles`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicTextField.kt#L702-L703)) inside `BasicTextField`.

| Handle Type | Android | iOS (`SelectionHandles.ios.kt`) | Desktop & Web (`SelectionHandles.skiko.kt`) |
| :--- | :--- | :--- | :--- |
| **`CursorHandle`** (collapsed caret handle) | **Teardrop** (`25.dp` height × `~20.71.dp` width = $25 \cdot \frac{2}{1+\sqrt{2}}\text{ dp}$): circle + 45°-rotated square at top tip ([`AndroidCursorHandle.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/AndroidCursorHandle.android.kt#L39-L106)). Tapping toggles `TextToolbarState.Cursor <-> None`. | **No-op** ([`NativeCursorHandle.native.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/nativeMain/kotlin/androidx/compose/foundation/text/NativeCursorHandle.native.kt#L25-L30)). Caret has no hanging teardrop on iOS. | **No-op** ([`DesktopCursorHandle.desktop.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/DesktopCursorHandle.desktop.kt#L25-L30), [`NativeCursorHandle.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/NativeCursorHandle.web.kt#L25-L30)). |
| **`SelectionHandle`** (range start/end handles) | **Directional Teardrop** (`25.dp × 25.dp` cached `ImageBitmap`, `BlendMode.SrcIn` tinted) hanging *below* baseline; `TopRight` anchor for left-pointing (`isLeftSelectionHandle`), `TopLeft` for right-pointing; `excludeFromSystemGesture()` ([`AndroidSelectionHandles.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/selection/AndroidSelectionHandles.android.kt#L58-L235)). | **Cupertino Lollipop** ([`SelectionHandles.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/selection/SelectionHandles.ios.kt#L45-L208)): `2.dp` vertical stem (`lineHeight`) + circle knob (`16.7.dp` diameter + `13.dp` drop shadow at `0.3f` alpha on **iOS 17+**; `11.dp` diameter without shadow on **iOS < 17**), `5.dp` padding. **Start (left) handle**: knob at **TOP** of stem (`BottomCenter` popup anchor at baseline). **End (right) handle**: shifted up by `-lineHeight`, knob at **BOTTOM** of stem (`TopCenter`). | **Skiko Lollipop** ([`SelectionHandles.skiko.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/selection/SelectionHandles.skiko.kt#L45-L177)): `2.dp` vertical stem + `12.dp` diameter (`6.dp` radius) circle knob, `5.dp` padding, no shadow. Same top-knob (left) / bottom-knob (right) geometry as iOS. **Web** adds [`consumeTouchPressAndRelease`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/selection/SelectionHandles.web.kt#L49-L71) on `PointerEventPass.Final` so dragging handles on mobile browsers doesn't blur the hidden `<textarea>` and dismiss the virtual keyboard! |
| **Selection Highlight & Handle Color** | Handle: `0xFF4286F4`; Background: `0xFF4286F4.copy(alpha = 0.4f)` | Handle: `0xFF3478F6`; Background: `0xFF3478F6.copy(alpha = 0.2f)` | Handle: `0xFF4286F4`; Background: `0xFF4286F4.copy(alpha = 0.4f)` |

#### BiDi & Crossed Handle Orientation (`isLeftSelectionHandle`)
Defined in [SelectionHandles.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionHandles.kt#L148-L165):
```kotlin
internal fun isLeftSelectionHandle(
    isStartHandle: Boolean,
    direction: ResolvedTextDirection,
    handlesCrossed: Boolean,
): Boolean =
    if (isStartHandle) isHandleLtrDirection(direction, handlesCrossed)
    else !isHandleLtrDirection(direction, handlesCrossed)

internal fun isHandleLtrDirection(
    direction: ResolvedTextDirection,
    areHandlesCrossed: Boolean,
): Boolean =
    (direction == ResolvedTextDirection.Ltr && !areHandlesCrossed) ||
        (direction == ResolvedTextDirection.Rtl && areHandlesCrossed)
```
Thus in LTR uncrossed text, `Start` is a left handle and `End` is a right handle; in RTL uncrossed text (or LTR crossed selection), `Start` flips to a right handle and `End` flips to a left handle.

#### Handle Visibility & iOS 80% Height Tolerance
- **Standard Visibility** ([`TextFieldSelectionState.isHandleVisible`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt)): On Android/Desktop/Web, a stationary handle is visible iff its anchor point lies within `innerTextFieldCoordinates.visibleBounds()`.
- **iOS 80% Vertical Visibility Rule** ([`TextFieldSelectionState.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.ios.kt#L387-L422)): Because an iOS lollipop stem spans vertically `[y - lineHeight, y]`, iOS checks horizontal containment and requires at least **80%** (`1 - HeightToleranceFactor` where `HeightToleranceFactor = 0.2f`) of the handle's vertical stem segment to remain inside `visibleBounds`:
  $$\min(y, \text{bounds.bottom}) - \max(y - h, \text{bounds.top}) \ge (1 - 0.2) \cdot h = 0.8h$$
- **Active Drag Preservation**: Whenever `draggingHandle == handle`, the dragged handle **remains composed and visible even when dragged completely outside `visibleBounds()`** (with its rendered popup position coerced to `visibleBounds()` in [`getSelectionHandleState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L1218-L1275)), because uncomposing the `SelectionHandle` popup mid-drag would cancel its `pointerInput` coroutine!

### 4.3 Auto-Scroll Mechanics (`BasicTextField` & `SelectionContainer`)
1. **Handle Drag Scroll Compensation in `BasicTextField`** ([`TextFieldSelectionState.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L244-L280)):
   Since `SelectionHandle` is a floating `Popup` anchored to the text layout, scrolling the text field moves the popup's own coordinate origin! To avoid feedback-loop oscillation, `handleDragPosition` computes:
   $$\text{handleDragPosition} = \text{rawHandleDragPosition} + (\text{startTextLayoutPositionInWindow} - \text{currentTextLayoutPositionInWindow})$$
2. **Cursor & Drag Bring-Into-View in `TextFieldCoreModifier`** ([`TextFieldCoreModifier.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldCoreModifier.kt#L401-L522)):
   - On layout/selection/text update, [`updateScrollState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldCoreModifier.kt#L446-L505) determines which offset to keep visible (`selection.end` if end changed, else `selection.start`), computes the cursor/char rect, and scrolls `scrollState.dispatchRawDelta(...)` plus `bringIntoViewRequester.bringIntoView(rect)` when focused.
   - Note in [BasicTextField.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicTextField.kt#L439-L443): `Modifier.scrollable(..., enabled = enabled && (dragInputType != InputType.Touch))` disables touch pan-scrolling while a touch selection drag is active, while deliberately keeping **mouse-wheel scrolling** enabled during mouse drag selection!
3. **Continuous Edge Auto-Scroll in `SelectionContainer`** ([`SelectionManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L688-L772)):
   When `isSelectionAutoScrollEnabled == true` and an active drag moves `currentDragPosition` outside `containerLayoutCoordinates`:
   - Launches a frame-synced `while (true)` loop (`withFrameNanos`) computing signed distance $d$ outside the container on each axis:
     $$\Delta_{\text{frame}} = d \cdot \text{AutoScrollSpeed} \cdot \Delta t_{\text{ms}}, \quad \text{AutoScrollSpeed} = 0.005\text{ ms}^{-1}$$
     *(e.g., dragging `100px` past the bottom edge scrolls at $100 \times 0.005 = 0.5\text{ px/ms} = 500\text{ px/sec}$, continuously updating selection even when the mouse or finger is held completely still!)*

### 4.4 Drag-and-Drop & Rich `receiveContent`
Implemented in [`TextFieldDragAndDropNode.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldDragAndDropNode.kt) and [`TextFieldDecoratorModifier.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldDecoratorModifier.kt#L295-L385):
- **Accepted MIME Types**: Defaults to `MediaType.PlainText` (`text/plain`); if an ancestor [`Modifier.contentReceiver`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/content/ReceiveContent.kt) is present (`ReceiveContentConfiguration`), accepts `MediaType.PlainText` + all `hintMediaTypes` declared by the receiver.
- **Hover (`onEntered` / `onMoved` / `onExited`)**:
  - Emits `HoverInteraction.Enter` into `interactionSource` (`isDragHovered = true`), making the **blinking cursor appear** even if the `BasicTextField` is not yet focused!
  - As the dragged item moves (`onMoved`), translates root coordinates into text layout coordinates (`getOffsetForPosition`) and **moves the live cursor to the exact drop offset**!
- **Drop (`onDrop`)**:
  - Clears hover interaction. If `ReceiveContentConfiguration` is present, wraps the payload into `TransferableContent(Source.DragAndDrop)` and invokes `onReceive(transferableContent)`. Any remaining unconsumed text in the returned `TransferableContent` (or full `ClipEntry` text if no `contentReceiver` exists) is inserted at the hovered cursor offset via `replaceSelectedText(..., undoBehavior = TextUndoBehavior.NeverMerge)`, running through `InputTransformation`!

---

## 5. Magnification & Clamping the Magnifier to the Text Axis

Magnification is one of the most mathematically nuanced subsystems in Compose Multiplatform. Below is the complete, zero-omission specification of platform support, coordinate clamping, auto-hide thresholds, and animation dynamics.

### 5.1 Platform Magnifier Support Matrix

| Platform | Implementation Class | OS Requirement | Default Dimensions & Styling | Semantics Key |
| :--- | :--- | :--- | :--- | :--- |
| **Android** | [`TextFieldMagnifierNodeImpl28`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/input/internal/selection/AndroidTextFieldMagnifier.android.kt#L42-L168) + [`PlatformMagnifierFactoryApi28Impl` / `Api29Impl`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/PlatformMagnifier.android.kt#L68-L210) | **API >= 28** (`isPlatformMagnifierSupported()`, disabled on Robolectric via `NoOpPlatformMagnifier`) | Uses `useTextDefault = true` -> Android framework `android.widget.Magnifier(view)` default text loupe zoom (`1.25x`), elevation, & rounded rect size. (`Api29Impl` uses `Magnifier.Builder` when `useTextDefault = false`). | [`MagnifierPositionInRoot`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/Magnifier.android.kt#L65-L69) |
| **iOS** | [`TextFieldMagnifierNodeImpl`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifierNode.ios.kt#L56-L180) + [`PlatformMagnifierFactoryIos17Impl`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/PlatformMagnifier.ios.kt#L48-L142) | **iOS 17.0+** (`available(OS.Ios to OSVersion(major = 17))` when `usingNativeTextInput == false`; UIKit native loupe when `true`) | Backed by UIKit `CMPTextLoupeSession.beginLoupeSessionAtPoint`; fixed logical size **`115.dp × 80.dp`** (`CGSizeMake(115.0, 80.0)`). Temporarily sets `view.tintColor = LocalTextSelectionColors.current.handleColor` during `beginLoupeSessionAtPoint` to tint the loupe rim, then restores `previousTint`! | [`MagnifierPositionInWindow`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/Magnifier.ios.kt#L61-L65) |
| **Desktop** (JVM) | [`TextFieldMagnifierNode.desktop.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifierNode.desktop.kt#L24-L35) | None | **No-op** (returns stub `TextFieldMagnifierNode {}`; `Modifier.selectionMagnifier` returns `this`). | None |
| **macOS** (Native) | [`TextFieldMagnifierNode.macos.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/macosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifierNode.macos.kt#L24-L35) | None | **No-op**. | None |
| **Web** (JS/Wasm) | [`TextFieldMagnifierNode.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifierNode.web.kt#L24-L36) | None (`TODO CMP-6645`) | **No-op**. | None |

---

### 5.2 Android Magnifier Clamping to the Text Axis (`calculateSelectionMagnifierCenterAndroid`)
Used on **Android** across all 3 pipelines — BTF2 ([`TextFieldMagnifier.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifier.kt#L62-L122)), BTF1 ([`TextFieldSelectionManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/TextFieldSelectionManager.kt#L1413-L1469)), and `SelectionContainer` ([`SelectionManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L1689-L1764)) — and **also used by `SelectionContainer` on iOS** ([`SelectionManager.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.ios.kt#L35-L43)):

```mermaid
flowchart TD
    Start["Read rawHandleDragPosition & draggingHandle"] --> CheckDrag{"draggingHandle != null\n& dragPosition.isSpecified?"}
    CheckDrag -- No --> Hide["Return Offset.Unspecified\n(Dismiss Magnifier)"]
    CheckDrag -- Yes --> EmptyCheck{"visualText.isEmpty()?"}
    EmptyCheck -- Yes --> Hide
    EmptyCheck -- No --> OffsetPick["Pick active textOffset:\nCursor / SelectionStart -> selection.start\nSelectionEnd -> selection.end"]
    OffsetPick --> LineBounds["line = getLineForOffset(textOffset)\nlineMin = min(getLineLeft(line), getLineRight(line))\nlineMax = max(getLineLeft(line), getLineRight(line))\ntop = getLineTop(line), bottom = getLineBottom(line)"]
    LineBounds --> ClampX["Clamp X to Actual Rendered Line Text:\ncenterX = dragX.coerceIn(lineMin, lineMax)"]
    ClampX --> LateralCheck{"magnifierSize != Zero AND\n|dragX - centerX| > magnifierSize.width / 2 ?"}
    LateralCheck -- "Yes (Dragged > half-width past line end)" --> Hide
    LateralCheck -- No --> LockY["Lock Y to Vertical Midpoint of Text Line:\ncenterY = ((bottom - top) / 2) + top\n(Coerce to visibleBounds in BTF2)"]
    LockY --> Show["Return Offset(centerX, centerY)"]
```

#### Step-by-Step Mathematical Specification (Android):
1. **Trigger & Handle Anchor Resolution**:
   - Returns `Offset.Unspecified` immediately if `rawHandleDragPosition.isUnspecified` or `draggingHandle == null`.
   - Active character index $i$:
     - `Handle.Cursor` or `Handle.SelectionStart` $\implies i = \text{selection.start}$
     - `Handle.SelectionEnd` $\implies i = \text{selection.end}$
     - *(In `SelectionContainer`, `Handle.Cursor` throws `IllegalStateException`, and magnification additionally requires `isInTouchMode && !isTriviallyCollapsedSelection()`, plus hides if $i > \text{selectable.getLastVisibleOffset()}$ on ellipsized/clipped text.)*
2. **Empty Text Rule**:
   - If `visualText.isEmpty()` (or `layoutResult == null`), returns **`Offset.Unspecified`**. Android **never** displays a magnifier over an empty `BasicTextField`.
3. **Horizontal Clamping to Rendered Line Extent (BiDi-Safe)**:
   - Clamps $i$ into `[0, visualText.length]` (or `lastIndex` in BTF1) and resolves visual line $L = \text{layoutResult.getLineForOffset}(i)$.
   - Because RTL or BiDi lines can have `getLineLeft(L)` and `getLineRight(L)` ordered either way:
     $$x_{\min} = \min(\text{getLineLeft}(L),\, \text{getLineRight}(L)), \qquad x_{\max} = \max(\text{getLineLeft}(L),\, \text{getLineRight}(L))$$
     $$x_{\text{center}} = \text{clamp}(x_{\text{drag}},\, x_{\min},\, x_{\max})$$
   - Notice that horizontally, the magnifier tracks the **raw finger $x_{\text{drag}}$ smoothly** (not quantized to character centers!), while strictly **clamping to $[x_{\min}, x_{\max}]$** so the loupe never floats off into blank margin past the last character on line $L$!
4. **Lateral Over-Drag Auto-Hide Threshold ($\frac{W_{\text{mag}}}{2}$)**:
   - Once the platform magnifier reports its pixel size `magnifierSize` ($W_{\text{mag}} \times H_{\text{mag}}$):
     $$\text{if } W_{\text{mag}} > 0 \land |x_{\text{drag}} - x_{\text{center}}| > \frac{W_{\text{mag}}}{2} \implies \text{return } \text{Offset.Unspecified}$$
   - Meaning: if the user drags their finger horizontally more than **half the magnifier's width** past the end (or start) of the text on line $L$, the magnifier **automatically hides** instead of staying stuck on the line edge far away from the user's finger!
5. **Vertical Clamping to the Line Center Axis**:
   - The magnifier's vertical source center **ignores minor vertical finger wobble** within a line and locks rigidly to the vertical center of line $L$:
     $$y_{\text{center}} = \text{top}_L + \frac{\text{bottom}_L - \text{top}_L}{2} = \frac{\text{top}_L + \text{bottom}_L}{2}$$
   - Transform from text-layout coordinates to `innerTextFieldCoordinates` / decorator coordinates; in BTF2 ([`TextFieldMagnifier.kt:116-119`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifier.kt#L116-L119)), the point is coerced into `innerCoordinates.visibleBounds()` (`coerceIn(visibleBounds)`), keeping the magnifier clamped to the visible viewport of a scrolled text field.

### 5.3 Android 1D-Snap vs 2D-Spring Animation (`SelectionMagnifier.kt`)
Defined in [SelectionMagnifier.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionMagnifier.kt#L37-L120) and mirrored in [AndroidTextFieldMagnifier.android.kt](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/input/internal/selection/AndroidTextFieldMagnifier.android.kt#L118-L162):
- **Vector Converter**: [`UnspecifiedSafeOffsetVectorConverter`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionMagnifier.kt#L39-L48) maps `Offset.Unspecified` $\leftrightarrow$ `AnimationVector2D(Float.NaN, Float.NaN)`.
- **Spring Specification**:
  ```kotlin
  internal val MagnifierSpringSpec = SpringSpec(visibilityThreshold = Offset(0.01f, 0.01f))
  // dampingRatio = Spring.DampingRatioNoBouncy (1.0f), stiffness = Spring.StiffnessMedium (1500f)
  ```
- **Axis-Split Motion Rule** (inside `snapshotFlow { targetCalculation() }.collect { targetValue -> ... }`):
  1. **Line Change (`animatable.value.isSpecified && targetValue.isSpecified && animatable.value.y != targetValue.y`)**:
     When `targetValue.y` jumps to a different text line, Compose launches `coroutineScope.launch { animatable.animateTo(targetValue, MagnifierSpringSpec) }`.
     - **Why `launch` inside `collect` instead of `collectLatest`?** Launching on `animatable` cancels the prior `animateTo` internally while **preserving the 2D spring's instantaneous velocity vector**! Rapidly dragging diagonally across multiple lines produces smooth, continuous physical momentum in both $X$ and $Y$.
  2. **Same-Line Horizontal Scrubbing (`animatable.value.y == targetValue.y`) or Appear/Disappear (`Unspecified`)**:
     Calls `animatable.snapTo(targetValue)` **synchronously with zero lag**! Thus, moving horizontally along a single line tracks the finger 1:1 with zero spring latency, while jumping vertically between quantized line centers glides smoothly via `MagnifierSpringSpec`.
- **Content Redraw Synchronization** ([`Magnifier.android.kt:335-343`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/Magnifier.android.kt#L335-L343)): Every `draw()` pass sends `Unit` into a `CONFLATED` channel; a background loop awaits `withFrameMillis {}` and calls `magnifier.updateContent()` so the magnified bitmap reflects freshly drawn handles/selection highlights on the exact frame.

---

### 5.4 iOS Magnifier Clamping & Post-Travel Auto-Hide (`calculateSelectionMagnifierCenterIOS`)
Used on **iOS 17+** for BTF2 ([`TextFieldMagnifierNode.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifierNode.ios.kt#L183-L239)) and BTF1 ([`TextFieldSelectionManager.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/selection/TextFieldSelectionManager.ios.kt#L67-L134)) when `usingNativeTextInput == false`:

> [!WARNING]
> **Critical iOS Divergence Between `BasicTextField` and `SelectionContainer`**:
> - **`BasicTextField` (BTF1 & BTF2) on iOS** uses [`calculateSelectionMagnifierCenterIOS`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifierNode.ios.kt#L183-L239) (clamped to *field width* $+\frac{W}{4}$ overhang, shown on *empty fields*, dismissed at `lastBaseline + 36.dp`, no Compose spring).
> - **`SelectionContainer` on iOS** ([`SelectionManager.ios.kt:41`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.ios.kt#L41)) delegates directly to **`calculateSelectionMagnifierCenterAndroid(manager, size)`** (clamped to *line text width*, dismissed past $\frac{W}{2}$ lateral over-drag, animated with `rememberAnimatedMagnifierPosition`)!

#### Exact Rules of `calculateSelectionMagnifierCenterIOS`:
1. **Empty Text Field IS Magnified**:
   Unlike Android, if `transformedText.isEmpty()`, iOS **does show the loupe magnifier**, locking its vertical center to the vertical midpoint of the text field container (`centerY = coreNodeBounds.center.y`).
2. **Vertical Post-Travel Auto-Hide (`MagnifierPostTravel = 36.dp`)**:
   If the text is non-empty and the user drags vertically more than **`36.dp`** below the last line's baseline:
   $$y_{\text{dragInTextLayout}} > \text{layoutResult.lastBaseline} + 36\text{ dp} \implies \text{return } \text{Offset.Unspecified}$$
   This reproduces UIKit's native gesture cancellation zone below a text view.
3. **Vertical Lock to Line Midpoint & Container Clamp**:
   For non-empty text, resolves active offset (`Cursor`/`SelectionStart` -> `start`, `SelectionEnd` -> `end`), finds line $L$, sets $y_{\text{center}} = \frac{\text{top}_L + \text{bottom}_L}{2}$, converts to decorator coordinates, and clamps vertically to `[coreNodeBounds.top, coreNodeBounds.bottom]`.
4. **Horizontal Clamping to Field Width with $\pm \frac{W_{\text{mag}}}{4}$ Overhang**:
   Unlike Android (which clamps $X$ to the rendered glyphs $[x_{\min}, x_{\max}]$ of line $L$), iOS lets the loupe travel across the **entire width of the text field** (even past short lines into trailing blank space inside the field) plus a quarter-loupe-width overhang (`115.dp / 4 = 28.75.dp`) on both left and right edges:
   $$x_{\text{clamped}} = \text{clamp}\!\left(x_{\text{drag}},\, x_{\text{fieldLeft}} - \frac{W_{\text{mag}}}{4},\, x_{\text{fieldRight}} + \frac{W_{\text{mag}}}{4}\right)$$
   And unlike Android, dragging horizontally far past the text field on iOS **clamps** the loupe at the $\pm \frac{W_{\text{mag}}}{4}$ boundary rather than dismissing it!
5. **Native UIKit Animation**: `TextFieldMagnifierNodeImpl` passes `sourceCenter` straight to `CMPTextLoupeSession.moveToPoint(point, fromCaretRect = CGRectZero, trackingCaret = false)` without a Compose `Animatable` spring, letting UIKit's `UITextLoupeSession` run its native CoreAnimation rise, scale, and tracking physics.

---

## 6. Selection Toolbar & Context Menu System

### 6.1 Dual Context Menu Architecture (`isNewContextMenuEnabled`)
Compose Multiplatform contains **two complete context-menu/toolbar stacks** toggled by [`ComposeFoundationFlags.isNewContextMenuEnabled`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/ComposeFoundationFlags.kt#L87):
1. **New Modifier-Based Context Menu (`true` by default on Android)**:
   - Driven by [`TextContextMenuDataNode`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/contextmenu/modifier/TextContextMenuModifier.kt) (`Modifier.appendTextContextMenuComponents` / `Modifier.filterTextContextMenuComponents`) + [`Modifier.textContextMenuToolbarHandler`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/contextmenu/modifier/TextContextMenuToolbarHandlerModifier.kt#L82-L260) + `LocalTextContextMenuToolbarProvider` / `LocalTextContextMenuDropdownProvider`.
   - Allows parent modifiers to append custom actions, separators, or filter built-in items declaratively up the modifier tree!
2. **Legacy `TextToolbar` + `ContextMenuArea` (`false` by default on Skiko: Desktop, iOS, Web)**:
   - Touch floating toolbar uses [`LocalTextToolbar`](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui/src/commonMain/kotlin/androidx/compose/ui/platform/TextToolbar.kt#L28-L91); mouse secondary-click dropdown uses [`ContextMenuArea`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/ContextMenu.desktop.kt#L65-L215) (`LocalTextContextMenu` on Desktop).

### 6.2 Touch Floating Toolbar State Machine (`TextToolbarState`)
In BTF2, [`TextFieldSelectionState.textToolbarState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L298-L320) transitions between three states (`None`, `Cursor`, `Selection`), observed reactively inside [`observeTextToolbarVisibility`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L1125-L1215):

```mermaid
stateDiagram-v2
    [*] --> None
    None --> Cursor : Tap CursorHandle (Android)\nTap stationary caret (iOS)\nLong-press blank space
    Cursor --> None : Tap CursorHandle again\nTap anywhere else\nStart handle drag / Type text\nLose focus / Scroll out of view
    None --> Selection : Long-press word (Android/Desktop/Web)\nDouble / Triple tap\nRelease SelectionHandle drag
    Cursor --> Selection : Select All clicked\nDouble-tap word
    Selection --> Selection : Select All clicked (stays open!)
    Selection --> None : Cut / Copy / Paste / Autofill clicked\nStart handle drag / Tap field\nType text / Lose focus / Scroll out of view
```

**Exact Visibility Invariant (`derivedVisibleContentBounds`)**:
The floating toolbar is shown iff **all** of the following hold simultaneously:
1. `(selection.collapsed && textToolbarState == Cursor) || (!selection.collapsed && textToolbarState == Selection)`
2. `draggingHandle == null` (immediately hides as soon as any handle or long-press drag starts, and re-appears upon finger release!)
3. `isDirectTouchInteraction == true` (never pops up floating touch toolbar on mouse clicks)
4. `isFocused == true`
5. `contentRect` **overlaps** `innerTextFieldCoordinates.visibleBounds()` (in root coordinates), anchored to the **intersection** `contentRect.intersect(visibleBounds)` so the toolbar stays onscreen if part of a multiline selection is scrolled clipped!

### 6.3 Toolbar Anchor Bounding Box (`getContentRect`)
- **Collapsed Selection (`Cursor` toolbar)**: Zero-width vertical segment at the cursor `[cursorRect.left, cursorRect.top, cursorRect.left, cursorRect.bottom]`.
- **Single-Widget Range Selection (`BTF1` & `BTF2`)**:
  - Computes bounding boxes for `start` and `end` characters, plus vertical extremes:
    $$\text{left} = \min(\text{startLeft}, \text{endLeft}) \text{ if same line, else } 0$$
    $$\text{right} = \max(\text{startRight}, \text{endRight}) \text{ if same line, else } \text{maxLineRightAcrossSelectedLines}$$
    $$\text{top} = \min(\text{startTop}, \text{endTop}), \qquad \text{bottom} = \max(\text{startBottom}, \text{endBottom})$$
- **Multi-Widget `SelectionContainer`** ([`SelectionManager.getContentRect`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L1152-L1228)): Unions bounding boxes of all selected character corners across participating `Selectable`s in root coordinates and intersects with `containerLayoutCoordinates.visibleBounds()`.

### 6.4 Built-In Menu Actions, Predicates & Post-Click Selection Behavior

| Action | Visibility / Enablement Predicate | Post-Action Selection & Toolbar State | Platform Nuances |
| :--- | :--- | :--- | :--- |
| **`Cut`** | `!selection.collapsed && editable && !isPassword && clipboard.isWriteSupported()` | Copies selected visual text to clipboard, deletes range (`NeverMerge` undo), collapses cursor at `min`, hides toolbar (`None`). | Disabled in `readOnly` fields, `SelectionContainer`, and password fields (`BasicSecureTextField` / `PasswordVisualTransformation`). |
| **`Copy`** | `!selection.collapsed && !isPassword && clipboard.isWriteSupported()` | Copies selected text to clipboard; hides toolbar (`None`). **Selection collapse depends on platform!** (See alert below.) | Disabled in password fields regardless of `TextObfuscationMode`! |
| **`Paste`** | `editable && clipboard.isReadSupported()` **AND** platform clipboard check (below) | Calls `ReceiveContentListener` if configured, else inserts clipboard text replacing selection (`NeverMerge` undo), places cursor at end of pasted text, hides toolbar (`None`). | In `SingleLine` fields on BTF1/Skiko, preserves newlines in buffer while rendering spaces via `SingleLineOutputTransformation`. |
| **`Select All`** | `selection.length != text.length` (or `!isEntireContainerSelected()` in `SelectionContainer`) | Selects `TextRange(0, text.length)`. **Toolbar stays open** (`TextToolbarState.Selection`) on touch floating toolbar; closes on mouse dropdown! | Available even when text is non-empty and partially selected; hidden on empty text (`0 == 0`). |
| **`Autofill`** | **Android API >= 26 only**: `editable && selection.collapsed` (`canShowAutofillMenuItem`) | Invokes `SemanticsNode.requestAutofill()` (`AutofillManager.requestAutofill`), hides toolbar (`None`). | Highlighted on Android with `Color(0x4DFFEB3B)` (`LocalAutofillHighlightBrush`). Fixed in PR #2937 on non-Android platforms. |
| **`Look Up`** | **Android API >= 37 only** (new context menu): `isCopyAllowed() && selectedText.isNotBlank()` and `Intent("android.intent.action.LOOK_UP_TEXT")` resolves on `PackageManager` | Launches `ACTION_LOOK_UP_TEXT` activity with `Intent.EXTRA_TEXT = selectedText`, closes menu. | Implemented in [`PlatformSelectionBehaviors.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/selection/PlatformSelectionBehaviors.android.kt#L298-L335). |

> [!NOTE]
> **Platform Split on `Copy` Selection Collapse (`cancelSelection`)**:
> - **Android Floating Touch Toolbar**: Calling `copy(cancelSelection = textToolbarShown)` collapses the selection to `TextRange(selection.max)` after copying ([`TextFieldSelectionState.kt:1388-1406`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.kt#L1388-L1406)).
> - **Desktop, iOS, Web, Hardware `Ctrl/Cmd+C`, and Mouse Right-Click Context Menus**: Pass `cancelSelection = false` ([`ContextMenu.desktop.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/ContextMenu.desktop.kt#L285), [`ContextMenu.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/ContextMenu.ios.kt#L218), [`ContextMenu.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/ContextMenu.web.kt#L38)), **preserving the highlighted text selection** after copying!

### 6.5 Platform-Specific Clipboard Inspection & Native Menus
1. **Android (`ActionMode.Callback2` / `AndroidTextContextMenuToolbarProvider` + Smart Selection + `PROCESS_TEXT`)**:
   - **Privacy-Safe Paste Check** ([`ClipboardUtils.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/internal/ClipboardUtils.android.kt)): Inspects `ClipboardManager.hasPrimaryClip()` and `primaryClipDescription?.hasMimeType("text/*")` (or any MIME type if `ReceiveContentConfiguration` is attached) **without calling `getPrimaryClip()`**, avoiding Android 12+ "App pasted from your clipboard" toast notifications merely from opening the menu!
   - **Smart Selection (`TextClassifier`, API >= 28)** ([`PlatformSelectionBehaviors.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/selection/PlatformSelectionBehaviors.android.kt#L95-L296)):
     - Runs on `LocalTextClassifierCoroutineContext` (`Dispatchers.IO`).
     - **Timeouts**: `TEXT_CLASSIFIER_INITIALIZATION_TIMEOUT_MILLIS = 300L`, `TEXT_CLASSIFICATION_TIMEOUT_MILLIS = 200L`.
     - On long-press or stationary double-click (when `!isPassword`), calls `TextClassifier.suggestSelection(...)`: e.g., long-pressing `"555"` inside `"(800) 555-0199"` or `"Street"` inside `"1600 Amphitheatre Pkwy"` automatically expands `selection` to the full phone number / address and caches the `TextClassificationResult`!
     - When building the floating toolbar, injects the primary `RemoteAction` (e.g., *Call*, *Map*, *Open URL*, with icon) **first** (`index == 0`), standard `Cut/Copy/Paste/SelectAll/Autofill` next, secondary `RemoteAction`s after, and third-party `Intent.ACTION_PROCESS_TEXT` activities (e.g., *Translate*, *Search Wikipedia*, API >= 23, [`ProcessText.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/contextmenu/ProcessText.android.kt#L45-L127)) at the end! *(Source detail: line 109 of `ProcessText.android.kt` passes `.putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, editable)`.)*
   - **Floating `ActionMode` Positioning** ([`AndroidTextContextMenuToolbarProvider.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/contextmenu/internal/AndroidTextContextMenuToolbarProvider.android.kt#L170-L245)): Observes snapshot layout coordinates continuously and calls `actionMode.invalidateContentRect()` whenever `positioner.position()` moves.
2. **Desktop (JVM: Windows, macOS, Linux)** ([`ContextMenu.desktop.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/ContextMenu.desktop.kt#L1-L465)):
   - `DefaultTextToolbar` is a stub for touch (`TextToolbarStatus.Hidden`), while right-click opens [`LocalTextContextMenu`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/ContextMenu.desktop.kt#L240-L335):
     - Default Compose popup (`BasicTextContextMenu`) with localized labels and platform shortcut hints (`Ctrl+X/C/V/A` or `⌘X/C/V/A`), keeping disabled items visible-but-disabled (`enabled = false`, PR #2617).
     - [`JPopupTextMenu`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/ContextMenu.desktop.kt#L387-L464): Swing `JPopupMenu` integration for native AWT desktop apps.
   - **macOS Right-Click Word Selection**: On `DesktopPlatform.MacOS` (and native macOS), `OpenContextMenu` runs [`selectWordAtPositionIfNotAlreadySelected`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/ContextMenu.desktop.kt#L172-L195) — if the right-click lands outside an existing non-collapsed selection, it selects the word under the cursor (`getWordBoundary`) before opening the context menu!
3. **iOS (`UIEditMenuInteraction`)** ([`ContextMenu.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/ContextMenu.ios.kt#L1-L457), [`TextInputService.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui/src/iosMain/kotlin/androidx/compose/ui/platform/TextInputService.ios.kt#L140-L225)):
   - Both legacy (`TextToolbar`) and new (`isNewContextMenuEnabled = true`) context menus route through UIKit's native callout bar (`UIEditMenuInteraction` on iOS 16+ / `UIMenuController` fallback), supporting standard `cut:`, `copy:`, `paste:`, `selectAll:` selectors plus custom `UIMenuElement` actions (`NativeTextInputContextMenuCustomAction`).
   - Checks `UIPasteboard.generalPasteboard.hasStrings` (or `numberOfItems > 0`) synchronously without triggering pasteboard read prompts until the user taps **Paste**.
4. **Web (JS & Wasm)** ([`WebTextToolbar.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui/src/webMain/kotlin/androidx/compose/ui/platform/WebTextToolbar.web.kt#L25-L77), [`WebContextMenuToolbarUi.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/WebContextMenuToolbarUi.web.kt#L45-L219)):
   - **Permission-Safe Paste Availability**: [`TextFieldSelectionState.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.web.kt#L35-L48) and `.wasm.kt` **unconditionally return `true` for `canPaste()`** when editable! Querying `navigator.clipboard.readText()` before a user gesture triggers an intrusive browser permission popup on Chrome/Firefox/Safari; checking only upon actual click runs inside the trusted DOM click gesture.
   - **Floating Pill Toolbar Geometry**: Renders a Material-styled horizontal pill (`ContainerHeight = 56.dp`, `RoundedCornerShape(50)`, `Elevation = 6.dp`, `focusable = false` `OverlayPopup`) positioned **`72.dp` above `rect.top`** (`56.dp` height + `16.dp` `MenuAndSelectionGap`), flipping below `rect.bottom + 16.dp` if clipped at the top of the viewport.

---

## 7. Undo & Redo Architecture

Compose Multiplatform implements **two completely different undo engines** for BTF2 and Legacy BTF1, sharing only the `5000ms` coalescing constant (`SNAPSHOTS_INTERVAL_MILLIS = 5000`).

### 7.1 BTF2 Operation-Based Undo (`UndoState` + `TextUndoManager` + `TextUndoOperation`)
Exposed publicly via [`TextFieldState.undoState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/UndoState.kt#L33-L90) (`canUndo`, `canRedo`, `undo()`, `redo()`, `clearHistory()`) and implemented in [`TextUndoManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextUndoManager.kt#L40-L270), [`internal/undo/UndoManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/undo/UndoManager.kt#L35-L161), and [`TextUndoOperation.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/undo/TextUndoOperation.kt#L32-L170):

```mermaid
flowchart LR
    Edit["User / Programmatic Edit\n(TextUndoOperation)"] --> Stage{"stagingUndo == null?"}
    Stage -- Yes --> Hold["Store in stagingUndo\n(redoStack cleared on flush)"]
    Stage -- No --> TryMerge{"stagingUndo.merge(next)\nsucceeds?"}
    TryMerge -- "Yes (Coalesced!)" --> ReplaceStage["stagingUndo = mergedOp"]
    TryMerge -- "No (Unmergeable)" --> Flush["Flush old stagingUndo -> undoStack\nClear redoStack\nEvict oldest undo if total > 100\nstagingUndo = next"]
    UndoCall["undo() called"] --> FlushFirst["flush() stagingUndo -> undoStack\nPop top op -> push to redoStack\nApply preText & preSelection"]
```

- **Capacity**: **`TEXT_UNDO_CAPACITY = 100` committed operations + `1` `stagingUndo` slot**!
  - `UndoManager` enforces `undoStack.size + redoStack.size <= 100`; pushing a 101st committed entry removes `undoStack.removeFirst()` (oldest undo).
  - `canUndo == (undoManager.canUndo || stagingUndo != null)`
  - `canRedo == (undoManager.canRedo && stagingUndo == null)` (any new staged edit immediately invalidates `canRedo`).
- **State Persistence (`Saver`)**: Both `stagingUndo`, `undoStack`, and `redoStack` (including exact `index`, `preText`, `postText`, `preSelection`, `postSelection`, `timeInMillis`, `canMerge`) are serialized inside `TextFieldState.Saver` across Android configuration changes and process recreation!
- **All 6 Conditions Required to Coalesce (`stagingUndo.merge(next) != null`)**:
  Two consecutive [`TextUndoOperation`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/undo/TextUndoOperation.kt#L81-L132)s merge into one undo step iff **every** rule holds:
  1. **Mergeable Flag**: `this.canMerge && next.canMerge`.
     - `canMerge = false` (`TextUndoBehavior.NeverMerge`) is forced for: **Paste**, **Cut**, **Delete of non-collapsed selection**, **Drag-and-Drop**, **Multi-range edits** (`changes.changeCount > 1`), and **all programmatic `state.edit {}` calls**.
     - `TextUndoBehavior.ClearHistory` wipes all undo/redo stacks.
  2. **Time Window**: $0 \le \text{next.timeInMillis} - \text{this.timeInMillis} < 5000\text{ ms}$ (`SNAPSHOTS_INTERVAL_MILLIS`).
     - Clock source (`timeNowMillis()`): `System.currentTimeMillis()` on JVM/Android, `TimeSource.Monotonic` offset on Native (iOS/macOS), `window.performance.now()` on Web.
  3. **Newline Boundary**: Neither `this` nor `next` inserts a line break (`postText != "\n" && postText != "\r\n"`). Pressing `Enter` always starts a crisp undo boundary!
  4. **Identical `TextEditType`**: Both are `Insert` (`preText.isEmpty() && postText.isNotEmpty()`) **or** both are `Delete` (`preText.isNotEmpty() && postText.isEmpty()`). **`Replace` operations (`preText.isNotEmpty() && postText.isNotEmpty()`) NEVER merge!**
  5. **Contiguous Forward `Insert`**: If `Insert`, `next.index == this.index + this.postText.length` (typing left-to-right contiguously; moving the cursor and typing elsewhere flushes a new undo entry). Merged `timeInMillis` keeps **`this.timeInMillis`** (the timestamp of the *first* keystroke in the burst, so a continuous 12-second typing burst creates a clean undo checkpoint every 5 seconds!).
  6. **Directional Contiguous `Delete`**: If `Delete`, both must have identical [`TextDeleteType`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/undo/TextUndoOperation.kt#L156-L169):
     - **`TextDeleteType.Start` (Backspace)**: `preSelection.collapsed && postSelection.collapsed && index < preSelection.start`, and contiguous (`next.index + next.preText.length == this.index` or `next.index == this.index`). Prepends `next.preText + this.preText`.
     - **`TextDeleteType.End` (Forward Delete `Del`)**: `preSelection.collapsed && postSelection.collapsed && index == preSelection.start`, and `next.index == this.index`. Appends `this.preText + next.preText`.
     - `TextDeleteType.Inner` and `TextDeleteType.NotByUser` **never merge**.
- **Execution of `undo()` / `redo()`**: Calls [`editWithNoSideEffects`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextFieldState.kt#L285-L305) — **bypasses `InputTransformation`** (so undoing never gets rejected or re-filtered), clears IME composition, restores exact `preSelection` / `postSelection`, notifies IME (`notifyImeListeners`), and triggers `onTextChanged`.

### 7.2 Legacy BTF1 Snapshot-Based Undo (`text/UndoManager.kt`)
Used by `CoreTextField` (`BasicTextField(value, onValueChange)`) in [`UndoManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/UndoManager.kt#L35-L111):
- **Storage & Capacity**: Singly-linked list (`Entry(next, value: TextFieldValue)`) budgeted by **total character count**: `maxStoredCharacters = 100_000` (`storedCharacters += value.text.length`). When `storedCharacters > 100_000` and at least 2 entries exist, drops the tail (`removeLastUndo()`). Not persisted in `Saver`.
- **Snapshot Rules**:
  - Selection-only changes (`value.text == undoStack.value.text`) overwrite `undoStack.value = value` in place without pushing a new entry.
  - `snapshotIfNeeded(value, now)` pushes a snapshot if `forceNextSnapshot == true` OR `now > lastSnapshot + 5000ms`.
  - `forceNextSnapshot()` is triggered after **every `KeyCommand`** (deletion, navigation, newline, cut, paste) in [`TextFieldKeyInput.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/TextFieldKeyInput.kt#L244).

---

## 8. Hardware Keyboard Navigation, Shortcuts & Unicode Deletion

### 8.1 Complete OS KeyMapping Matrix (All 49 `KeyCommand`s)
Implemented across [`KeyCommand.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/KeyCommand.kt#L19-L73), [`KeyMapping.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/KeyMapping.kt#L28-L187), [`KeyMapping.skiko.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/KeyMapping.skiko.kt#L25-L241), [`KeyMapping.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/KeyMapping.android.kt#L24-L53), and [`TextFieldKeyEventHandler.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldKeyEventHandler.kt#L60-L325):

| Action / `KeyCommand` | Windows | Linux & Web (Non-macOS) | Android (Hardware Keyboard) | macOS (Desktop & Native) + iOS Hardware |
| :--- | :--- | :--- | :--- | :--- |
| **Copy** (`COPY`) | `Ctrl+C`, `Ctrl+Insert` | `Ctrl+C`, `Ctrl+Insert` | `Ctrl+C`, `Ctrl+Insert`, `Copy` key | `Cmd+C` *(Web & iOS delegate Copy/Cut/Paste to DOM/UIKit)* |
| **Paste** (`PASTE`) | `Ctrl+V`, `Shift+Insert` | `Ctrl+V`, `Shift+Insert` | `Ctrl+V`, `Shift+Insert`, `Paste` key | `Cmd+V` |
| **Cut** (`CUT`) | `Ctrl+X`, `Shift+Delete` | `Ctrl+X`, `Shift+Delete` | `Ctrl+X`, `Shift+Delete`, `Cut` key | `Cmd+X` |
| **Select All** (`SELECT_ALL`) | `Ctrl+A` | `Ctrl+A` | `Ctrl+A` | `Cmd+A` |
| **Undo** (`UNDO`) | `Ctrl+Z`, **`Alt+Backspace`** | `Ctrl+Z` | `Ctrl+Z` | `Cmd+Z` |
| **Redo** (`REDO`) | `Ctrl+Shift+Z`, `Ctrl+Y` | `Ctrl+Shift+Z`, `Ctrl+Y` | `Ctrl+Shift+Z`, `Ctrl+Y` | `Cmd+Shift+Z` |
| **Char Left / Right** (`LEFT_CHAR`, `RIGHT_CHAR`) | `←` / `→` | `←` / `→` | `←` / `→` | `←` / `→`, **Emacs `Ctrl+B` / `Ctrl+F`** |
| **Select Char Left / Right** | `Shift+←` / `Shift+→` | `Shift+←` / `Shift+→` | `Shift+←` / `Shift+→` | `Shift+←` / `Shift+→`, **Emacs `Ctrl+Shift+B` / `F`** |
| **Word Left / Right** (`LEFT_WORD`, `RIGHT_WORD`) | `Ctrl+←` / `Ctrl+→` | `Ctrl+←` / `Ctrl+→` | `Ctrl+←` / `Ctrl+→` | **`Opt+←` / `Opt+→`** |
| **Select Word Left / Right** | `Ctrl+Shift+←` / `→` | `Ctrl+Shift+←` / `→` | `Ctrl+Shift+←` / `→` | **`Opt+Shift+←` / `Opt+Shift+→`** |
| **Prev / Next Paragraph** (`PREV_PARAGRAPH`, `NEXT_PARAGRAPH`) | `Ctrl+↑` / `Ctrl+↓` | `Ctrl+↑` / `Ctrl+↓` | `Ctrl+↑` / `Ctrl+↓` | **`Opt+↑` / `Opt+↓`** *(Note: `Opt+↑/↓` jumps to paragraph start/end)* |
| **Select Paragraph** | `Ctrl+Shift+↑` / `↓` | `Ctrl+Shift+↑` / `↓` | `Ctrl+Shift+↑` / `↓` | **`Opt+Shift+↑` / `Opt+Shift+↓`** |
| **Line Start / End** (`LINE_START`, `LINE_END`, `LINE_LEFT`, `LINE_RIGHT`) | `Home` / `End` (`LINE_START`/`END`) | `Home` / `End` (`LINE_START`/`END`) | `Home` / `End`, **`Alt+←` / `Alt+→`** (`LINE_LEFT`/`RIGHT`) | **`Cmd+←` / `Cmd+→`** (`LINE_LEFT`/`RIGHT`), **Emacs `Ctrl+A` / `Ctrl+E`** (`LINE_START`/`END`) |
| **Select Line Start / End** | `Shift+Home` / `End` | `Shift+Home` / `End` | `Shift+Home`/`End`, **`Alt+Shift+←`/`→`** | **`Cmd+Shift+←`/`→`**, **Emacs `Ctrl+Shift+A`/`E`** |
| **Doc Start / End** (`HOME`, `END`) | `Ctrl+Home` / `Ctrl+End` | `Ctrl+Home` / `Ctrl+End` | `Ctrl+Home` / `Ctrl+End`, **`Alt+↑` / `Alt+↓`** | **`Cmd+↑` / `Cmd+↓`**, `Home` / `End` |
| **Select Doc Start / End** | `Ctrl+Shift+Home` / `End` | `Ctrl+Shift+Home` / `End` | `Ctrl+Shift+Home`/`End`, **`Alt+Shift+↑`/`↓`** | **`Cmd+Shift+↑` / `Cmd+Shift+↓`**, `Shift+Home` / `End` |
| **Line Up / Down** (`UP`, `DOWN`) | `↑` / `↓` | `↑` / `↓` | `↑` / `↓` | `↑` / `↓`, **Emacs `Ctrl+P` / `Ctrl+N`** |
| **Page Up / Down** (`PAGE_UP`, `PAGE_DOWN` + `Shift`) | `PgUp` / `PgDn` (+ `Shift`) | `PgUp` / `PgDn` (+ `Shift`) | `PgUp` / `PgDn` (+ `Shift`) | `PgUp` / `PgDn` (+ `Shift`), `Opt+PgUp`/`PgDn` |
| **Delete Prev / Next Char** (`DELETE_PREV_CHAR`, `DELETE_NEXT_CHAR`) | `Backspace` (+ `Shift`) / `Delete` | `Backspace` (+ `Shift`) / `Delete` | `Backspace` (+ `Shift`) / `Delete` | `Backspace` / `Delete`, **Emacs `Ctrl+H` / `Ctrl+D`** |
| **Delete Prev / Next Word** (`DELETE_PREV_WORD`, `DELETE_NEXT_WORD`) | `Ctrl+Backspace` / `Ctrl+Delete` | `Ctrl+Backspace` / `Ctrl+Delete` | `Ctrl+Backspace` / `Ctrl+Delete` | **`Opt+Backspace` / `Opt+Delete`**, **Emacs `Ctrl+Alt+H` / `D`** |
| **Delete to Line Start / End** (`DELETE_FROM_LINE_START`, `DELETE_TO_LINE_END`) | — | — | **`Alt+Backspace`** / **`Alt+Delete`** | **`Cmd+Backspace`** / **`Cmd+Delete`**, **Emacs `Ctrl+K`** (to line end) |
| **Split Line Keep Cursor** (`NEW_LINE` vs Emacs `Ctrl+O`) | `Enter` / `NumPadEnter` (`NEW_LINE`) | `Enter` / `NumPadEnter` | `Enter` / `NumPadEnter` | `Enter` (`NEW_LINE`); *(Emacs `Ctrl+O` handled natively where mapped)* |
| **Insert Tab** (`TAB`) | `Tab` (MultiLine only) | `Tab` (MultiLine only) | `Tab` (MultiLine only) | `Tab` (MultiLine only; SingleLine moves focus `FocusDirection.Next`) |
| **Deselect** (`DESELECT`) | `Ctrl+Backslash` (`\`) | `Ctrl+Backslash` (`\`) | `Ctrl+Backslash`, **Hardware `Back` KeyUp** | `Ctrl+Backslash` (`\`) |
| **Emoji Palette** (`CHARACTER_PALETTE`) | — | — | — | **`Ctrl+Cmd+Space`** -> calls [`orderEmojiAndSymbolsPopup()`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/KeyEventHelpers.desktop.kt) (`NSApp.orderFrontCharacterPalette`)! |

### 8.2 Directional RTL Awareness & Collapsed-Range Unwrapping
In [`TextPreparedSelection.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextPreparedSelection.kt#L60-L588):
- **`isLtr()`**: Queries `layoutResult.getParagraphDirection(selection.end) == ResolvedTextDirection.Ltr`.
- **`LEFT_CHAR` / `RIGHT_CHAR` with Non-Collapsed Selection** (without `Shift`):
  - Does **not** move beyond the selection! Instead, collapses the selection to its visual left edge (`selection.min` in LTR, `selection.max` in RTL for `LEFT_CHAR`) or visual right edge (`selection.max` in LTR, `selection.min` in RTL for `RIGHT_CHAR`)!
- **`LEFT_WORD` / `RIGHT_WORD`, `LINE_LEFT` / `LINE_RIGHT`**: Flip between `moveCursorPrevByWord`/`NextByWord` and `moveCursorToLineStart`/`LineEnd` automatically based on `isLtr()`, whereas `LINE_START` and `LINE_END` always target logical start/end of line regardless of BiDi direction!

### 8.3 Sticky Horizontal `cachedX` During Vertical & Page Navigation
[`TextFieldPreparedSelectionState`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextPreparedSelection.kt#L576-L588) stores `var cachedX: Float = Float.NaN`:
1. On the first `UP`, `DOWN`, `PAGE_UP`, or `PAGE_DOWN`, initializes `cachedX = layoutResult.getHorizontalPosition(selection.end, usePrimaryDirection = true)`.
2. Moving across a blank or short intermediate line snaps the cursor to the end of that short line, **without overwriting `cachedX`**, so continuing `DOWN` onto a subsequent long line restores the cursor to the original horizontal pixel column `cachedX`!
3. **Edge Clamping Reset**: Moving `UP` on line `0` (snapping to index `0`) sets `cachedX = Int.MIN_VALUE.toFloat()` (or `Int.MAX_VALUE` in RTL); moving `DOWN` on the last line (snapping to `text.length`) sets `cachedX = Int.MAX_VALUE.toFloat()` (or `Int.MIN_VALUE` in RTL).
4. **Page Jump Formula** ([`jumpByPagesOffset`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextPreparedSelection.kt#L465-L490)): Shifts cursor $Y$ by $\pm 1 \times \text{visibleInnerTextFieldBounds.height}$ and queries `layoutResult.getOffsetForPosition(Offset(cachedX, targetY))`.
5. **Any Horizontal Move, Edit, or Tap** calls `resetCachedX()` (`cachedX = Float.NaN`).

### 8.4 Deliberate Unicode Asymmetry: `Backspace` vs `Forward Delete`
Compose Multiplatform implements the standard Unicode / ICU editing asymmetry between `Backspace` (`DELETE_PREV_CHAR`) and `Delete` (`DELETE_NEXT_CHAR`):
- **`DELETE_NEXT_CHAR` (Forward `Delete`)**: Calls [`findFollowingBreak`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/StringHelpers.android.kt#L32-L39) (`BreakIterator.getCharacterInstance()` + `EmojiCompat` on Android; `org.jetbrains.skia.BreakIterator.makeCharacterInstance()` on Skiko), deleting the **entire extended grapheme cluster** ahead of the cursor in one keystroke.
- **`DELETE_PREV_CHAR` (`Backspace`)**: Calls [`findCodePointOrEmojiStartBefore`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/StringHelpers.android.kt#L57-L70) ([`StringHelpers.skiko.kt:93-195`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/StringHelpers.skiko.kt#L93-L195)):
  - **Composite Letters + Combining Diacritics / Indic Vowel Signs** (e.g., `'e' + '\u0301'` = `é`, or Thai/Devanagari marks): Deletes **only the last single Unicode code point** (`offsetByCodePoints(-1)`), leaving the base character `'e'` intact!
  - **Emoji Sequences** (ZWJ family `👨‍👩‍👧‍👦`, skin-tone modifiers `👍🏽`, regional indicator flags `🇯🇵`, keycaps `1️⃣`, Variation Selector-16 `0xFE0F` emoji presentation): Detects the emoji sequence (`EmojiCompat.getEmojiStart` on Android; full Unicode ZWJ / Regional Indicator / Emoji_Modifier / `0xFE0F` state machine in [`StringHelpers.skiko.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/StringHelpers.skiko.kt#L102-L242)) and deletes the **entire multi-codepoint emoji grapheme cluster** in one `Backspace` so broken half-ZWJ sequences never appear!

### 8.5 Dead Key Composition (`DeadKeyCombiner`)
Hardware keyboard typing passes through [`DeadKeyCombiner`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/DeadKeyCombiner.android.kt) ([`.skiko.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/DeadKeyCombiner.skiko.kt)): pressing a dead accent key (e.g., `` ` `` or `´` on international keyboards, marked with `KeyCharacterMap.COMBINING_ACCENT` bit `0x80000000`) buffers the combining accent without inserting text, then combines it via `KeyCharacterMap.getDeadChar(accent, nextChar)` on the next keystroke (or emits both if uncombinable).

---

## 9. Secure/Password Fields, Stylus Handwriting, Links, AutoSize & Semantics

### 9.1 `BasicSecureTextField` & `TextObfuscationMode`
Defined in [`BasicSecureTextField.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicSecureTextField.kt#L80-L561), [`.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/BasicSecureTextField.android.kt#L1-L245), and [`.skiko.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/BasicSecureTextField.skiko.kt#L1-L29):
- **Enforced Defaults**: Forces `lineLimits = TextFieldLineLimits.SingleLine`, `KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Password)`, `isPassword = true`, and default mask `obfuscationCharacter = '\u2022'` (bullet `•`).
- **Blocked Operations**:
  - **Cut & Copy**: Completely disabled in both context menus (`canShowCopyMenuItem() == false`, `canShowCutMenuItem() == false`), DOM clipboard handlers, semantics (`SemanticsProperties.Password`), and keyboard shortcuts (`KeyCommand.COPY` and `KeyCommand.CUT` are ignored in [`SecureTextFieldController`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicSecureTextField.kt#L240-L260)) — **even if `obfuscationMode == TextObfuscationMode.Visible`!**
  - **Stylus Handwriting & Smart `TextClassifier`**: Disabled.
- **Four `TextObfuscationMode`s**:
  1. **`Hidden`**: Masks every codepoint immediately with `obfuscationCharacter` (`•`).
  2. **`RevealLastTyped` (Default)**:
     - Installs `PasswordInputTransformation` onto the user edit path! When a **single character is inserted**, stores `revealCodepointIndex` and sends a reset trigger to a `Channel<Unit>(CONFLATED)`.
     - Collects via `collectLatest { delay(1500L); revealCodepointIndex = -1 }` (**`LAST_TYPED_CHARACTER_REVEAL_DURATION_MILLIS = 1500L`** = **1.5 seconds**).
     - Typing another character immediately hides the previous character and restarts the `1500ms` timer on the new character! Pasting/inserting `> 1` character hides all characters immediately (`revealCodepointIndex = -1`).
  3. **`Visible`**: Shows all plain text (e.g., "eye" toggle button), while keeping `isPassword = true` (no Copy/Cut, password semantics/IME preserved).
  4. **`System` (New in 1.12 / Android SDK 37+)**:
     - **Android < SDK 37**: Observes `Settings.System.TEXT_SHOW_PASSWORD` (`ContentObserver` on URI): if `1` (default), behaves like `RevealLastTyped` on touch and `Hidden` on physical keyboard; if `0`, behaves like `Hidden`.
     - **Android >= SDK 37**: Reads distinct touch vs hardware-keyboard system settings (`ShowSecretsSetting`: `isShowPasswordTouchEnabled` vs `isShowPasswordPhysicalEnabled`), switching dynamically per input source!
     - **Skiko (Desktop, iOS, Web)**: `rememberPlatformShowPasswordSetting()` returns `touch = false, physical = false` -> behaves like `Hidden`.

### 9.2 Stylus Handwriting (`Modifier.stylusHandwriting` & `HandwritingGestureApi34`)
Defined in [`StylusHandwriting.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/handwriting/StylusHandwriting.kt#L45-L227) and [`HandwritingGesture.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/input/internal/HandwritingGesture.android.kt#L55-L620):
- **Platform Support**:
  - **Android API >= 34**: `isStylusHandwritingSupported = true`. Expands stylus pointer hit-bounds by **`HandwritingBoundsVerticalOffset = 40.dp`** top/bottom and **`HandwritingBoundsHorizontalOffset = 10.dp`** left/right via `TouchBoundsExpansion`! When a `PointerType.Stylus` / `Eraser` exceeds touch slop horizontally/vertically (and isn't consumed by selection handles), requests focus and calls `InputMethodManager.startStylusHandwriting(view)`. Hovering shows `PointerIcon(TYPE_HANDWRITING)`.
  - **Android Gestures Supported (`performHandwritingGesture` & `previewHandwritingGesture`)**:
    1. `SelectGesture` / `SelectRangeGesture` (Character or Word granularity; live preview highlights range with `TextHighlightType.HandwritingSelectPreview` using `selectionBackgroundColor`).
    2. `DeleteGesture` / `DeleteRangeGesture` (live preview shades range with `TextHighlightType.HandwritingDeletePreview` = `textColor.copy(alpha = 0.2f)`, and automatically cleans up orphan surrounding spaces on commit!).
    3. `InsertGesture` (inserts text at spatial point `(x, y)`).
    4. `JoinOrSplitGesture` (deletes whitespace if drawn across spaces; inserts `' '` if drawn inside a word).
    5. `RemoveSpaceGesture` (removes spaces along the drawn line segment).
    6. Fallback: if text layout is unavailable or gesture misses, executes the gesture's `fallbackText` insertion.
  - **iOS**: `isStylusHandwritingSupported` in Skiko is `false`, **but** Apple Pencil **Scribble** works natively in `BasicTextField` whenever `usingNativeTextInput = true` (default on iOS, crash-hardened in PR #3201)!

### 9.3 Interactive Links (`TextLinkScope`) & Auto-Sizing (`TextAutoSize`)
- **[`TextLinkScope`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/TextLinkScope.kt#L65-L260)** (`LinkAnnotation.Url` & `LinkAnnotation.Clickable` inside `BasicText`):
  - Creates focusable, clickable, hoverable overlay bounds clipped precisely to the glyph path of each link (`Path` from `layoutResult.getPathForRange(link.start, link.end)`).
  - Applies merged reactive [`TextLinkStyles`](file:///home/antigravity/compose-multiplatform-core/compose/ui/ui-text/src/commonMain/kotlin/androidx/compose/ui/text/TextLinkStyles.kt) in strict priority order: `style` $\to$ `focusedStyle` $\to$ `hoveredStyle` $\to$ `pressedStyle`, with `PointerIcon.Hand` on hover and `LocalUriHandler.openUri` (or custom `LinkInteractionListener`) on click.
- **[`TextAutoSize.StepBased`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/TextAutoSize.kt#L65-L215)** (in `BasicText`):
  - Defaults: `minFontSize = 12.sp`, `maxFontSize = 112.sp`, `stepSize = 0.25.sp`.
  - Runs binary search (`floor` / `ceil` over quantized steps) inside `TextAutoSizeLayoutScope.performLayout` checking `didOverflow` (`didOverflowWidth || didOverflowHeight` depending on `TextOverflow` & constraints) to pick the largest non-overflowing font size in $O(\log((F_{\max} - F_{\min}) / \text{stepSize}))$ layout passes!

### 9.4 Semantics, Screen Readers & Autofill Integration
[`TextFieldDecoratorModifierNode.applySemantics`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldDecoratorModifier.kt#L510-L660) exposes:
- `editableText` = `outputText` (visual formatted text, updated reactively in A11Y tree — PR #3401), `textSelectionRange` = `visualText.selection`, `isEditable = enabled && !readOnly`, `maxTextLength` (populated from `InputTransformation.maxLength`, mapped to ARIA attributes on Web — PR #3381), `imeAction`, `password()` (when `isPassword`), and `contentDescription` (preserved for VoiceOver / TalkBack — PR #2680).
- Semantic actions: `getTextLayoutResult`, `setText` / `onAutofillText` (routes through user edit + `InputTransformation` + triggers autofill highlight), `insertTextAtCursor`, `setSelection` (supports TalkBack / VoiceOver character/word/line rotor navigation even when unfocused if selection is valid), `onClick`, `onLongClick`, `copyText`, `cutText`, `pasteText`.

---

## 10. Master Cross-Platform Behavioral & Constants Reference

### 10.1 Exact Constants Lookup Table

| Constant / Parameter | Exact Value | Source File |
| :--- | :--- | :--- |
| Cursor blink half-period (`delay`) | `500 ms` (`1000 ms` full cycle) | [`CursorAnimationState.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/CursorAnimationState.kt#L59-L63) |
| `DefaultCursorThickness` | `2.dp` (Android, iOS/macOS, BTF2 common); `1.dp` (Desktop & Web BTF1) | [`TextFieldCursor.desktop.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/desktopMain/kotlin/androidx/compose/foundation/text/TextFieldCursor.desktop.kt#L21), [`TextFieldCoreModifier.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/TextFieldCoreModifier.kt#L630) |
| `MinTouchTargetSizeForHandles` | `DpSize(40.dp, 40.dp)` | [`BasicTextField.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicTextField.kt#L702-L703) |
| Android `SelectionHandle` / `CursorHandle` height | `25.dp × 25.dp` / `25.dp × ~20.71.dp` | [`AndroidSelectionHandles.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/selection/AndroidSelectionHandles.android.kt#L45), [`AndroidCursorHandle.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/AndroidCursorHandle.android.kt#L39-L40) |
| iOS `SelectionHandle` knob diameter | `16.7.dp` (`13.dp` shadow @ `0.3f` alpha, iOS 17+); `11.dp` (iOS < 17) | [`SelectionHandles.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/selection/SelectionHandles.ios.kt#L45-L53) |
| Desktop / Web `SelectionHandle` knob diameter | `12.dp` (`6.dp` radius), `2.dp` stem | [`SelectionHandles.skiko.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/skikoMain/kotlin/androidx/compose/foundation/text/selection/SelectionHandles.skiko.kt#L45-L49) |
| iOS handle vertical visibility tolerance | `HeightToleranceFactor = 0.2f` (>= `80%` stem visible) | [`TextFieldSelectionState.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldSelectionState.ios.kt#L421) |
| Android Magnifier lateral auto-hide | `\|dragX - clampedLineX\| > magnifierSize.width / 2` | [`TextFieldMagnifier.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/internal/selection/TextFieldMagnifier.kt#L105-L108) |
| Android `MagnifierSpringSpec` | `SpringSpec(visibilityThreshold = Offset(0.01f, 0.01f))` | [`SelectionMagnifier.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionMagnifier.kt#L53-L56) |
| iOS Loupe size & `MagnifierPostTravel` | `115.dp × 80.dp`; hides below `lastBaseline + 36.dp`; X overhang `±width / 4` | [`PlatformMagnifier.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/PlatformMagnifier.ios.kt#L72), [`TextFieldSelectionManager.ios.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/iosMain/kotlin/androidx/compose/foundation/text/selection/TextFieldSelectionManager.ios.kt#L133) |
| `SelectionContainer` `AutoScrollSpeed` | `0.005f` px / (px-outside · ms) | [`SelectionManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/selection/SelectionManager.kt#L769) |
| Undo coalescing interval (`SNAPSHOTS_INTERVAL_MILLIS`) | `5000 ms` (5 seconds) | [`UndoManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/UndoManager.kt#L33) |
| BTF2 `TEXT_UNDO_CAPACITY` | `100` committed ops + `1` `stagingUndo` | [`TextUndoManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/input/TextUndoManager.kt#L269) |
| Legacy BTF1 Undo `maxStoredCharacters` | `100,000` characters | [`UndoManager.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/UndoManager.kt#L36) |
| Password reveal duration | `1500 ms` (`1.5s`), Default mask `'\u2022'` | [`BasicSecureTextField.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/BasicSecureTextField.kt#L559-L561) |
| Android `TextClassifier` timeouts | `300 ms` init / `200 ms` classify & suggest | [`PlatformSelectionBehaviors.android.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/androidMain/kotlin/androidx/compose/foundation/text/selection/PlatformSelectionBehaviors.android.kt#L420-L425) |
| Android Stylus Handwriting bounds expansion | `40.dp` vertical / `10.dp` horizontal | [`StylusHandwriting.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/handwriting/StylusHandwriting.kt#L225-L226) |
| Web Floating Toolbar geometry | `56.dp` height, `16.dp` gap above selection (`72.dp` offset), `6.dp` elevation | [`WebContextMenuToolbarUi.web.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/webMain/kotlin/androidx/compose/foundation/text/WebContextMenuToolbarUi.web.kt#L208-L218) |
| `TextAutoSize.StepBased` defaults | `min = 12.sp`, `max = 112.sp`, `step = 0.25.sp` | [`TextAutoSize.kt`](file:///home/antigravity/compose-multiplatform-core/compose/foundation/foundation/src/commonMain/kotlin/androidx/compose/foundation/text/TextAutoSize.kt#L72-L76) |

### 10.2 Side-by-Side Platform Behavioral Summary

| Feature | Android | Desktop (Win / macOS / Linux) | iOS (`usingNativeTextInput = true` / `false`) | Web (JS & Wasm) |
| :--- | :--- | :--- | :--- | :--- |
| **Default Context Menu Stack** | New (`isNewContextMenuEnabled = true`) | Legacy (`false`) + `LocalTextContextMenu` / `JPopupTextMenu` | Legacy (`false`) -> Native `UIEditMenuInteraction` | Legacy (`false`) -> `WebTextToolbar` pill + right-click |
| **Single-Tap Caret Placement** | Exact character offset + shows `CursorHandle` | Exact character offset (no `CursorHandle`) | Native UIKit (`true`) or Cupertino word-edge snap + CJK char-exact (`false`) | Exact character offset (no `CursorHandle`) |
| **Long-Press on Text** | Selects word + `TextClassifier` + magnifier + `Selection` menu | Selects word + `Selection` handles | Native (`true`) or collapsed caret scrub + Loupe + stationary `Cursor` menu (`false`); `SelectionContainer` uses `None` | Selects word + lollipop handles + pill toolbar |
| **Magnifier & Axis Clamping** | API 28+: clamped to **rendered line `[lineLeft, lineRight]`**, locked to line Y-midpoint, hides past `> width/2` lateral over-drag, 1D-snap X / 2D-spring Y, hidden on empty field | No-op | iOS 17+: `BasicTextField` clamps X to **field bounds `± width/4`**, shows on **empty field**, hides below `lastBaseline + 36.dp`; `SelectionContainer` uses Android line-clamping | No-op |
| **`Copy` Collapses Selection?** | **Yes** on touch floating toolbar; **No** on `Ctrl+C` | **No** (selection preserved) | **No** (selection preserved) | **No** (selection preserved) |
| **Right-Click Word Auto-Select** | N/A | **macOS only** (Win/Linux preserve caret) | N/A | Preserves selection/caret |
| **Paste Menu Pre-Check** | MIME check (`text/*`) without reading clip (no toast) | AWT `DataFlavor` / native pasteboard check | `UIPasteboard.hasStrings` | Always `true` (avoids browser permission prompt) |
