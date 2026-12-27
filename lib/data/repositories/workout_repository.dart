import 'package:drift/drift.dart' show Value;

import '../../core/utils/formatters.dart';
import '../../domain/models.dart';
import '../../domain/routine.dart';
import '../db/app_database.dart';

/// Application-facing API over the Drift database. Screens and providers talk
/// to this class only - never to raw tables.
class WorkoutRepository {
  WorkoutRepository(this.db);

  final AppDatabase db;

  // --------------------------------------------------------------- routine

  Stream<List<Exercise>> watchExercises(int dayIndex) =>
      db.watchExercises(dayIndex);

  Stream<List<Exercise>> watchAllExercises() => db.watchAllExercises();

  Stream<List<Exercise>> watchChartExercises() => db.watchChartExercises();

  Stream<List<TrainingDay>> watchTrainingDays() => db.watchTrainingDays();

  // A blank Arabic name is stored as the English one, which the UI reads as
  // "none" (see `hasArabicName`).
  static String _arabicOr(String nameEn, String nameAr) =>
      nameAr.trim().isEmpty ? nameEn.trim() : nameAr.trim();

  Future<void> renameDay(int id, {required String nameEn, String nameAr = ''}) =>
      db.writeTrainingDay(
        id,
        TrainingDaysCompanion(
          titleEn: Value<String>(nameEn.trim()),
          titleAr: Value<String>(_arabicOr(nameEn, nameAr)),
        ),
      );

  /// Adds an exercise at the end of [dayIndex], and to that day's workout if
  /// one is in progress.
  Future<int> addExercise(int dayIndex, ExerciseDraft draft) =>
      db.transaction(() async {
        final int id = await _insertDraft(
          dayIndex,
          draft,
          await _nextOrderIndex(dayIndex),
        );
        await _fillOpenSession(dayIndex);
        return id;
      });

  /// Edits an exercise in place, so it keeps its history.
  Future<void> updateExercise(int id, ExerciseDraft draft) =>
      db.transaction(() async {
        final Exercise old = await db.exerciseById(id);
        final bool setsChanged = old.defaultSets != draft.sets;
        await db.writeExercise(
          id,
          ExercisesCompanion(
            nameEn: Value<String>(draft.nameEn.trim()),
            nameAr: Value<String>(_arabicOr(draft.nameEn, draft.nameAr)),
            defaultSets: Value<int>(draft.sets),
            restSeconds: Value<int>(draft.restSeconds),
            // Keeps a seeded range such as "2-3 sets" until the count changes.
            targetLabel: setsChanged
                ? Value<String>(setsLabel(draft.sets))
                : const Value<String>.absent(),
          ),
        );
        if (setsChanged) await _resizeInOpenSession(old, draft.sets);
      });

  /// Puts a new exercise in the place of [id], which is removed. The new one
  /// starts with no history.
  Future<int> replaceExercise(int id, ExerciseDraft draft) =>
      db.transaction(() async {
        final Exercise old = await db.exerciseById(id);
        await removeExercise(id);
        final int newId = await _insertDraft(old.dayIndex, draft, old.orderIndex);
        await _fillOpenSession(old.dayIndex);
        return newId;
      });

  /// Hides an exercise from the routine. Everything logged with it stays.
  Future<void> removeExercise(int id) => db.transaction(() async {
        final Exercise old = await db.exerciseById(id);
        await db.writeExercise(
          id,
          const ExercisesCompanion(archived: Value<bool>(true)),
        );
        await _resizeInOpenSession(old, 0);
      });

  /// Brings a removed exercise back, at the end of its day.
  Future<void> restoreExercise(int id) => db.transaction(() async {
        final Exercise old = await db.exerciseById(id);
        await db.writeExercise(
          id,
          ExercisesCompanion(
            archived: const Value<bool>(false),
            orderIndex: Value<int>(await _nextOrderIndex(old.dayIndex)),
          ),
        );
        await _fillOpenSession(old.dayIndex);
      });

  /// Saves the order of a day's exercises, given their ids first to last.
  Future<void> reorderExercises(List<int> ids) => db.transaction(() async {
        for (int i = 0; i < ids.length; i++) {
          await db.writeExercise(
            ids[i],
            ExercisesCompanion(orderIndex: Value<int>(i + 1)),
          );
        }
      });

  Future<int> _insertDraft(int dayIndex, ExerciseDraft draft, int orderIndex) =>
      db.insertExercise(
        ExercisesCompanion.insert(
          dayIndex: dayIndex,
          nameEn: draft.nameEn.trim(),
          nameAr: _arabicOr(draft.nameEn, draft.nameAr),
          targetLabel: Value<String>(setsLabel(draft.sets)),
          defaultSets: Value<int>(draft.sets),
          restSeconds: Value<int>(draft.restSeconds),
          orderIndex: orderIndex,
        ),
      );

  Future<int> _nextOrderIndex(int dayIndex) async {
    final List<Exercise> current = await db.exercisesForDay(dayIndex);
    return current.isEmpty ? 1 : current.last.orderIndex + 1;
  }

  Future<void> _fillOpenSession(int dayIndex) async {
    final WorkoutSession? open = await db.activeSession();
    if (open == null || open.dayIndex != dayIndex) return;
    await ensurePrescribedSets(open.id, dayIndex);
  }

  /// Brings an exercise to [target] sets in the workout in progress, if it is
  /// part of it. Only blank sets are ever taken away.
  Future<void> _resizeInOpenSession(Exercise exercise, int target) async {
    final WorkoutSession? open = await db.activeSession();
    if (open == null || open.dayIndex != exercise.dayIndex) return;

    final List<SetLog> rows = (await db.logsForSession(open.id))
        .where((SetLog l) => l.exerciseId == exercise.id)
        .toList();
    int count = rows.length;
    for (; count < target; count++) {
      await addSet(open.id, exercise.id);
    }
    for (final SetLog row in rows.reversed) {
      if (count <= target) break;
      if (row.completed || row.weightKg > 0 || row.reps > 0) continue;
      await db.deleteSet(row.id);
      count--;
    }
  }

  // -------------------------------------------------------------- sessions

  Stream<WorkoutSession?> watchActiveSession() => db.watchActiveSession();

  Future<WorkoutSession?> activeSession() => db.activeSession();

  Future<WorkoutSession?> sessionById(int id) => db.sessionById(id);

  /// Resumes today's open session for [dayIndex] if there is one, otherwise
  /// creates a new session and pre-fills its prescribed set rows.
  Future<int> startOrResume(int dayIndex) async {
    final WorkoutSession? active = await db.activeSession();
    if (active != null && active.dayIndex == dayIndex) {
      await ensurePrescribedSets(active.id, dayIndex);
      return active.id;
    }
    if (active != null) {
      // Close the stale session before opening a different day.
      await db.finishSession(active.id);
    }
    final int id = await db.createSession(dayIndex);
    await ensurePrescribedSets(id, dayIndex);
    return id;
  }

  Future<void> finishSession(int id) => db.finishSession(id);

  Future<void> deleteSession(int id) => db.deleteSession(id);

  /// Creates the default set rows for any exercise in the day that has none.
  Future<void> ensurePrescribedSets(int sessionId, int dayIndex) async {
    final List<Exercise> exercises = await db.exercisesForDay(dayIndex);
    final List<SetLog> existing = await db.logsForSession(sessionId);

    for (final Exercise exercise in exercises) {
      final bool hasRows =
          existing.any((SetLog log) => log.exerciseId == exercise.id);
      if (hasRows) continue;
      for (int i = 1; i <= exercise.defaultSets; i++) {
        await db.insertSet(
          sessionId: sessionId,
          exerciseId: exercise.id,
          setIndex: i,
        );
      }
    }
  }

  // --------------------------------------------------------------- logging

  Stream<List<SetLog>> watchLogs(int sessionId) =>
      db.watchLogsForSession(sessionId);

  Future<void> updateSet(
    int id, {
    double? weightKg,
    int? reps,
    bool? completed,
  }) =>
      db.updateSet(id, weightKg: weightKg, reps: reps, completed: completed);

  Future<void> addSet(int sessionId, int exerciseId) async {
    final List<SetLog> logs = await db.logsForSession(sessionId);
    final Iterable<SetLog> forExercise =
        logs.where((SetLog l) => l.exerciseId == exerciseId);
    int next = 0;
    for (final SetLog log in forExercise) {
      if (log.setIndex > next) next = log.setIndex;
    }
    await db.insertSet(
      sessionId: sessionId,
      exerciseId: exerciseId,
      setIndex: next + 1,
    );
  }

  Future<void> deleteSet(int id) => db.deleteSet(id);

  // ------------------------------------------------- progressive overload

  /// Ghost values for [exerciseId]: what was lifted last time, per set slot.
  Future<List<GhostSet>> ghostSets(int exerciseId, int sessionId) async {
    final List<SetLog> previous = await db.previousLogs(exerciseId, sessionId);
    return previous
        .map((SetLog l) => GhostSet(weightKg: l.weightKg, reps: l.reps))
        .toList();
  }

  /// The suggested next target for a set slot: same reps at +[step] kg once
  /// the previous session's reps landed at or above [repFloor].
  GhostSet? suggestion(
    GhostSet? ghost, {
    double step = 2.5,
    int repFloor = 10,
  }) {
    if (ghost == null || ghost.weightKg <= 0 || ghost.reps <= 0) return null;
    if (ghost.reps >= repFloor) {
      return GhostSet(weightKg: ghost.weightKg + step, reps: ghost.reps);
    }
    return GhostSet(weightKg: ghost.weightKg, reps: ghost.reps + 1);
  }

  // -------------------------------------------------------------- analytics

  Stream<List<SessionSummary>> watchSessionSummaries() =>
      db.watchSessionSummaries();

  Future<List<ProgressPoint>> progressSeries(int exerciseId) =>
      db.progressSeries(exerciseId);

  Future<void> clearHistory() => db.clearHistory();

  Future<void> resetEverything() => db.resetEverything();

  /// Rolls session summaries up into the dashboard header numbers.
  DashboardStats statsFrom(List<SessionSummary> summaries, {int weeklyGoal = 3}) {
    if (summaries.isEmpty) {
      return DashboardStats.empty;
    }

    final DateTime weekStart = startOfWeek(DateTime.now());
    int sessionsThisWeek = 0;
    double volumeThisWeek = 0;
    double totalVolume = 0;
    int completedSets = 0;

    for (final SessionSummary s in summaries) {
      totalVolume += s.volumeKg;
      completedSets += s.completedSets;
      if (!s.startedAt.isBefore(weekStart)) {
        sessionsThisWeek++;
        volumeThisWeek += s.volumeKg;
      }
    }

    return DashboardStats(
      sessionsThisWeek: sessionsThisWeek,
      weeklyGoal: weeklyGoal,
      volumeThisWeekKg: volumeThisWeek,
      totalSessions: summaries.length,
      totalVolumeKg: totalVolume,
      streakWeeks: _streakWeeks(summaries),
      completedSets: completedSets,
      lastSession: summaries.first,
    );
  }

  /// Consecutive weeks (counting back from this week or last) that contain at
  /// least one session.
  int _streakWeeks(List<SessionSummary> summaries) {
    if (summaries.isEmpty) return 0;

    final Set<DateTime> weeks = summaries
        .map((SessionSummary s) => startOfWeek(s.startedAt))
        .toSet();

    DateTime cursor = startOfWeek(DateTime.now());
    if (!weeks.contains(cursor)) {
      cursor = cursor.subtract(const Duration(days: 7));
      if (!weeks.contains(cursor)) return 0;
    }

    int streak = 0;
    while (weeks.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 7));
    }
    return streak;
  }

  /// Sessions and volume per week for the last [weeks] weeks, oldest first.
  List<WeeklyLoad> weeklyLoads(List<SessionSummary> summaries,
      {int weeks = 8}) {
    final DateTime thisWeek = startOfWeek(DateTime.now());
    final List<WeeklyLoad> result = <WeeklyLoad>[];

    for (int i = weeks - 1; i >= 0; i--) {
      final DateTime start = thisWeek.subtract(Duration(days: 7 * i));
      final DateTime end = start.add(const Duration(days: 7));
      int count = 0;
      double volume = 0;
      for (final SessionSummary s in summaries) {
        if (!s.startedAt.isBefore(start) && s.startedAt.isBefore(end)) {
          count++;
          volume += s.volumeKg;
        }
      }
      result.add(
        WeeklyLoad(weekStart: start, sessions: count, volumeKg: volume),
      );
    }
    return result;
  }
}
