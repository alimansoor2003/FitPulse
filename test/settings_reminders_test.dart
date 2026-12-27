import 'package:fitpulse/features/settings/settings_screen.dart';
import 'package:fitpulse/state/reminder_providers.dart';
import 'package:fitpulse/state/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_reminder_notifications.dart';

void main() {
  Future<(SharedPreferences, FakeReminderNotifications)> pumpSettings(
    WidgetTester tester, {
    bool? allowed = true,
    Map<String, Object> prefs = const <String, Object>{},
  }) async {
    // Tall enough that the whole settings list is built and on screen.
    tester.view.physicalSize = const Size(1080, 7000);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'onboarded': true,
      'target_water_ml': 2500,
      'target_protein_g': 150.0,
      ...prefs,
    });
    final SharedPreferences instance = await SharedPreferences.getInstance();
    final FakeReminderNotifications os = FakeReminderNotifications()
      ..allowed = allowed;

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(instance),
          reminderNotificationsProvider.overrideWithValue(os),
        ],
        child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
      ),
    );
    await tester.pumpAndSettle();
    return (instance, os);
  }

  Finder switchFor(String title) => find
      .descendant(
        of: find.ancestor(of: find.text(title), matching: find.byType(Row)),
        matching: find.byType(Switch),
      )
      .first;

  Finder plusFor(String title) => find
      .descendant(
        of: find.ancestor(of: find.text(title), matching: find.byType(Row)),
        matching: find.byIcon(Icons.add_rounded),
      )
      .first;

  const Map<String, Object> bothOn = <String, Object>{
    'hydration_reminder': true,
    'nutrition_reminder': true,
  };

  testWidgets('both reminders start muted, with nothing asked', (
    WidgetTester tester,
  ) async {
    final (_, FakeReminderNotifications os) = await pumpSettings(tester);

    expect(find.text('Reminders'), findsOneWidget);
    expect(find.text('Muted'), findsNWidgets(2));
    expect(find.text('Water reminder time'), findsNothing,
        reason: 'the time is only offered once the reminder is on');
    expect(find.text('Nutrition reminder time'), findsNothing);
    expect(os.permissionRequests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning a reminder on asks for permission and shows its time',
      (WidgetTester tester) async {
    // Not yet granted, as on a fresh Android 13+ install; the user taps Allow.
    final (SharedPreferences prefs, FakeReminderNotifications os) =
        await pumpSettings(tester, allowed: false);
    os.allowed = true;

    await tester.tap(switchFor('Hydration reminder'));
    await tester.pumpAndSettle();

    expect(os.permissionRequests, 1);
    expect(prefs.getBool('hydration_reminder'), isTrue);
    expect(find.text('At 10:00 PM if you are short of 2.5 L'), findsOneWidget);
    expect(find.text('Water reminder time'), findsOneWidget);
    expect(find.text('Nutrition reminder time'), findsNothing,
        reason: 'turning water on leaves nutrition muted');
    expect(find.text('Notifications are blocked'), findsNothing);
  });

  testWidgets('permission already granted: turning on does not prompt again',
      (WidgetTester tester) async {
    final (_, FakeReminderNotifications os) = await pumpSettings(tester);

    await tester.tap(switchFor('Nutrition reminder'));
    await tester.pumpAndSettle();

    expect(os.permissionRequests, 0);
    expect(find.text('Nutrition reminder time'), findsOneWidget);
  });

  testWidgets('the nutrition reminder is about protein', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester, prefs: bothOn);

    expect(
      find.text('At 10:00 PM if you are under 150 g protein'),
      findsOneWidget,
    );
    // Only the reminder rows: the Daily targets row elsewhere on this screen
    // rightly still shows kcal.
    expect(find.textContaining(RegExp(r'if you are under .*kcal')), findsNothing);
  });

  testWidgets('each reminder has its own hours', (WidgetTester tester) async {
    final (SharedPreferences prefs, _) =
        await pumpSettings(tester, prefs: bothOn);

    await tester.tap(plusFor('Water reminder time'));
    await tester.pumpAndSettle();

    expect(find.text('At 9:00 PM if you are short of 2.5 L'), findsOneWidget);
    expect(
      find.text('At 10:00 PM if you are under 150 g protein'),
      findsOneWidget,
      reason: 'the nutrition time did not move',
    );
    expect(prefs.getInt('hydration_reminder_lead_hours'), 3);
    expect(prefs.getInt('nutrition_reminder_lead_hours'), isNull);

    // One frame per tap, as a finger would give it.
    await tester.tap(plusFor('Nutrition reminder time'));
    await tester.pumpAndSettle();
    await tester.tap(plusFor('Nutrition reminder time'));
    await tester.pumpAndSettle();

    expect(
      find.text('At 8:00 PM if you are under 150 g protein'),
      findsOneWidget,
    );
    expect(prefs.getInt('nutrition_reminder_lead_hours'), 4);
  });

  testWidgets('muting hides the time and is saved', (
    WidgetTester tester,
  ) async {
    final (SharedPreferences prefs, FakeReminderNotifications os) =
        await pumpSettings(tester, prefs: bothOn);

    await tester.tap(switchFor('Hydration reminder'));
    await tester.pumpAndSettle();

    expect(prefs.getBool('hydration_reminder'), isFalse);
    expect(find.text('Muted'), findsOneWidget);
    expect(find.text('Water reminder time'), findsNothing);
    expect(os.permissionRequests, 0, reason: 'muting never prompts');
  });

  testWidgets('a refused permission shows a banner that asks again', (
    WidgetTester tester,
  ) async {
    final (_, FakeReminderNotifications os) =
        await pumpSettings(tester, allowed: false);

    await tester.tap(switchFor('Nutrition reminder'));
    await tester.pumpAndSettle();
    expect(os.permissionRequests, 1);
    expect(find.text('Notifications are blocked'), findsOneWidget);

    await tester.tap(find.text('Notifications are blocked'));
    await tester.pumpAndSettle();
    expect(os.permissionRequests, 2);
  });
}
