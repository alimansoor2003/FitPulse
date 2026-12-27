import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/app_database.dart';
import '../data/repositories/workout_repository.dart';
import '../domain/models.dart';
import '../domain/routine.dart';
import 'current_day.dart';
import 'settings_controller.dart';

/// Single database instance for the app lifetime.
final Provider<AppDatabase> databaseProvider = Provider<AppDatabase>((ref) {
  final AppDatabase db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final Provider<WorkoutRepository> repositoryProvider =
    Provider<WorkoutRepository>(
  (ref) => WorkoutRepository(ref.watch(databaseProvider)),
);

/// The training cycle, in order.
final StreamProvider<List<TrainingDay>> trainingDaysProvider =
    StreamProvider<List<TrainingDay>>(
  (ref) => ref.watch(repositoryProvider).watchTrainingDays(),
);

/// One day of the cycle. Falls back to the built-in names for the moment
/// before the database answers, so titles never flash empty.
final trainingDayProvider = Provider.family<TrainingDay, int>((ref, int id) {
  final List<TrainingDay> days =
      ref.watch(trainingDaysProvider).valueOrNull ?? kDefaultDays;
  return days.firstWhere(
    (TrainingDay d) => d.id == id,
    orElse: () => kDefaultDays.last,
  );
});

/// The day Today puts forward: the workout in progress, otherwise the next
/// one in the cycle.
final Provider<int> focusDayProvider = Provider<int>((ref) {
  final WorkoutSession? open = ref.watch(activeSessionProvider).valueOrNull;
  if (open != null) return open.dayIndex;
  return suggestedDayIndex(
    today: ref.watch(currentDayProvider),
    finished: ref.watch(finishedSessionsProvider),
    days: ref.watch(trainingDaysProvider).valueOrNull ?? kDefaultDays,
  );
});

/// "5 exercises" for a training day, "Recover - no training" for a rest day.
final daySubtitleProvider = Provider.family<String, int>((ref, int id) {
  if (ref.watch(trainingDayProvider(id)).isRest) return 'Recover - no training';
  final List<Exercise>? list = ref.watch(exercisesProvider(id)).valueOrNull;
  if (list == null) return '';
  return '${list.length} ${list.length == 1 ? 'exercise' : 'exercises'}';
});

/// Exercises for one training day.
final exercisesProvider = StreamProvider.family<List<Exercise>, int>(
  (ref, int dayIndex) => ref.watch(repositoryProvider).watchExercises(dayIndex),
);

/// The single open (unfinished) session, if any.
final StreamProvider<WorkoutSession?> activeSessionProvider =
    StreamProvider<WorkoutSession?>(
  (ref) => ref.watch(repositoryProvider).watchActiveSession(),
);

/// Every set logged inside one session.
final sessionLogsProvider = StreamProvider.family<List<SetLog>, int>(
  (ref, int sessionId) => ref.watch(repositoryProvider).watchLogs(sessionId),
);

/// A single session by id - used by the workout and history detail screens.
final sessionByIdProvider = FutureProvider.family<WorkoutSession?, int>(
  (ref, int id) => ref.watch(repositoryProvider).sessionById(id),
);

final StreamProvider<List<SessionSummary>> sessionSummariesProvider =
    StreamProvider<List<SessionSummary>>(
  (ref) => ref.watch(repositoryProvider).watchSessionSummaries(),
);

/// Only sessions that were actually finished - used by the history screen.
final Provider<List<SessionSummary>> finishedSessionsProvider =
    Provider<List<SessionSummary>>((ref) {
  final AsyncValue<List<SessionSummary>> async =
      ref.watch(sessionSummariesProvider);
  return async.maybeWhen(
    data: (List<SessionSummary> list) =>
        list.where((SessionSummary s) => !s.isActive).toList(),
    orElse: () => const <SessionSummary>[],
  );
});

final Provider<DashboardStats> dashboardStatsProvider =
    Provider<DashboardStats>((ref) {
  final List<SessionSummary> finished = ref.watch(finishedSessionsProvider);
  final int goal = ref.watch(settingsProvider).weeklyGoal;
  return ref.watch(repositoryProvider).statsFrom(finished, weeklyGoal: goal);
});

final Provider<List<WeeklyLoad>> weeklyLoadProvider =
    Provider<List<WeeklyLoad>>((ref) {
  final List<SessionSummary> finished = ref.watch(finishedSessionsProvider);
  return ref.watch(repositoryProvider).weeklyLoads(finished);
});

/// Key for the ghost-value lookup: an exercise inside a specific session.
typedef GhostKey = ({int exerciseId, int sessionId});

/// Previous session's numbers for an exercise, shown as placeholder hints.
final ghostSetsProvider = FutureProvider.family<List<GhostSet>, GhostKey>(
  (ref, GhostKey key) => ref
      .watch(repositoryProvider)
      .ghostSets(key.exerciseId, key.sessionId),
);

final progressSeriesProvider = FutureProvider.family<List<ProgressPoint>, int>(
  (ref, int exerciseId) =>
      ref.watch(repositoryProvider).progressSeries(exerciseId),
);

/// Every exercise, including removed ones, for showing logged sets.
final StreamProvider<List<Exercise>> allExercisesProvider =
    StreamProvider<List<Exercise>>(
  (ref) => ref.watch(repositoryProvider).watchAllExercises(),
);

/// Exercises offered on the progress chart.
final StreamProvider<List<Exercise>> chartExercisesProvider =
    StreamProvider<List<Exercise>>(
  (ref) => ref.watch(repositoryProvider).watchChartExercises(),
);

/// One-second ticker driving the live session duration readout.
final StreamProvider<DateTime> clockProvider = StreamProvider<DateTime>(
  (ref) => Stream<DateTime>.periodic(
    const Duration(seconds: 1),
    (_) => DateTime.now(),
  ),
);

/// Selected bottom-navigation tab, so any screen can jump to another one.
final StateProvider<int> shellTabProvider = StateProvider<int>((ref) => 0);
