import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:fitpulse/data/db/app_database.dart';
import 'package:fitpulse/data/repositories/workout_repository.dart';
import 'package:fitpulse/domain/models.dart';
import 'package:fitpulse/domain/routine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('editing the routine', () {
    late AppDatabase db;
    late WorkoutRepository repo;

    setUp(() {
      db = AppDatabase.withExecutor(NativeDatabase.memory());
      repo = WorkoutRepository(db);
    });
    tearDown(() => db.close());

    Future<List<Exercise>> day(int id) => repo.watchExercises(id).first;
    Future<List<SetLog>> setsOf(int session, int exercise) async =>
        (await db.logsForSession(session))
            .where((SetLog l) => l.exerciseId == exercise)
            .toList();

    test('a new install has the 7-day cycle', () async {
      final List<TrainingDay> days = await repo.watchTrainingDays().first;
      expect(days.map((TrainingDay d) => d.titleEn), <String>[
        'Chest & Triceps',
        'Back & Biceps',
        'Shoulders & Legs',
        'Rest Day',
        'Upper',
        'Arms',
        'Rest Day',
      ]);
      expect(await day(5), hasLength(5));
      expect(await day(6), hasLength(4));
      expect(await day(4), isEmpty);
    });

    test('renaming keeps the id, the history and an unchanged set range',
        () async {
      final Exercise flyes = (await day(1))[2];
      final int session = await repo.startOrResume(1);
      final SetLog first = (await setsOf(session, flyes.id)).first;
      await repo.updateSet(first.id, weightKg: 20, reps: 12, completed: true);
      await repo.finishSession(session);

      await repo.updateExercise(
        flyes.id,
        ExerciseDraft(
          nameEn: '  Pec Deck ',
          sets: flyes.defaultSets,
          restSeconds: 60,
        ),
      );

      final Exercise renamed = (await day(1))[2];
      expect(renamed.id, flyes.id);
      expect(renamed.nameEn, 'Pec Deck');
      expect(renamed.hasArabicName, isFalse);
      expect(renamed.restSeconds, 60);
      expect(renamed.targetLabel, '2-3 sets');
      expect(await repo.progressSeries(flyes.id), hasLength(1));
    });

    test('an exercise added mid-workout joins it with its sets', () async {
      final int session = await repo.startOrResume(1);
      final int id = await repo.addExercise(
        1,
        const ExerciseDraft(nameEn: 'Push-ups', sets: 4),
      );
      expect((await day(1)).last.id, id);
      expect((await day(1)).last.targetLabel, '4 sets');
      expect(await setsOf(session, id), hasLength(4));
    });

    test('editing another day leaves the workout in progress alone', () async {
      final int session = await repo.startOrResume(1);
      final int before = (await db.logsForSession(session)).length;
      await repo.addExercise(2, const ExerciseDraft(nameEn: 'Shrugs'));
      expect(await db.logsForSession(session), hasLength(before));
    });

    test('removing mid-workout keeps logged sets and drops blank ones',
        () async {
      final Exercise press = (await day(1)).first;
      final int session = await repo.startOrResume(1);
      final SetLog first = (await setsOf(session, press.id)).first;
      // Typed but not ticked: still the user's data.
      await repo.updateSet(first.id, weightKg: 50);

      await repo.removeExercise(press.id);

      expect((await day(1)).any((Exercise e) => e.id == press.id), isFalse);
      expect((await setsOf(session, press.id)).single.id, first.id);
      expect(
        (await repo.watchAllExercises().first)
            .any((Exercise e) => e.id == press.id),
        isTrue,
      );
    });

    test('lowering the set count only takes blank sets', () async {
      final Exercise press = (await day(1)).first;
      final int session = await repo.startOrResume(1);
      final List<SetLog> sets = await setsOf(session, press.id);
      await repo.updateSet(sets[0].id, weightKg: 50, reps: 8, completed: true);
      await repo.updateSet(sets[2].id, weightKg: 45, reps: 8, completed: true);

      await repo.updateExercise(
        press.id,
        ExerciseDraft(nameEn: press.nameEn, sets: 1),
      );
      expect(
        (await setsOf(session, press.id)).map((SetLog l) => l.id),
        <int>[sets[0].id, sets[2].id],
      );

      await repo.updateExercise(
        press.id,
        ExerciseDraft(nameEn: press.nameEn, sets: 5),
      );
      expect(await setsOf(session, press.id), hasLength(5));
    });

    test('replacing starts a new history in the same place', () async {
      final Exercise old = (await day(1))[1];
      final int id = await repo.replaceExercise(
        old.id,
        const ExerciseDraft(nameEn: 'Dips'),
      );
      final List<Exercise> now = await day(1);
      expect(now[1].id, id);
      expect(id, isNot(old.id));
      expect(now, hasLength(5));
    });

    test('a removed exercise can be brought back at the end', () async {
      final Exercise first = (await day(1)).first;
      await repo.removeExercise(first.id);
      await repo.restoreExercise(first.id);
      expect((await day(1)).last.id, first.id);
      expect(await day(1), hasLength(5));
    });

    test('reordering is saved', () async {
      final List<int> ids =
          (await day(1)).map((Exercise e) => e.id).toList().reversed.toList();
      await repo.reorderExercises(ids);
      expect((await day(1)).map((Exercise e) => e.id), ids);
    });

    test('charts keep a removed exercise only if it was trained', () async {
      final List<Exercise> list = await day(1);
      final int session = await repo.startOrResume(1);
      final SetLog set = (await setsOf(session, list[0].id)).first;
      await repo.updateSet(set.id, weightKg: 50, reps: 8, completed: true);
      await repo.removeExercise(list[0].id);
      await repo.removeExercise(list[1].id);

      final Iterable<int> charted =
          (await repo.watchChartExercises().first).map((Exercise e) => e.id);
      expect(charted, contains(list[0].id));
      expect(charted, isNot(contains(list[1].id)));
    });

    test('reset restores the built-in days and exercises', () async {
      await repo.renameDay(5, nameEn: 'Push');
      await repo.removeExercise((await day(1)).first.id);
      await repo.resetEverything();
      expect((await repo.watchTrainingDays().first)[4].titleEn, 'Upper');
      expect(await day(1), hasLength(5));
    });
  });

  test('upgrading from v3 keeps every session, set and exercise id', () async {
    final Directory dir = await Directory.systemTemp.createTemp('fitpulse');
    final File file = File('${dir.path}/db.sqlite');
    AppDatabase db = AppDatabase.withExecutor(NativeDatabase(file));
    final int session = await WorkoutRepository(db).startOrResume(3);
    // Back to how v3 left the file.
    await db.customStatement('DELETE FROM exercises WHERE day_index > 4');
    await db.customStatement('DROP TABLE training_days');
    await db.customStatement('PRAGMA user_version = 3');
    final List<SetLog> logs = await db.logsForSession(session);
    final List<Exercise> before = await db.watchAllExercises().first;
    await db.close();

    db = AppDatabase.withExecutor(NativeDatabase(file));
    expect(await db.logsForSession(session), logs);
    expect((await db.sessionById(session))!.dayIndex, 3);
    final List<Exercise> after = await db.watchAllExercises().first;
    expect(after.take(before.length), before);
    expect(after, hasLength(25));
    expect(await db.watchTrainingDays().first, kDefaultDays);
    await db.close();
    await dir.delete(recursive: true);
  });

  group('the suggested day', () {
    SessionSummary done(int day, DateTime at) => SessionSummary(
          id: 1,
          dayIndex: day,
          startedAt: at,
          finishedAt: at.add(const Duration(hours: 1)),
          volumeKg: 0,
          completedSets: 1,
        );
    int suggest(int lastDay, int daysAgo) => suggestedDayIndex(
          today: DateTime(2026, 12, 20 + daysAgo),
          finished: <SessionSummary>[
            done(1, DateTime(2026, 12, 1)),
            done(lastDay, DateTime(2026, 12, 20, 22)),
          ],
          days: kDefaultDays,
        );

    test('starts at day 1 with no history', () {
      expect(
        suggestedDayIndex(
          today: DateTime(2026, 12, 20),
          finished: const <SessionSummary>[],
          days: kDefaultDays,
        ),
        1,
      );
    });

    test('moves on to the next training day', () {
      expect(suggest(1, 1), 2);
      expect(suggest(2, 1), 3);
      expect(suggest(5, 1), 6);
    });

    test('offers the rest day, then moves past it', () {
      expect(suggest(3, 1), 4);
      expect(suggest(3, 2), 5);
      expect(suggest(6, 1), 7);
      expect(suggest(6, 2), 1);
    });

    test('is never stuck on rest after a long break', () {
      expect(suggest(3, 9), 5);
      expect(suggest(6, 9), 1);
    });
  });
}
