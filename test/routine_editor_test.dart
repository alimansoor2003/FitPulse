import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:fitpulse/data/db/app_database.dart';
import 'package:fitpulse/data/repositories/workout_repository.dart';
import 'package:fitpulse/domain/routine.dart';
import 'package:fitpulse/features/home/home_screen.dart';
import 'package:fitpulse/features/routine/routine_edit_screen.dart';
import 'package:fitpulse/features/workout/workout_screen.dart';
import 'package:fitpulse/state/providers.dart';
import 'package:fitpulse/state/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Drives the real screens over a real in-memory database.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late WorkoutRepository repo;

  Future<void> settle(WidgetTester tester) async {
    // Not pumpAndSettle: the workout screen ticks every second.
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{'onboarded': true});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
        ],
        child: RepaintBoundary(
          key: const ValueKey<String>('shot'),
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(body: screen),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// Unmounts and lets Drift's stream-closing timers run out.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  }

  /// Saves what is on screen when SHOTS names a folder, for a look by eye.
  Future<void> shot(WidgetTester tester, String name) async {
    final String? dir = Platform.environment['SHOTS'];
    if (dir == null) return;
    final RenderRepaintBoundary boundary = tester.renderObject(
      find.byKey(const ValueKey<String>('shot')),
    );
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder, warnIfMissed: false);
    await settle(tester);
  }

  setUpAll(() async {
    // The placeholder test font is far wider than the app's own, so widths
    // only mean something with the real ones.
    for (final String f in <String>['Sora', 'Cairo']) {
      final data = File('assets/fonts/$f.ttf').readAsBytesSync().buffer;
      await (FontLoader(f)..addFont(Future.value(data.asByteData()))).load();
    }
    if (Platform.environment['ICONS'] == null) return;
    final data = File(Platform.environment['ICONS']!).readAsBytesSync().buffer;
    await (FontLoader('MaterialIcons')..addFont(Future.value(data.asByteData())))
        .load();
  });

  setUp(() {
    db = AppDatabase.withExecutor(NativeDatabase.memory());
    repo = WorkoutRepository(db);
  });

  testWidgets('add, edit, remove and bring back an exercise', (tester) async {
    await pumpScreen(tester, const RoutineEditScreen(dayIndex: 6));
    expect(find.text('Arms'), findsOneWidget);
    await shot(tester, 'editor');

    await tap(tester, find.text('ADD EXERCISE'));
    await shot(tester, 'add_sheet');
    await tester.enterText(find.byType(TextField).first, 'Preacher Curl');
    await tester.pump();
    await tap(tester, find.byTooltip('More sets'));
    await tap(tester, find.text('ADD EXERCISE').last);
    expect(find.text('Preacher Curl'), findsOneWidget);
    expect(find.text('4 sets - 90 s rest'), findsOneWidget);

    await tap(tester, find.text('Preacher Curl'));
    await shot(tester, 'edit_sheet');
    await tester.enterText(find.byType(TextField).first, 'EZ-Bar Curl');
    await tester.pump();
    await tap(tester, find.text('SAVE'));
    expect(find.text('EZ-Bar Curl'), findsOneWidget);
    expect(find.text('Preacher Curl'), findsNothing);

    await tap(tester, find.text('EZ-Bar Curl'));
    await tap(tester, find.text('Remove'));
    expect(find.text('Removed'), findsOneWidget);
    await tap(tester, find.text('Bring back'));
    expect(find.text('Removed'), findsNothing);
    expect(find.text('EZ-Bar Curl'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('a blank name cannot be saved', (tester) async {
    await pumpScreen(tester, const RoutineEditScreen(dayIndex: 6));
    await tap(tester, find.text('ADD EXERCISE'));
    await tester.enterText(find.byType(TextField).first, '   ');
    await tester.pump();
    await tap(tester, find.text('ADD EXERCISE').last);
    expect(find.text('Add exercise'), findsOneWidget);
    await close(tester);
  });

  testWidgets('replace and rename the day', (tester) async {
    await pumpScreen(tester, const RoutineEditScreen(dayIndex: 6));
    await tap(tester, find.text('Hammer Curls'));
    await tap(tester, find.text('Replace'));
    await tester.enterText(find.byType(TextField).first, 'Reverse Curl');
    await tester.pump();
    await tap(tester, find.text('ADD EXERCISE').last);
    final List<Exercise> now = await db.exercisesForDay(6);
    expect(now[2].nameEn, 'Reverse Curl');

    await tap(tester, find.byTooltip('Rename day'));
    await tester.enterText(find.byType(TextField).first, 'Arm Day');
    await tester.pump();
    await tap(tester, find.text('SAVE'));
    expect(find.text('Arm Day'), findsOneWidget);
    await close(tester);
  });

  testWidgets('dragging changes the order', (tester) async {
    await pumpScreen(tester, const RoutineEditScreen(dayIndex: 6));
    final List<Exercise> before = await db.exercisesForDay(6);
    final TestGesture drag = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_indicator_rounded).first),
    );
    await tester.pump(const Duration(milliseconds: 100));
    for (int i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, 11));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester);
    final List<Exercise> after = await db.exercisesForDay(6);
    expect(after.first.id, before[1].id);
    expect(after.map((Exercise e) => e.id).toSet(),
        before.map((Exercise e) => e.id).toSet());
    await close(tester);
  });

  testWidgets('Today only opens the editor after the edit icon',
      (tester) async {
    await pumpScreen(tester, const HomeScreen());
    final Finder upper = find.text('Upper');
    await tester.scrollUntilVisible(upper, 300,
        scrollable: find.byType(Scrollable).first);
    await settle(tester);
    expect(find.byIcon(Icons.play_circle_fill_rounded), findsWidgets);
    await shot(tester, 'today_normal');

    await tap(tester, find.text('Edit'));
    await shot(tester, 'today_edit');
    await tap(tester, upper);
    expect(find.byType(RoutineEditScreen), findsOneWidget);
    expect(await repo.activeSession(), isNull);

    await tap(tester, find.byTooltip('Done'));
    await tap(tester, find.text('Done'));
    await tap(tester, upper);
    expect(find.byType(WorkoutScreen), findsOneWidget);
    expect((await repo.activeSession())!.dayIndex, 5);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('a workout follows edits and keeps logged sets', (tester) async {
    final int session = await repo.startOrResume(6);
    await pumpScreen(tester, WorkoutScreen(sessionId: session, dayIndex: 6));
    await shot(tester, 'workout');
    final Exercise curl = (await db.exercisesForDay(6)).first;
    final SetLog set = (await db.logsForSession(session))
        .firstWhere((SetLog l) => l.exerciseId == curl.id);
    await repo.updateSet(set.id, weightKg: 30, reps: 10, completed: true);

    await tap(tester, find.byTooltip('Edit exercises'));
    await tap(tester, find.text(curl.nameEn).last);
    await tap(tester, find.text('Remove'));
    await tap(tester, find.byTooltip('Done'));

    expect(find.text(curl.nameEn), findsOneWidget);
    expect(find.text('1/1'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a day with no exercises offers to add one', (tester) async {
    for (final Exercise e in await db.exercisesForDay(6)) {
      await repo.removeExercise(e.id);
    }
    final int session = await repo.startOrResume(6);
    await pumpScreen(tester, WorkoutScreen(sessionId: session, dayIndex: 6));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tap(tester, find.text('Add exercises'));
    expect(find.byType(RoutineEditScreen), findsOneWidget);
    await close(tester);
  });

  testWidgets('long names and large text fit', (tester) async {
    final String long = List<String>.filled(16, 'Long').join(' ');
    await repo.addExercise(6, ExerciseDraft(nameEn: long, sets: 10));
    await repo.renameDay(6, nameEn: long);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester, const RoutineEditScreen(dayIndex: 6));
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ReorderableListView), const Offset(0, -900));
    await settle(tester);
    await shot(tester, 'large');
    await tap(tester, find.text('ADD EXERCISE'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 1000);
    await settle(tester);
    expect(find.text('Add exercise').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}
