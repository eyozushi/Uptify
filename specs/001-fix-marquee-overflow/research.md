# Research: Fix Task Name Marquee Overflow

**Branch**: `001-fix-marquee-overflow` | **Phase**: 0 | **Date**: 2026-03-20

---

## Root Cause Analysis

### Finding 1: `_checkIfNeedsScroll` has a timing guard that silently skips the check

**Location**: `AutoScrollText._checkIfNeedsScroll()` in both files (identical copy).

```dart
void _checkIfNeedsScroll() {
  if (!mounted) return;
  // ...measures text width...
  if (_scrollController.hasClients) {   // ← timing-dependent guard
    _containerWidth = _scrollController.position.viewportDimension;
    _needsScroll = _textWidth > _containerWidth;
    // start animation...
  }
  // If hasClients is false: nothing runs. _needsScroll stays false. No animation.
}
```

If `_scrollController.hasClients` is false when the `postFrameCallback` fires (e.g., widget is
in a subtree that hasn't completed layout), `_needsScroll` stays `false` and no animation ever
starts — even for text that clearly overflows.

### Finding 2: `TextPainter.layout()` is called without `maxWidth` — Flutter's `didExceedMaxLines` is never used

```dart
final textPainter = TextPainter(
  text: TextSpan(text: widget.text, style: widget.style),
  textDirection: TextDirection.ltr,
  maxLines: 1,
)..layout();   // ← no maxWidth = unconstrained = didExceedMaxLines always false
```

`textPainter.didExceedMaxLines` — Flutter's built-in overflow flag — is only set when
`layout(maxWidth: ...)` is called with a finite constraint. The current code uses unconstrained
layout, so the overflow flag is never used. Instead the code manually compares
`_textWidth > _containerWidth`, which is correct in principle but depends on the
`viewportDimension` timing issue in Finding 1.

### Finding 3: `AutoScrollText` is defined identically in both files

- `lyric_notes_editor_screen.dart` lines 2889–3025
- `lyric_notes_expanded_view.dart` lines 526–662

The expanded view already imports the editor screen (`import 'lyric_notes_editor_screen.dart'`).
The local definition shadows the import but they are byte-for-byte identical. Any future fix
applied to one copy must be manually mirrored to the other — a maintenance hazard.

---

## Decisions

### Decision 1: Use `LayoutBuilder` + `textPainter.didExceedMaxLines` for overflow detection

- **Chosen**: Replace `_checkIfNeedsScroll` (postFrameCallback + `hasClients` guard) with a
  `LayoutBuilder` in `build()`. The `LayoutBuilder` provides actual constraints synchronously
  during layout — no timing issue. Call `textPainter.layout(maxWidth: constraints.maxWidth)`,
  then read `textPainter.didExceedMaxLines` — Flutter's standard overflow detection.
- **Rationale**: Eliminates the `hasClients` timing hazard. Uses the API Flutter provides
  specifically for this purpose. Available width comes from layout constraints, not from a
  measured `viewportDimension` read after the fact.
- **Alternatives considered**:
  - Keep `viewportDimension` with a retry loop — fragile, adds complexity.
  - Use `GlobalKey` to measure the container — more invasive, still timing-dependent.
  - Use `OverflowBox` — changes layout semantics, harder to reason about.

### Decision 2: Remove the duplicate `AutoScrollText` from the expanded view

- **Chosen**: Delete `AutoScrollText` / `_AutoScrollTextState` from
  `lyric_notes_expanded_view.dart` (lines 526–662). The existing import
  `import 'lyric_notes_editor_screen.dart'` already makes the editor-screen definition
  available.
- **Rationale**: Single source of truth. The fix in Decision 1 only needs to be applied once.
- **Alternatives considered**: Move the class to a shared file — requires a third file, which
  violates the "only touch the two affected files" constraint.

### Decision 3: Keep the `horizontal: 90` header padding unchanged

- **Chosen**: The hardcoded `Padding(horizontal: 90)` in both headers remains as-is.
- **Rationale**: It correctly reserves visual space around the buttons on both sides
  (left button: 32 px, right buttons: 72 px expanded / 56 px editor — both ≤ 90 px).
  With `LayoutBuilder` inside `AutoScrollText`, the widget gets the actual constrained
  width that the padding creates. No separate measurement of button sizes is needed.
- **Alternatives considered**: Replace with `LayoutBuilder`-driven button measurement —
  correct but requires layout changes in the header, touching more code than necessary.

---

## Animation State Management (revised)

Replace the three-step async chain (`initState` → `postFrameCallback` → `hasClients` check)
with a simpler two-step flow:

1. `LayoutBuilder` builder detects overflow and calls
   `WidgetsBinding.instance.addPostFrameCallback((_) => _applyScrollState(...))`.
2. `_applyScrollState` starts or stops the animation. It is idempotent — repeated calls
   with the same state are no-ops.

`didUpdateWidget` can be removed entirely because `LayoutBuilder` re-runs its builder on
every rebuild (including when the parent rebuilds due to a `text` change).

---

## Files changed (two total)

| File | Change |
|------|--------|
| `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart` | Fix `AutoScrollText`: replace `_checkIfNeedsScroll` + postFrameCallback with `LayoutBuilder` + `didExceedMaxLines` |
| `lib/widgets/lyric_notes/lyric_notes_expanded_view.dart` | Delete duplicate `AutoScrollText` class (lines 526–662) |
