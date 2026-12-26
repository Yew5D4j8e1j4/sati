# Replicate the Qt test suite in Sati

**Destination:** `tests/qt/` in `/home/mom/Projects/sati`.  
**Reference:** `/home/mom/Projects/lib/qtbase`, Qt 6.12.1, commit `5af1a37e31a869cd6eb8a73d82e2c71a450e6634`.  
**Sati baseline:** `38f26b929bb6b51b3d7660b4695e9bc89f32975c`.

This is a plan, not a test port or a parity result. Sati has tests alongside its packages today and no central test directory. The new suite will own `tests/qt/`; the existing tests remain where they are.

## 1. What “1:1” means

Mirror **each upstream test case and data row**, including negative cases, setup conditions, and the behavior it asserts. A parametrized Odin test may run many rows, but each Qt row must keep its original identity and be individually runnable and reportable. Mirror Qt's test hierarchy so a reference is easy to find both ways.

**Port the assertion, not Qt's widget objects.** A Qt test may call setters on a persistent widget and observe signals. A Sati test will own its values in Odin structs, declare the real Sati controls each frame with stable IDs, submit input, and check observable state at the appropriate frame boundary. No retained widget tree, Qt API emulation, C++ test wrappers pretending to be Odin ports, or mock widgets that manufacture a passing outcome.

A case that depends on a missing feature stays visible as **blocked**. A case testing a Qt-only API or a subsystem Sati does not provide keeps its row with the exact reason. Qt Base includes networking, SQL, CMake/build integration, Qt Test itself, binary compatibility, and other areas outside Sati's current scope. Inventory them all. Making them executable 1:1 would require shipping corresponding capabilities or defining a real target for the tested contract; a dummy test or a changed assertion does not fulfill that requirement. Don't treat “all applicable tests pass” as “all Qt tests replicated.”

“Qt” here refers to the pinned local Qt Base repository. Other Qt modules and KDE add-ons are separate repositories; adding them requires their own pinned inventories. Breeze-specific Sati tests can supplement the Qt suite without being counted as Qt cases.

## 2. Folder and case inventory

```text
tests/qt/
  PLAN.md
  inventory/        # upstream revision, case/row catalog, source and data provenance
  support/          # test-only frame, event, clock, compositor and comparison fixtures
  auto/             # mirrors Qt Base tests/auto/ paths
  baseline/         # image/style/text comparisons
  benchmarks/       # behavior-equivalent named workloads
  manual/           # original procedures, environment, expected observations
  libfuzzer/        # equivalent fuzz targets; seed/reproducer IDs
  squish/           # corresponding Odin end-to-end scenarios and their original IDs
```

Support assets and services (Qt's `tests/shared`, `testserver`, and per-suite data) get accounted for alongside the cases that use them. Store only genuinely portable data or independently authored equivalents. Preserve provenance and license notices. Many Qt test sources are `LicenseRef-Qt-Commercial OR GPL-3.0-only`; verify each source and fixture's terms before translating or copying it. Do not assume a mechanical C++→Odin translation changes its license.

1. Inventory from the pinned Git tree, Qt test registration/build inputs, and Qt Test executable enumeration where buildable (`-functions`, `-datatags`). Record manual and scripted cases, fuzz targets, and scenario/benchmark variants separately. The checkout has **12,206 tracked files under `tests/`**, including fixtures and build files; that is **not** a case count.
2. Enumerate the union across platform and build-feature configurations. Record conditional branches, inherited/generated cases, Qt skips/expected failures and data tags; do not let a Linux build silently omit Windows, Android or optional-module rows. Retain unresolved dynamic/conditional enumeration as an explicit inventory issue.
3. Give each case a key such as `auto/widgets/widgets/qlineedit::tst_QLineEdit::undo/<data-tag>`. Store its source path, case name, data tag, prerequisites, assertions, Sati path, test layer, and expected runtime environments. A manual scenario has its upstream scenario ID and expected observations; a fuzz target has the property and seed/repro references rather than attempting to enumerate every mutation.
4. Add an Odin inventory check that rejects orphaned/duplicate IDs, missing rows, and mapped tests that are not discoverable. Publish independent counts for **inventoried**, **implemented**, **run**, **passing/failed**, **blocked**, **platform-skipped** and **no Sati equivalent**. Keep approved behavior differences explicit; they do not count as identical passes. Verify counts by configuration, not only across the union.

## 3. Test layers

| Qt test type | Sati counterpart | Required evidence |
|---|---|---|
| Widget or layout behavior | `core:testing` and an actual Sati headless frame fixture with ordinary app-owned values | Assert values, geometry, focus, selection, callbacks and event order, including intermediate states. |
| Native Wayland protocol | Odin test client/fixture driving the **production Sati backend** against a deterministic test compositor | Assert requests, event order, buffer lifetime, error/cancel handling, and teardown. Sending normalized events directly is a widget test, not a Wayland test. |
| Desktop end-to-end | Paired Qt and Sati fixtures driven through the real desktop | Native focus, grabs, dialogs, clipboard/DnD, window transitions, IME and scaling. Keep the live runs opt-in and compositor-labeled. |
| Visual baseline | Fresh Qt reference and Sati captures in a matched profile | Compare geometry and pixels; keep theme, font, DPI, renderer, and animation state recorded. Exact means zero unexplained deterministic differences. Keep Qt generic style baselines distinct from Breeze. |
| Benchmark | Same workload and measured boundary on each side | Report operation counts and comparable timing distributions. Do not reuse Qt timing values as automatic pass thresholds. |
| Fuzz / negative input | Odin target over the equivalent Sati capability | Preserve the input contract, invariants, seeds and minimized reproducers; record non-equivalent targets explicitly. |
| Manual, platform-specific or Qt-internal tests | Explicit procedure, native target harness or blocked inventory entry | No pass without the required environment and real assertion. A compile-only check is its own result. |

### How a widget case translates

For a Qt line-edit selection/undo case, keep the original initial text, key sequence and expected text/caret/selection at each checkpoint. The Sati fixture opens a context, builds the field at a stable ID, publishes its layout, then feeds one prescribed input at a time and runs the required frames. Assert the same visible selection and text plus the equivalent app callback, if Qt asserts a signal. If the Qt case separately asserts a private member unrelated to visible behavior, map that assertion to a real Sati invariant only when it is genuinely equivalent; otherwise keep it flagged as a Qt-specific assertion.

The same rule applies to deletion during callbacks, nested popups, focus return, or drag cancellation. The test models the Sati app stopping declaration or mutating state at the corresponding point; it does not keep a hidden widget alive for the test. An input-driven test must travel through the normal input path and must not force focus, value, or scroll position to make it pass. Use deterministic clocks and real readiness signals; only advance the number of frames needed for the intended interaction.

## 4. Work order

1. **Freeze and enumerate Qt Base.** Capture configuration manifests, case IDs and fixture/license inventory. Build the Qt reference harness and record which cases actually run. Keep upstream failures and skips distinct from Sati behavior.
2. **Prove the harness on representative cases.** Port one data-driven editor suite slice (`qlineedit`), one focus/modal slice (`qdialog`), one layout/gesture slice (`qsplitter`), one mocked Wayland slice (seat or xdg-shell), and one visual baseline. Deliberately change text, geometry, focus or event order in a fixture and verify that the corresponding assertion fails. Expand these into full suites only after the harness catches the failures.
3. **Port whole widget families.** Start with focus/navigation, buttons, editing and selection; then combos, menus, overlays, layout/scrolling, list/tree/table, dialog and main-window capabilities. Finish a family case-by-case, including cancel, invalid values, disabled controls, pointer drag/release, repeat and teardown. When a case fails because of a missing Sati primitive, keep the reference expectation and track the implementation separately.
4. **Port native, visual and platform suites.** Add Wayland shell/window/seat, keyboard and IME, clipboard and DnD, screen/scale, rendering and resource-lifecycle cases. Extend Windows and Android only on real targets where required. Pair mock-protocol coverage with live desktop coverage. For the existing Niri workflow use an empty workspace, leave workspace 1 alone, and restore focus/workspace after the run.
5. **Account for the rest of Qt Base.** Port shared GUI/core contracts where they exist, then review build, platform, tooling, networking, SQL and other Qt-only rows. For every missing contract, record the exact capability that would make the test executable. If literal all-case execution remains the goal, those are new feature work, not waived checks.
6. **Add repeatable runs.** Default suite: fast deterministic Odin tests, per-family/per-case selection, stable seed, no Qt runtime dependency for translated behavior tests. Separate lanes: protocol tests, reference/visual comparisons, native replay, benchmarks and fuzzing, with a manifest of prerequisite services and backends. Keep existing Sati tests running independently.

## 5. Completion rules

- Every discovered upstream case, data tag, scripted scenario and named workload resolves to exactly one traceable entry. No silent omissions, consolidated rows, “always passes” placeholders, or all-skipped suites reported as passes.
- An executable counterpart drives real Sati APIs and retains each upstream expectation at the right layer. Fixtures can be shared; results stay reported per case and row.
- For each supported configuration, publish reference and candidate outcomes, actual backends, and any approved divergence. A source-equivalent headless test does not stand in for interaction with a compositor.
- “Inventory complete,” “shared GUI coverage complete,” and **“full 1:1 replication”** are separate milestones. Full replication requires runnable equivalents and successful verification for the entire agreed reference suite; open out-of-scope and unsupported rows prevent that claim.
