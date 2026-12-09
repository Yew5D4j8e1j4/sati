---
name: anti-slop-engineering
description: Enforces deterministic engineering guardrails, verification-first workflows, and restrained, motivated UI design to eliminate AI-generated code and UI slop. Use when writing code, refactoring architecture, building interfaces, or preparing pull requests.
---

# Anti-Slop Engineering & UI Skill

This skill governs both code architecture and user interface craft. Follow two foundational laws:

1. **The Inverse Trust Pyramid (Code):** Rely on deterministic guardrails (compilers, types, linters, boundaries) first, automated runtime verification second, and prose instructions last.
2. **The Motivated Move (UI):** Every visual element, animation, and string must orient the user, communicate state, or reduce cognitive friction. If a design choice only exists to announce that you knew how to make it, delete it.

## 1. Engineering & Codebase Hygiene

### Treat the Codebase Like a Garden

- Do not replicate existing debt. If you encounter legacy workarounds, deprecated patterns, or anti-patterns, do not copy them into new code.
- Lint first, then clean up. When eliminating an anti-pattern, introduce a deterministic lint rule to block new instances before refactoring existing occurrences.
- Encode boundaries in structure. Keep execution contexts and domains separated into explicit top-level directories (e.g., `server/` vs. `client/`, `electron-main/` vs. `electron-renderer/`). Never introduce cross-boundary imports.

### Deterministic Guardrails Over Prose

- Turn corrections into checks. Whenever a mistake is caught in review, encode the fix into types, API design, or a custom lint rule with a root-cause error message explaining why the pattern is banned and what architectural fix to apply.
- Avoid nuance-heavy raw APIs in product code. Prefer vetted internal framework wrappers over error-prone raw primitives (e.g., do not use raw React `useEffect` in product code when a framework abstraction exists).
- Ban comments as escape hatches. Do not write comments to justify hacky workarounds (such as ad-hoc `setTimeout`, `requestAnimationFrame`, or `requestIdleCallback` timers). Fix the underlying state or lifecycle issue instead.

## 2. Verification-First Workflow

- Allocate the majority of your effort and token budget (~70%+) to verifying behavior rather than just generating code.
- Verify at runtime. Execute the real application and inspect it via debugging interfaces (e.g., Chrome DevTools Protocol, browser drivers) rather than guessing from static code.
- Use feature maps and custom CLIs. Consult the project's user-facing feature map to locate UI elements accurately, and use reusable verification CLIs/drivers to test flows reliably.
- Verify state and edge cases. For complex UI or distributed flows, use property-based UI tests, state machine visualizations (state charts), and formal checks where configured.
- Deliver verification artifacts. Attach proof of correctness—screenshots, screen recordings, state charts, or trace outputs—to every PR so human reviewers inspect outcomes rather than raw diffs.

## 3. UI/UX Craft: Banned Smells & Fixes

Before writing or modifying any UI component, enforce these rules:

### 1. No Monospace "Eyebrows" or Tactical Furniture

- **Avoid:** Uppercase, tracked-out monospace labels above headings or cards (`01 // SYSTEM STATUS: OPTIMAL`, `// 02 — CONFIGURATION MODULE`).
- **Instead:** Let a clear heading (Project Settings) stand on its own. Reserve monospace strictly for genuine terminal output, code, or serial numbers.

### 2. No Context Leakage

- **Avoid:** Exposing implementation details, build tools, prompt constraints, database field names, or server internals in user-facing copy (e.g., "100% Client-Side WebAssembly Processing", "Your upload is in the queue", "Save 3 contacts as known people").
- **Instead:** Write strictly from the user's perspective and task.

### 3. No Pulsing Badges or Fake Telemetry

- **Avoid:** Pulsing green/blue dots or static status pills (ACTIVE, LIVE, SYNCED, VERIFIED, SYSTEM READY) on normal, perpetual states.
- **Instead:** Only display badges for exceptional or in-flight states (DISCONNECTED, ERROR, SYNCING (3 items left)). Never animate a badge unless it represents active background work.

### 4. No Generic Purple / Aurora Monoculture

- **Avoid:** Unprovoked `#6366f1` / `#8b5cf6` indigo/violet buttons, 135° diagonal gradients, and blurry background "aurora" orbs.
- **Instead:** Use high-contrast neutrals with a single deliberate accent color. Prefer flat, solid colors over gradients.

### 5. No "Fingernail" Cards or Card Inception

- **Avoid:** Curved notches/pill tabs sticking out of cards, nested cards inside cards, or wrapping every element in `border rounded-xl p-4 shadow-sm` inside a rigid equal-column grid.
- **Instead:** Structure hierarchy with whitespace, typographic scale, divider rules, and asymmetric layouts that prioritize the primary workspace.

### 6. No Emoji Decoration

- **Avoid:** Prefixing headers, navigation links, buttons, or bullets with emojis (🚀, ✨, 💡, 🔥).
- **Instead:** Ban emojis in UI controls and headings. Use a single, consistent icon set (e.g., Lucide, Phosphor, Heroicons) only when the icon adds functional clarity.

### 7. No Performative Marketing Copy ("Study-Group Slop")

- **Avoid:** Startup buzzwords (Elevate, Supercharge, Unleash, Streamline, Empower, Unlock, Transform, Seamless, Intuitive), empty formulas ("It's not just a dashboard — it's your command center"), login-screen slogans, or redundant hints that repeat a button's label.
- **Instead:** Write literal, humble, functional copy:
  - Bad: "Supercharge your team's velocity with next-generation issue tracking."
  - Good: "Assign bugs, track progress, and ship updates."
  - Bad: [Add a reference] + "Add a reference to something whose value you know..."
  - Good: [Add a known value] (no explanatory sentence).

### 8. No Second-Order "Tasteful AI" Clichés

- **Avoid:** Defaulting to warm oatmeal/cream backgrounds (`#FBF9F5`), editorial serifs (Fraunces, Playfair) paired with JetBrains Mono, terracotta/sage accents, and decorative `//` slashes.
- **Instead:** Match the visual language to the actual medium and problem domain.

## 4. Pre-PR Audit Checklist

Run this audit before marking any task complete:

### Code & Verification

- [ ] All type checks, strict compiler flags, and lint rules pass without suppressions or escape-hatch comments.
- [ ] No cross-boundary imports or banned raw APIs were introduced.
- [ ] Any recurring mistake encountered during this task was encoded into a deterministic check or lint rule.
- [ ] Runtime verification passed and artifacts (screenshots, videos, or state charts) are attached.

### UI & Copy (The Filmmaker's Rulebook)

- [ ] Motivation: Every animation, gradient, and border communicates state or hierarchy.
- [ ] Eyebrows: Zero decorative monospace tags or numbered prefixes above headers.
- [ ] Telemetry: Badges appear only for dynamic, critical, or non-default states.
- [ ] Leakage: Zero mentions of tech stack, architecture, or prompt instructions in UI copy.
- [ ] Copy Voice: Direct, literal nouns and verbs; zero hype buzzwords or redundant button hints.
- [ ] Containers: Layout relies on whitespace and type contrast rather than nested bordered cards.
- [ ] Iconography: Zero emojis in controls or headings; consistent functional icons only.
