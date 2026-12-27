import 'dart:async';

import 'package:fitpulse/data/db/app_database.dart';
import 'package:fitpulse/domain/reminders.dart';
import 'package:fitpulse/state/hydration_providers.dart';
import 'package:fitpulse/state/nutrition_providers.dart';
import 'package:fitpulse/state/reminder_providers.dart';
import 'package:fitpulse/state/settings_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_reminder_notifications.dart';

WaterLog _drink(int id, int ml) =>
    WaterLog(id: id, amountMl: ml, loggedAt: DateTime(2026, 9, 16, 9, id));

FoodLog _food(int id, double proteinG) => FoodLog(
      id: id,
      mealType: 'Lunch',
      name: 'Item $id',
      // Plenty of calories on purpose: the nutrition nudge is about protein,
      // so a calorie total must not be able to satisfy it.
      calories: 3000,
      proteinG: proteinG,
      carbsG: 0,
      fatG: 0,
      loggedAt: DateTime(2026, 9, 16, 12, id),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeReminderNotifications os;
  late StreamController<List<WaterLog>> water;
  late StreamController<List<FoodLog>> food;
  late ProviderContainer container;

  Future<void> settle() async {
    for (int i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Reminders are off on a fresh install, so most tests switch them on;
  /// [remindersOn] false starts from the true out-of-the-box state.
  Future<void> start({
    Map<String, Object> prefs = const <String, Object>{},
    bool remindersOn = true,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'onboarded': true,
      'target_water_ml': 2500,
      'target_protein_g': 150.0,
      if (remindersOn) 'hydration_reminder': true,
      if (remindersOn) 'nutrition_reminder': true,
      ...prefs,
    });
    final SharedPreferences sp = await SharedPreferences.getInstance();
    os = FakeReminderNotifications();
    water = StreamController<List<WaterLog>>.broadcast();
    food = StreamController<List<FoodLog>>.broadcast();
    container = ProviderContainer(
      overrides: <Override>[
        sharedPreferencesProvider.overrideWithValue(sp),
        reminderNotificationsProvider.overrideWithValue(os),
        nowProvider.overrideWithValue(() => DateTime(2026, 9, 16, 15)),
        todayWaterLogsProvider.overrideWith((Ref ref) => water.stream),
        todayFoodLogsProvider.overrideWith((Ref ref) => food.stream),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await water.close();
      await food.close();
    });
    container.listen<void>(reminderSchedulerProvider, (_, __) {});
    await settle();
  }

  test('waits for both logs before queueing anything', () async {
    await start();
    water.add(<WaterLog>[_drink(1, 500)]);
    await settle();

    expect(os.scheduleCalls, 0);
    expect(os.cancelled, isEmpty);

    food.add(<FoodLog>[]);
    await settle();

    expect(os.pending, hasLength(2 * kReminderDaysAhead));
    expect(os.pending[1000]!.title, '2 L to go today');
    expect(os.pending[1000]!.at, DateTime(2026, 9, 16, 22));
    expect(os.pending[2000]!.title, '150 g protein to go today');
  });

  test('a fresh install queues nothing and never asks for permission',
      () async {
    await start(remindersOn: false);
    water.add(<WaterLog>[]);
    food.add(<FoodLog>[]);
    await settle();

    expect(os.pending, isEmpty);
    expect(os.permissionRequests, 0,
        reason: 'the prompt belongs to turning a reminder on, not to launch');
  });

  test("reaching the water goal pulls tonight's hydration reminder", () async {
    await start();
    water.add(<WaterLog>[_drink(1, 1500)]);
    food.add(<FoodLog>[_food(1, 30)]);
    await settle();
    expect(os.pending.containsKey(1000), isTrue);

    water.add(<WaterLog>[_drink(1, 1500), _drink(2, 1000)]);
    await settle();

    expect(os.pending.containsKey(1000), isFalse);
    expect(os.cancelled, contains(1000));
    // Tomorrow's is untouched, and nutrition still stands.
    expect(os.pending.containsKey(1001), isTrue);
    expect(os.pending[2000]!.title, '120 g protein to go today');
  });

  test("reaching the protein target pulls tonight's nutrition reminder",
      () async {
    await start();
    water.add(<WaterLog>[]);
    food.add(<FoodLog>[_food(1, 90)]);
    await settle();
    expect(os.pending.containsKey(2000), isTrue);

    food.add(<FoodLog>[_food(1, 90), _food(2, 60.4)]);
    await settle();

    expect(os.pending.containsKey(2000), isFalse);
    expect(os.pending.containsKey(1000), isTrue,
        reason: 'water is still short, so its nudge stays');
  });

  test('a new drink only reschedules tonight, not the whole week', () async {
    await start();
    water.add(<WaterLog>[_drink(1, 500)]);
    food.add(<FoodLog>[]);
    await settle();
    final int before = os.scheduleCalls;

    water.add(<WaterLog>[_drink(1, 500), _drink(2, 250)]);
    await settle();

    expect(os.scheduleCalls - before, 1);
    expect(os.pending[1000]!.title, '1.75 L to go today');
  });

  test('muting hydration cancels its window and leaves nutrition', () async {
    await start();
    water.add(<WaterLog>[]);
    food.add(<FoodLog>[]);
    await settle();

    await container.read(settingsProvider.notifier).setHydrationReminder(false);
    await settle();

    for (int i = 0; i < kReminderDaysAhead; i++) {
      expect(os.pending.containsKey(1000 + i), isFalse);
      expect(os.pending.containsKey(2000 + i), isTrue);
    }

    await container.read(settingsProvider.notifier).setHydrationReminder(true);
    await settle();
    expect(os.pending.containsKey(1000), isTrue);
  });

  test('each reminder keeps its own hours', () async {
    await start();
    water.add(<WaterLog>[]);
    food.add(<FoodLog>[]);
    await settle();

    final SettingsController settings =
        container.read(settingsProvider.notifier);
    await settings.setReminderLeadHours(ReminderKind.hydration, 4);
    await settle();

    expect(os.pending[1000]!.at, DateTime(2026, 9, 16, 20));
    expect(os.pending[1003]!.at, DateTime(2026, 9, 19, 20));
    expect(os.pending[2000]!.at, DateTime(2026, 9, 16, 22),
        reason: 'moving the water nudge leaves the nutrition nudge alone');

    await settings.setReminderLeadHours(ReminderKind.nutrition, 3);
    await settle();

    expect(os.pending[2000]!.at, DateTime(2026, 9, 16, 21));
    expect(os.pending[1000]!.at, DateTime(2026, 9, 16, 20));

    final SharedPreferences prefs = container.read(sharedPreferencesProvider);
    expect(prefs.getInt('hydration_reminder_lead_hours'), 4);
    expect(prefs.getInt('nutrition_reminder_lead_hours'), 3);
  });

  test('muted reminders stay muted across launches', () async {
    await start(
      prefs: <String, Object>{
        'hydration_reminder': false,
        'nutrition_reminder': false,
      },
    );
    water.add(<WaterLog>[]);
    food.add(<FoodLog>[]);
    await settle();

    expect(os.pending, isEmpty);
    expect(os.cancelled, hasLength(2 * kReminderDaysAhead));
  });
}
