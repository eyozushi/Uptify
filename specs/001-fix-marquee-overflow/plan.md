# Implementation Plan: Fix Task Name Marquee Overflow

**Branch**: `001-fix-marquee-overflow` | **Date**: 2026-03-20 | **Spec**: [spec.md](./spec.md)

---

## Summary

The `AutoScrollText` widget is defined identically in both `lyric_notes_editor_screen.dart` and
`lyric_notes_expanded_view.dart`. Its overflow detection method (`_checkIfNeedsScroll`) has two
bugs: it silently skips when the scroll controller has no clients yet, and it never uses
Flutter's `didExceedMaxLines` flag. The fix replaces the timing-dependent postFrameCallback
approach with a `LayoutBuilder` that provides the actual available width during layout and uses
`TextPainter.layout(maxWidth: ...)` + `didExceedMaxLines` — Flutter's standard overflow
detection. The duplicate class is then deleted from the expanded view, which already imports
the editor screen.

---

## Technical Context

**Language/Version**: Dart / Flutter (mobile — iOS primary)
**Primary Dependencies**: Flutter SDK (`LayoutBuilder`, `TextPainter`, `AnimationController`)
**Storage**: N/A
**Testing**: Manual visual test on device / simulator
**Target Platform**: iOS (and Android)
**Project Type**: Mobile app
**Performance Goals**: 60 fps; `TextPainter` measured at most twice per rebuild (not per frame)
**Constraints**: Only touch the two listed files; prefer a single canonical widget definition
**Scale/Scope**: Two screens, one shared widget

---

## Constitution Check

Constitution file is the unfilled template — no project-specific gates defined.
No violations to track.

---

## Project Structure

### Documentation (this feature)

```
specs/001-fix-marquee-overflow/
├── plan.md          ← this file
├── research.md      ← Phase 0 complete
└── tasks.md         ← Phase 2 output (/speckit.tasks — not created here)
```

### Source Code

```
lib/widgets/lyric_notes/
├── lyric_notes_editor_screen.dart   ← fix AutoScrollText class (canonical)
└── lyric_notes_expanded_view.dart   ← delete duplicate AutoScrollText class
```

---

## Phase 0: Research — COMPLETE

See [research.md](./research.md).

**Resolved decisions:**
- Use `LayoutBuilder` + `textPainter.didExceedMaxLines` for overflow detection
- Remove duplicate `AutoScrollText` from expanded view
- Keep `horizontal: 90` header padding unchanged

---

## Phase 1: Implementation Design

### Change A — `lyric_notes_editor_screen.dart`: Fix `AutoScrollText`

**Scope**: The `AutoScrollText` / `_AutoScrollTextState` class at the bottom of the file
(lines 2889–3025). No changes to any other part of the file.

#### Remove

| What | Why |
|------|-----|
| `_checkIfNeedsScroll()` method | Replaced by `LayoutBuilder` |
| `postFrameCallback` call in `initState` | No longer needed |
| `didUpdateWidget` override | `LayoutBuilder` re-runs on every rebuild automatically |

#### Add

**`_applyScrollState(bool overflows, double textWidth, double containerWidth)`**

Idempotent. Called from a `postFrameCallback` inside the `LayoutBuilder` builder.

```
if state unchanged → return early
update _needsScroll, _textWidth, _containerWidth
stop and reset animation controller
jump scroll to 0
if overflows:
  compute scrollDistance = textWidth - containerWidth
  set animation duration = scrollDistance * 30 ms
  after 2-second delay: forward animation (if still mounted and overflowing)
```

**Updated `build()`**

```
GestureDetector(onTap)
  └─ LayoutBuilder
       └─ builder(context, constraints):
            1. TextPainter.layout(maxWidth: constraints.maxWidth)  ← constrained
               → overflows = textPainter.didExceedMaxLines         ← Flutter's detection
            2. if overflows:
                 TextPainter.layout()  (unconstrained)             ← for scroll distance
                 fullTextWidth = tp.width
            3. addPostFrameCallback → _applyScrollState(overflows, fullTextWidth, constraints.maxWidth)
            4. return ClipRect
                 └─ SingleChildScrollView(controller, horizontal, NeverScrollable)
                      └─ Text(maxLines: 1, overflow: visible)
```

**Key property**: The `ClipRect + SingleChildScrollView` is always in the widget tree
(regardless of overflow state). This keeps the scroll controller attached and avoids
conditional widget-tree swaps.

#### State fields — unchanged

`_scrollController`, `_animationController`, `_needsScroll`, `_textWidth`, `_containerWidth`
— all preserved. `dispose()` is unchanged.

#### `_onAnimationStatus` and `_onAnimationTick` — unchanged

The loop logic (scroll to end → pause 2s → reset → pause 2s → repeat) is correct and stays.

---

### Change B — `lyric_notes_expanded_view.dart`: Delete duplicate `AutoScrollText`

**Scope**: Delete the entire `AutoScrollText` + `_AutoScrollTextState` class block
(currently lines 526–662). Nothing else in this file changes.

**Why it still works**: Line 5 already has `import 'lyric_notes_editor_screen.dart'`,
which exports `AutoScrollText`. After deleting the local definition, Dart resolves
`AutoScrollText` to the imported (now fixed) class.

---

## Complexity Tracking

No constitution violations. No complexity justification required.

---

## Verification Checklist (manual, post-implementation)

| Scenario | Expected result |
|----------|----------------|
| Short task name (fits in 90 px margin) | Static text, zero animation |
| Long task name (overflows 90 px margin) | Marquee starts after ~2 s delay |
| Name at exact boundary | Static (didExceedMaxLines = false at boundary) |
| Navigate editor → expanded view | Animation state reinitialised correctly |
| Empty task name | No animation, no crash |
| Device 375 pt width | No button overlap |
| Device 390 pt width | No button overlap |
| Device 430 pt width | No button overlap |
