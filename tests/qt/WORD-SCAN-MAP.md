# Qt vs Sati: what counts as a word when editing

**Scope:** ordinary left-to-right text in Qt 6.12.1 `QLineEdit` and Sati's standard text field at `38f26b9`. Source notes below cover related multiline, selection and password paths; those are not all covered by the runtime probes.

## Verified caret movements

`|` marks the caret. `·` is one space. On Linux, the Sati probe pressed Ctrl+Right or Ctrl+Left through its public event API in a headless frame. The Qt probe used the same word-forward/backward operations directly on a real `QLineEdit` in the offscreen Qt backend. These probes compare the resulting caret, not compositor keyboard delivery.

| Start | Move | Qt | Sati |
|---|---|---|---|
| `\|Some·Text` | Forward | `Some·\|Text` | `Some\|·Text` |
| `\|Some···Text` | Forward | `Some···\|Text` | `Some\|···Text` |
| `So\|me·Text` | Forward | `Some·\|Text` | `Some\|·Text` |
| `Some\|·Text` | Forward | `Some·\|Text` | `Some·Text\|` |
| `\|··Some·Text` | Forward | `··\|Some·Text` | `··Some\|·Text` |
| `A\|,··B` | Forward | `A,··\|B` | `A,\|··B` |
| `\|A—B` | Forward | `A—B\|` | `A\|—B` |
| `\|A🙂B` | Forward | `A🙂B\|` | `A\|🙂B` |
| `\|élan` (decomposed accent) | Forward | `élan\|` | `e\|◌́lan` — boundary between the `e` and its combining accent |
| `Some·\|Text` | Backward | `\|Some·Text` | `\|Some·Text` |
| `A—B\|` | Backward | `\|A—B` | `A—\|B` |
| `Some·Te\|xt` | Forward | `Some·Text\|` | `Some·Text\|` |

The whitespace difference goes **both ways** for forward deletion. From `|Some·Text`, Sati deletes less (`Some` vs Qt's `Some·`). From `Some|·Text`, the measured word bounds imply Sati deletes more (`·Text` vs Qt's `·`). The first deletion is already confirmed by the failing Qt port. The second is derived from the measured caret positions and the deletion call paths; it was not replayed as a separate deletion case here.

## Rules behind those results

| Rule | Qt `QTextLayout::SkipWords` | Sati |
|---|---|---|
| What is a word? | A run of anything that is neither whitespace nor a member of Qt's **explicit separator list**. A consecutive run of listed separators is another stop. | Three Unicode-based classes: whitespace; letters/numbers/underscore; everything else. Consecutive characters of one class are consumed together. |
| Forward from within a run | Consume the rest of the run, then consume following whitespace. | Consume the rest of the run and stop immediately at a different class. |
| Forward from whitespace | Consume only the whitespace and land at the start of the next run. | Consume the whitespace **and** the following run, landing after it. |
| Backward | Consume whitespace before the caret first, then one run to its start. | Same order on ordinary words; differing character classes can change which run it finds. |
| Punctuation and accents | Comma, hyphen, apostrophe and other explicitly listed characters break the scan. An em dash, emoji and combining accent are not in that list. This scan is not Unicode word segmentation. | The em dash, emoji and combining accent fall into the catch-all class, so each can split a run of letters. An accent can produce a caret boundary inside one visibly accented letter. |

Neither tool treats ASCII `_` as a separator in this scan. See the exact ASCII separator list in [`QTextEngine::atWordSeparator`](../../../lib/qtbase/src/gui/text/qtextengine.cpp#L3053). For spacing, Qt's layout uses whitespace attributes populated from `QChar::isSpace`; Sati uses Odin's `unicode.is_white_space`. An exhaustive Unicode whitespace comparison was not run.

## What shares the scanner

- **Ctrl+Arrow:** forward/backward word helpers choose the caret. With Shift the same destination extends selection. With an existing selection and no Shift, Sati first collapses to the relevant edge; Qt's `QLineEdit` word-move branch calls word movement on the active caret. This is a separate behavior to verify with selections in both directions.
- **Ctrl+Delete / Ctrl+Backspace:** with no selection, delete up to the same forward/backward boundary. With an existing selection, both delete the selected range instead. The ported `deleteWordByKeySequence` rows cover this, including punctuation-free full and partial selections.
- **Double-click and word drag:** Sati's separate `text_word_range_at` selects a contiguous class, also used by touch word selection and word-granularity drag. Qt `QLineEdit::mouseDoubleClickEvent` calls `selectWordAtPos`, which derives its bounds from `SkipWords` and trims trailing spaces past the hit. Merely adding a trailing-space loop to Sati's keyboard scan would not establish mouse-selection parity.
- **Multiline:** Sati scans within a hard `\n`-delimited line and crosses a newline by one step when already at that boundary. Qt's `QTextEdit` uses `QTextCursor::NextWord`/`PreviousWord` for word deletion, with document block transitions and layout scans within the block. `EndOfWord` is a **different** Qt cursor action. Verify wrapped lines and actual paragraph breaks in a distinct multiline fixture.
- **Password and RTL:** Qt's `QLineEdit` word arrows reverse with layout direction and non-normal echo modes use endpoint navigation. Sati's word arrows use logical backward/forward paths and password mode jumps to buffer endpoints. Qt line-edit word-delete calls the layout scanner even in its separate deletion branch; Sati word-delete calls its helpers on the real buffer. Treat masked editing and RTL as separate test sets. No parity claim for either.

## References and next assertions

- Sati `src/text_edit.odin`: `text_classify_rune`, `text_word_prev`, `text_word_next`, `text_word_range_at` (lines 325–440); keyboard handling and edit commands (1480–1564, 2114–2155, 2172–2222).
- Qt Base `src/gui/text/{qtextlayout.cpp,qtextengine.cpp}`: `nextCursorPosition`, `previousCursorPosition`, `atWordSeparator`; `src/widgets/widgets/{qwidgetlinecontrol.cpp,qwidgetlinecontrol_p.h}`: `cursorWordForward/Backward`, `selectWordAtPos`, word-move and word-delete handlers.
- First regression: `auto/widgets/widgets/qlineedit/word_deletion_test.odin`, `delete_end_from_first_no_selection`. For a future fix, test both sides of a whitespace boundary, backward controls, punctuation that Qt does and doesn't split, decomposed accents, selection extension and collapse, and the multiline routes. Match the target Qt behavior before choosing any change to Sati's shared scanner.

This map adds no production changes. The caret table is a probe, not broader verified Qt text-editor parity.
