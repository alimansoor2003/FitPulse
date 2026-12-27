import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/aurora_background.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/neon_button.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/workout_repository.dart';
import '../../domain/routine.dart';
import '../../state/providers.dart';
import 'routine_sheets.dart';

/// Opens the editor for one training day.
Future<void> openRoutineEditor(BuildContext context, int dayIndex) {
  // Commits a weight or reps still being typed before anything changes.
  FocusManager.instance.primaryFocus?.unfocus();
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RoutineEditScreen(dayIndex: dayIndex),
    ),
  );
}

/// Changes one training day: its name and its exercises. Every change is
/// saved as it is made.
class RoutineEditScreen extends ConsumerStatefulWidget {
  const RoutineEditScreen({super.key, required this.dayIndex});

  final int dayIndex;

  @override
  ConsumerState<RoutineEditScreen> createState() => _RoutineEditScreenState();
}

class _RoutineEditScreenState extends ConsumerState<RoutineEditScreen> {
  /// The order just dropped, shown until the database confirms it so the row
  /// does not jump back for a frame.
  List<int>? _pendingOrder;

  WorkoutRepository get _repo => ref.read(repositoryProvider);

  Future<void> _add() async {
    final ExerciseSheetResult? result = await showExerciseSheet(context);
    if (result is! SaveExercise) return;
    await _repo.addExercise(widget.dayIndex, result.draft);
  }

  Future<void> _edit(Exercise exercise) async {
    final ExerciseSheetResult? result = await showExerciseSheet(
      context,
      exercise: exercise,
      title: 'Edit exercise',
      subtitle: 'Its history stays with it. For a different exercise, '
          'use Replace.',
    );
    switch (result) {
      case SaveExercise(:final ExerciseDraft draft):
        await _repo.updateExercise(exercise.id, draft);
      case RemoveExercise():
        await _repo.removeExercise(exercise.id);
        HapticFeedback.mediumImpact();
      case ReplaceExercise():
        if (!mounted) return;
        final ExerciseSheetResult? next = await showExerciseSheet(
          context,
          title: 'Replace exercise',
          subtitle: 'Takes the place of ${exercise.nameEn} and starts a new '
              'history.',
        );
        if (next is SaveExercise) {
          await _repo.replaceExercise(exercise.id, next.draft);
        }
      case null:
        break;
    }
  }

  Future<void> _renameDay(TrainingDay day) async {
    final ({String nameEn, String nameAr})? names =
        await showDayNameSheet(context, day);
    if (names == null) return;
    await _repo.renameDay(day.id, nameEn: names.nameEn, nameAr: names.nameAr);
  }

  Future<void> _reorder(List<Exercise> shown, int from, int to) async {
    HapticFeedback.selectionClick();
    final List<int> ids = shown.map((Exercise e) => e.id).toList();
    final int moved = ids.removeAt(from);
    ids.insert(to > from ? to - 1 : to, moved);
    setState(() => _pendingOrder = ids);
    await _repo.reorderExercises(ids);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      exercisesProvider(widget.dayIndex),
      (_, __) => _pendingOrder = null,
    );
    final TrainingDay day = ref.watch(trainingDayProvider(widget.dayIndex));
    final List<Exercise>? loaded =
        ref.watch(exercisesProvider(widget.dayIndex)).valueOrNull;
    final List<Exercise> exercises = <Exercise>[...?loaded];
    final List<int>? pending = _pendingOrder;
    if (pending != null) {
      exercises.sort((Exercise a, Exercise b) =>
          pending.indexOf(a.id).compareTo(pending.indexOf(b.id)));
    }
    final List<Exercise> removed =
        (ref.watch(allExercisesProvider).valueOrNull ?? const <Exercise>[])
            .where((Exercise e) => e.archived && e.dayIndex == widget.dayIndex)
            .toList();

    return Scaffold(
      // Only the sheets have text fields, and they lift themselves.
      resizeToAvoidBottomInset: false,
      body: AuroraBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('Editing Day ${day.id}', style: AppText.caption),
                          const SizedBox(height: 2),
                          Text(
                            day.titleEn,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: sora(19, 700, letterSpacing: -0.3),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    GlassIconButton(
                      icon: Icons.edit_rounded,
                      tooltip: 'Rename day',
                      onTap: () => _renameDay(day),
                    ),
                    const SizedBox(width: 8),
                    GlassIconButton(
                      icon: Icons.check_rounded,
                      tooltip: 'Done',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ReorderableListView(
                  buildDefaultDragHandles: false,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    6,
                    20,
                    24 + MediaQuery.paddingOf(context).bottom,
                  ),
                  onReorder: (int from, int to) =>
                      _reorder(exercises, from, to),
                  footer: _Footer(
                    empty: loaded != null && loaded.isEmpty,
                    removed: removed,
                    onAdd: _add,
                    onRestore: (Exercise e) => _repo.restoreExercise(e.id),
                  ),
                  children: <Widget>[
                    for (int i = 0; i < exercises.length; i++)
                      _ExerciseRow(
                        key: ValueKey<int>(exercises[i].id),
                        index: i,
                        exercise: exercises[i],
                        onTap: () => _edit(exercises[i]),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({
    super.key,
    required this.index,
    required this.exercise,
    required this.onTap,
  });

  final int index;
  final Exercise exercise;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: <Widget>[
          ReorderableDragStartListener(
            index: index,
            child: const Padding(
              padding: EdgeInsets.fromLTRB(0, 14, 10, 14),
              child: Icon(
                Icons.drag_indicator_rounded,
                size: 22,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: GlassCard(
              onTap: onTap,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(exercise.nameEn, style: sora(14, 600)),
                        const SizedBox(height: 3),
                        Text(
                          '${exercise.targetLabel} - '
                          '${exercise.restSeconds} s rest',
                          style: AppText.caption,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Icon(
                    Icons.edit_rounded,
                    size: 18,
                    color: AppColors.neonCyan,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.empty,
    required this.removed,
    required this.onAdd,
    required this.onRestore,
  });

  final bool empty;
  final List<Exercise> removed;
  final VoidCallback onAdd;
  final ValueChanged<Exercise> onRestore;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (empty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text('No exercises on this day yet.', style: AppText.body),
          ),
        const SizedBox(height: 4),
        NeonButton(
          label: 'ADD EXERCISE',
          icon: Icons.add_rounded,
          height: 48,
          onPressed: onAdd,
        ),
        if (removed.isNotEmpty) ...<Widget>[
          const SizedBox(height: 26),
          Text('Removed', style: AppText.section),
          const SizedBox(height: 4),
          Text('Past workouts still show these.', style: AppText.caption),
          const SizedBox(height: 6),
          for (final Exercise e in removed)
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    e.nameEn,
                    style: sora(13, 500, color: AppColors.textSecondary),
                  ),
                ),
                TextButton(
                  onPressed: () => onRestore(e),
                  child: Text(
                    'Bring back',
                    style: sora(12, 600, color: AppColors.neonCyan),
                  ),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
