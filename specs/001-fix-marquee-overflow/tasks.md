# Tasks: Fix Task Name Marquee Overflow

**Input**: Design documents from `/specs/001-fix-marquee-overflow/`
**Prerequisites**: plan.md ✓ spec.md ✓ research.md ✓

**Organization**: Tasks are grouped by user story to enable independent implementation
and testing of each story.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1, US2, US3)
- Exact file paths are included in every task description

---

## Phase 1: Foundational (Blocking Prerequisite)

**Purpose**: Remove the duplicate `AutoScrollText` class from the expanded view.
This is required before any user story work so that the fix in Phase 2 automatically
applies to both screens via the existing import.

**⚠️ CRITICAL**: Phases 2–4 assume this is complete. T001 may run in parallel with
T002 since they touch different files, but T003 onwards depend on T001 being merged.

- [x] T001 [P] Delete the duplicate `AutoScrollText` and `_AutoScrollTextState` class block (lines 525–662) from `lib/widgets/lyric_notes/lyric_notes_expanded_view.dart`. The existing `import 'lyric_notes_editor_screen.dart'` on line 5 already exports `AutoScrollText`, so no other change is needed in this file.

**Checkpoint**: `lyric_notes_expanded_view.dart` no longer defines `AutoScrollText`. The app still compiles because the class is resolved from the import.

---

## Phase 2: User Story 1 — Short Task Name Displayed Statically (Priority: P1) 🎯 MVP

**Goal**: When the task name fits within the available header width, show it statically
with no animation. This is the baseline behavior covering the majority of real task names.

**Independent Test**: Run the app, open a note with a short task name (e.g., "Piano").
Verify: title is fully visible, not moving, no overlap with the back button or edit button.

### Implementation for User Story 1

- [x] T002 [P] [US1] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, remove the entire `_checkIfNeedsScroll()` method from `_AutoScrollTextState`. This method is replaced by the `LayoutBuilder` added in T004.

- [x] T003 [US1] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, remove the `WidgetsBinding.instance.addPostFrameCallback((_) { _checkIfNeedsScroll(); })` call inside `_AutoScrollTextState.initState()`. The `LayoutBuilder` triggers overflow detection on first build automatically.

- [x] T004 [US1] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, wrap the `build()` return value of `_AutoScrollTextState` in a `LayoutBuilder`. The `LayoutBuilder` builder receives `constraints` whose `constraints.maxWidth` is the actual available width — no hardcoded values needed.

- [x] T005 [US1] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, inside the `LayoutBuilder` builder, add a `TextPainter` with `maxLines: 1` and call `.layout(maxWidth: constraints.maxWidth)`. Read `textPainter.didExceedMaxLines` — this is Flutter's built-in overflow flag and is `true` only when the text genuinely exceeds the available width.

- [x] T006 [US1] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, add a new private method `_applyScrollState(bool overflows, double textWidth, double containerWidth)` to `_AutoScrollTextState`. For the US1 case (no overflow): stop and reset `_animationController`, jump `_scrollController` to position 0, set `_needsScroll = false`. Add an early-return guard at the top: if `_needsScroll == overflows && _containerWidth == containerWidth`, return immediately (idempotent).

- [x] T007 [US1] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, inside the `LayoutBuilder` builder (after T005), add `WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _applyScrollState(overflows, fullTextWidth, constraints.maxWidth); })` so that `_applyScrollState` is called once after each layout pass.

**Checkpoint**: Open the app with a short task name. The header title is static, centered, fully visible, no animation. Both the editor and expanded view behave identically (because expanded view now uses the same class via import).

---

## Phase 3: User Story 2 — Long Task Name Triggers Marquee Animation (Priority: P2)

**Goal**: When the task name overflows the available header width, start a left-to-right
marquee animation after a 2-second delay. The animation scrolls to reveal the full title,
pauses, resets, and loops.

**Independent Test**: Open a note with a long task name (e.g., "My Very Long Task Name That
Definitely Overflows"). Verify: animation starts ~2s after open, text scrolls to reveal the
full name, pauses, resets, repeats. Text stays clipped at the container edge — no button overlap.

### Implementation for User Story 2

- [x] T008 [US2] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, extend `_applyScrollState` for the overflow case: when `overflows == true`, perform a second `TextPainter.layout()` call **without** `maxWidth` to obtain the unconstrained text width (`fullTextWidth`). Compute `scrollDistance = fullTextWidth - containerWidth`. Set `_animationController.duration = Duration(milliseconds: (scrollDistance * 30).toInt())`. Set `_needsScroll = true`.

- [x] T009 [US2] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, inside the overflow branch of `_applyScrollState`, add `Future.delayed(const Duration(seconds: 2), () { if (mounted && _needsScroll) _animationController.forward(from: 0); })` to start the animation after the 2-second initial delay. Pass `fullTextWidth` from the `LayoutBuilder` builder into `_applyScrollState` (this also satisfies the measurement needed for T008).

**Checkpoint**: Open the app with a long task name. The title is clipped at the container edge (no button overlap), and after 2 seconds the marquee animation begins, scrolling the full name into view and looping. Both screens behave identically.

---

## Phase 4: User Story 3 — No Animation Regression on Screen Re-entry (Priority: P3)

**Goal**: When the user navigates away and back (editor ↔ expanded view), the animation
state is correctly re-initialised. Short names remain static; long names resume the marquee.

**Independent Test**: Open expanded view with a long name → open editor → return to expanded
view. Verify the marquee resumes. Then edit the name to be short → return → verify it is static.

### Implementation for User Story 3

- [x] T010 [US3] In `lib/widgets/lyric_notes/lyric_notes_editor_screen.dart`, remove the `didUpdateWidget` override from `_AutoScrollTextState`. The `LayoutBuilder` re-runs its builder on every rebuild (including when the parent widget passes a new `taskTitle`), so `_applyScrollState` is automatically called via the postFrameCallback whenever the text changes. No manual `didUpdateWidget` is needed.

**Checkpoint**: Edit the task name in the editor to be long → return to expanded view → marquee starts. Edit it to be short → return → title is static. The animation state is always correct after re-entry.

---

## Phase 5: Polish & Cross-Cutting Concerns

**Purpose**: Visual verification and cleanup.

- [ ] T011 Visually verify on a 375 pt device (or simulator): short name is static, long name animates, no button overlap in both editor and expanded view headers.

- [ ] T012 [P] Visually verify on a 390 pt device (or simulator): same checks as T011.

- [ ] T013 [P] Visually verify on a 430 pt device (or simulator): same checks as T011.

- [ ] T014 [P] Verify the edge case: a task name that is exactly at the available-width boundary — confirm `didExceedMaxLines` returns `false` and no animation plays.

- [ ] T015 Verify the empty task name case: header area shows no title and no animation is triggered, no crash.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Foundational (Phase 1)**: No dependencies — start immediately
- **US1 (Phase 2)**: Depends on Phase 1 (T001). T002 may start in parallel with T001 since it touches a different section of the same overall feature, but T003–T007 must follow T002 in sequence within the same file.
- **US2 (Phase 3)**: Depends on Phase 2 complete (T007 must be in place before T008–T009 extend `_applyScrollState`)
- **US3 (Phase 4)**: Depends on Phase 3 complete (T010 removes `didUpdateWidget` — safe only after the `LayoutBuilder` is the authoritative rebuild trigger)
- **Polish (Phase 5)**: Depends on Phase 4 complete

### Within Each Phase

- T002 → T003 → T004 → T005 → T006 → T007 (sequential — all edit `_AutoScrollTextState` in one file)
- T008 → T009 (sequential — both extend `_applyScrollState`)
- T011, T012, T013, T014 (parallel — independent device checks)

### Parallel Opportunities

- T001 (expanded view) can run in parallel with T002 (editor screen — different file)
- T011, T012, T013, T014 (Polish phase) can all run in parallel

---

## Parallel Example: US1 Phase

```
# T001 and T002 can start at the same time (different files):
Task A: Delete duplicate AutoScrollText from lyric_notes_expanded_view.dart   [T001]
Task B: Remove _checkIfNeedsScroll from lyric_notes_editor_screen.dart        [T002]

# Then sequential within the editor file:
T003 → T004 → T005 → T006 → T007
```

---

## Implementation Strategy

### MVP First (User Story 1 — static display)

1. Complete Phase 1 (T001) + US1 Phase (T002–T007) in parallel where possible
2. **STOP and validate**: short task name is static, no animation, no overlap
3. This already fixes the most visible bug (animation incorrectly fires for all names)

### Incremental Delivery

1. T001 + T002–T007 → US1 complete → static display correct ✓
2. T008–T009 → US2 complete → marquee fires only on overflow ✓
3. T010 → US3 complete → re-entry stable ✓
4. T011–T015 → Polish complete → verified on all device sizes ✓

---

## Notes

- [P] tasks = different files or no unresolved dependencies — safe to run concurrently
- Every task includes an exact file path
- `_applyScrollState` is built incrementally: T006 adds the skeleton (US1 no-overflow case), T008–T009 add the overflow case (US2)
- The two `TextPainter.layout()` calls per rebuild (constrained + unconstrained) happen only when the `LayoutBuilder` re-runs — not on every animation frame — so performance impact is negligible
- Commit after T001, after T007 (US1 checkpoint), after T009 (US2 checkpoint), after T010 (US3 checkpoint)
