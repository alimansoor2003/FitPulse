# Routine Editor Implementation Plan

**Goal:** an edit mode for exercises and day names, on a 7-day cycle.
**Spec:** ../specs/2026-12-27-routine-editor-design.md
**Constraints:** additive migration only; never delete a set that holds data; text sheets use `KeyboardInset` and are built outside the modal builder.

- [x] **1. Data** (`tables.dart`, `app_database.dart`, `seed_data.dart`; `test/routine_test.dart`): `TrainingDays` table, schema 4, seeds for days 5-7, streams including archived exercises.
- [x] **2. Routine edits** (`workout_repository.dart`): add/update/replace/archive/restore/reorder and rename day, each syncing the open session.
- [x] **3. Suggested day** (`lib/domain/routine.dart`): `suggestedDayIndex`.
- [x] **4. Screens**: `lib/features/routine/routine_edit_screen.dart`, `routine_sheets.dart`; edit icons on Today and in the workout; day names from the database everywhere; removed exercises kept in history.
- [x] **5. Verify**: full suite, analyzer, migration against a copy of the phone backup.

## Review Focus (each has a test)
- Removing an exercise mid-workout after logging some sets: logged sets stay visible.
- Lowering the set count mid-workout: only blank sets go.
- Removing every exercise from a day: a prompt, not an endless spinner.
- Upgrading a phone that has data: every session and set survives.
- A long gap since the last workout: Today does not get stuck on a rest day.
