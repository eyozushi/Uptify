# Feature Specification: Fix Task Name Marquee Overflow

**Feature Branch**: `001-fix-marquee-overflow`
**Created**: 2026-03-20
**Status**: Draft
**Input**: User description: "Fix the task name display animation in lyric_notes_editor_screen.dart and lyric_notes_expanded_view.dart. Current behavior: Animation behaves incorrectly when task name is long. Desired behavior: Show the full task name as-is when it fits within the available width. Available width = screen width minus buttons and UI elements. Only trigger a left-to-right marquee animation when the text overflows. Text should not overlap with buttons or other UI elements."

---

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Short Task Name Displayed Statically (Priority: P1)

A user opens a note screen whose task name fits within the space between the back button and the edit button. The task name is shown in full with no animation.

**Why this priority**: This is the baseline — most task names are short. Showing them statically with no unnecessary animation is the expected behavior and the simplest test case.

**Independent Test**: Open the note screen with a short task name (e.g., "Piano"). Verify the title is fully visible, not moving, and does not overlap any button.

**Acceptance Scenarios**:

1. **Given** a task with a short name that fits within the available header width, **When** the note screen opens, **Then** the task name is displayed in full without scrolling or animation.
2. **Given** a task with a short name, **When** the screen is viewed, **Then** the task name does not overlap the back/close button (left) or the edit button (right).

---

### User Story 2 - Long Task Name Triggers Marquee Animation (Priority: P2)

A user opens a note screen whose task name is too long to fit in the available header space. The text scrolls to reveal the full title, pauses, resets, and repeats.

**Why this priority**: This is the core fix — the animation must activate only when there is actual overflow, providing a clean way to read long titles without consuming extra screen space.

**Independent Test**: Open the note screen with a long task name (e.g., "My Very Long Task Name That Definitely Overflows"). Verify the animation starts, scrolls the full text into view, pauses, then resets.

**Acceptance Scenarios**:

1. **Given** a task with a name that overflows the available header width, **When** the note screen opens, **Then** the task name begins a marquee scroll animation after a short delay.
2. **Given** the marquee animation is running, **When** the text reaches the end of the overflow, **Then** the animation pauses, resets to the start position, and repeats.
3. **Given** a long task name is scrolling, **When** the screen is viewed, **Then** the text is clipped at the container boundary and does not visually overlap or extend behind any button.

---

### User Story 3 - No Animation Regression on Screen Re-entry (Priority: P3)

A user navigates away from the note screen and returns. The animation state is correct on re-entry: short names remain static, long names resume their marquee.

**Why this priority**: Ensures the fix is stable across navigation and widget lifecycle events, not just on first load.

**Independent Test**: Open the screen with a long task name, navigate to the editor, return to the expanded view, and verify the marquee resumes correctly.

**Acceptance Scenarios**:

1. **Given** the expanded view is reopened after visiting the editor, **When** the screen renders, **Then** overflow detection reruns and the animation state is correctly initialized.
2. **Given** the task name has changed length while in the editor, **When** the expanded view reappears, **Then** the animation adapts — static if now short, scrolling if still long.

---

### Edge Cases

- What happens when the task name is exactly at the boundary width?
  → The text must not animate; it is treated as fitting and shown statically.
- What happens when the available width is very small (narrow device or oversized buttons)?
  → Available width is computed dynamically from actual layout, so overflow detection remains correct regardless of device size.
- What happens if the task name is empty?
  → The header shows no title and no animation is triggered.
- What happens when the device is rotated or the layout changes?
  → Available width is recomputed on layout change; animation state updates accordingly.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The header title area MUST measure available width as the actual space between the back/close button and the edit/action button — not a hardcoded value.
- **FR-002**: The system MUST display the task name without animation when the full text fits within the available width.
- **FR-003**: The system MUST start a marquee (horizontal scroll) animation when the task name text width exceeds the available header width.
- **FR-004**: The marquee animation MUST scroll the text to reveal the full content, then pause, reset to the start, and repeat.
- **FR-005**: The title text MUST be visually clipped at the container boundary and MUST NOT overlap or extend behind adjacent buttons.
- **FR-006**: Overflow detection MUST re-run whenever the task name or the available width changes (widget rebuild or device rotation).
- **FR-007**: The same overflow-detection and animation behavior MUST be applied consistently in both the editor header and the expanded-view header.
- **FR-008**: A perceptible but brief delay MUST occur before the marquee animation begins, allowing the user to read the start of the title.

### Key Entities

- **Header Title Area**: The horizontal region in the screen header reserved for the task name, bounded on the left by the back/close button and on the right by the edit/action button.
- **Task Name**: A user-defined string of arbitrary length representing the name of the current task.
- **Marquee Animation**: A looping horizontal scroll effect applied only when the task name text exceeds the available header title area width.

---

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A task name that fits the available width is displayed with zero animation — confirmed by visual inspection on short-name and boundary-width cases.
- **SC-002**: A task name that overflows triggers a marquee animation that begins within 2 seconds of the screen rendering.
- **SC-003**: At no screen width does the task name text visually overlap any button in the header — verifiable on small (375 pt), medium (390 pt), and large (430 pt) device widths.
- **SC-004**: The animation behavior is identical between the editor header and the expanded-view header — same delay, same scroll direction, same reset behavior.
- **SC-005**: The header layout is stable with no visible jank when the task name transitions between overflow and non-overflow states (e.g., after editing).
