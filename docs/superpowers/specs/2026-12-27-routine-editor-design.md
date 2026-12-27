# Routine editor and 7-day cycle

**Why:** the app's exercises and days are fixed, so they do not match the routine Ali really trains.

## Agreed with Ali
- Logging stays clean: nothing is editable until the edit icon is tapped.
- In edit mode: rename, change sets and rest, add, replace, reorder and remove exercises.
- The cycle is Chest & Triceps, Back & Biceps, Shoulders & Legs, Rest, Upper, Arms, Rest, then repeat.
- Renaming keeps an exercise's history. Replacing starts a new one. Removing hides it, it can be
  brought back, and past workouts and charts keep it. Logged sets are never deleted.

## My calls (Ali can change them)
- Training days can be renamed; a renamed day shows its new name on old workouts too. Rest days are fixed.
- Upper and Arms start with exercises already used on the other days, as separate entries with their own history.
- Today suggests the day after the last finished workout. A rest day is suggested until the end of the
  day after that workout, then skipped. Any day can still be opened.
- The Arabic name is optional; without one the Arabic line is hidden.
- 1-10 sets, 15-600 s rest, names up to 80 characters.

## Approaches
1. **Days in a new database table (chosen):** additive migration v3 -> v4; day ids 1-4 keep their meaning, so history is untouched.
2. Day names in app settings: no migration, but the routine would be split across two stores.
3. Free-form days (add/delete/reorder days): not asked for.

## Not included
Adding or removing whole days, and sharing one history between the same exercise on two days.
