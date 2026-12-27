import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:fitpulse/core/widgets/aurora_background.dart';
import 'package:fitpulse/core/widgets/glass_card.dart';
import 'package:fitpulse/data/db/app_database.dart';
import 'package:fitpulse/features/hydration/custom_water_sheet.dart';
import 'package:fitpulse/features/nutrition/food_logger_sheet.dart';
import 'package:fitpulse/features/shell/root_shell.dart';
import 'package:fitpulse/state/providers.dart';
import 'package:fitpulse/state/reminder_providers.dart';
import 'package:fitpulse/state/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_reminder_notifications.dart';

/// Guards the soft-keyboard animation. Android reports a new keyboard height
/// on every frame of it, so whatever depends on that height runs per frame.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_name': 'Ali',
      'onboarded': true,
      'gemini_api_key': 'test-key',
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final AppDatabase db = AppDatabase.withExecutor(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          reminderNotificationsProvider
              .overrideWithValue(FakeReminderNotifications()),
        ],
        child: const MaterialApp(home: RootShell()),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    addTearDown(db.close);
  }

  final Map<String, Future<Object?> Function(BuildContext)> sheets =
      <String, Future<Object?> Function(BuildContext)>{
    'water': showCustomWaterSheet,
    'food': showFoodLoggerSheet,
  };

  sheets.forEach((String name, Future<Object?> Function(BuildContext) open) {
    testWidgets('$name sheet: keyboard frames do no wasted work',
        (WidgetTester tester) async {
      await pumpShell(tester);
      open(tester.element(find.byType(RootShell)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final Finder backdrop =
          find.byType(AuroraBackground, skipOffstage: false);
      final Finder card = find.descendant(
        of: find.byType(name == 'water' ? CustomWaterSheet : FoodLoggerSheet),
        matching: find.byType(GlassCard),
      );
      final Size backdropBefore = tester.getSize(backdrop);
      final double cardBottomBefore = tester.getBottomLeft(card.first).dy;

      final Map<String, int> rebuilt = <String, int>{};
      debugOnRebuildDirtyWidget = (Element e, bool _) {
        final String type = '${e.widget.runtimeType}';
        rebuilt[type] = (rebuilt[type] ?? 0) + 1;
      };
      const int frames = 10;
      try {
        for (int i = 1; i <= frames; i++) {
          tester.view.viewInsets = FakeViewPadding(bottom: i * 80.0);
          await tester.pump(const Duration(milliseconds: 16));
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      final int total = rebuilt.values.fold(0, (int a, int b) => a + b);
      debugPrint('$name: ${total / frames} rebuilds/frame; backdrop '
          '$backdropBefore -> ${tester.getSize(backdrop)}\n$rebuilt');

      // The sheet still rides up on top of the keyboard.
      expect(
        tester.getBottomLeft(card.first).dy,
        closeTo(cardBottomBefore - 800 / 2.625, 1),
      );
      // The dimmed page behind the sheet is not laid out again.
      expect(tester.getSize(backdrop), backdropBefore);
      // The sheet moves; its contents are not rebuilt.
      expect(rebuilt['TextField'] ?? 0, 0);
      expect(rebuilt['NeonButton'] ?? 0, 0);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
