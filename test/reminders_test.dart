import 'package:fitpulse/domain/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<ReminderAction> plan({
    ReminderKind kind = ReminderKind.hydration,
    bool enabled = true,
    required DateTime now,
    int leadHours = 2,
    int logged = 0,
    int target = 2500,
  }) {
    return planReminders(
      kind: kind,
      enabled: enabled,
      now: now,
      leadHours: leadHours,
      loggedToday: logged,
      target: target,
    );
  }

  test('short of the goal in the afternoon: tonight is queued at 22:00', () {
    final List<ReminderAction> actions =
        plan(now: DateTime(2026, 9, 16, 15), logged: 1750);

    expect(actions, hasLength(kReminderDaysAhead));
    final ReminderPlan tonight = (actions.first as ScheduleReminder).plan;
    expect(tonight.id, ReminderKind.hydration.idFor(0));
    expect(tonight.at, DateTime(2026, 9, 16, 22));
    expect(tonight.title, '750 ml to go today');
    expect(tonight.body, contains('1.75 L of 2.5 L'));
    expect(tonight.body, contains('2 hours until the day resets'));
  });

  test('the following days are queued too, each starting from nothing', () {
    final List<ReminderAction> actions =
        plan(now: DateTime(2026, 9, 16, 15), logged: 1750);

    for (int i = 1; i < kReminderDaysAhead; i++) {
      final ReminderPlan day = (actions[i] as ScheduleReminder).plan;
      expect(day.at, DateTime(2026, 9, 16 + i, 22));
      expect(day.title, '2.5 L to go today');
      expect(day.body, startsWith('No drinks logged yet'));
    }
  });

  test('reaching the goal cancels tonight but keeps the days after', () {
    final List<ReminderAction> actions =
        plan(now: DateTime(2026, 9, 16, 15), logged: 2500);

    expect(actions.first, isA<CancelReminder>());
    expect(actions.skip(1), everyElement(isA<ScheduleReminder>()));
  });

  test('past the reminder time and still short: the shown one is left alone',
      () {
    final List<ReminderAction> actions =
        plan(now: DateTime(2026, 9, 16, 23), logged: 400);

    expect(actions.first, isA<KeepReminder>());
    expect(
      (actions[1] as ScheduleReminder).plan.at,
      DateTime(2026, 9, 17, 22),
    );
  });

  test('past the reminder time and the goal is reached: it is dismissed', () {
    final List<ReminderAction> actions =
        plan(now: DateTime(2026, 9, 16, 23), logged: 3000);

    expect(actions.first, isA<CancelReminder>());
  });

  test('muted cancels the whole window', () {
    final List<ReminderAction> actions =
        plan(now: DateTime(2026, 9, 16, 15), enabled: false);

    expect(actions, everyElement(isA<CancelReminder>()));
    expect(
      actions.map((ReminderAction a) => a.id),
      <int>[for (int i = 0; i < kReminderDaysAhead; i++) 1000 + i],
    );
  });

  test('lead hours move the time and are clamped to 1-6', () {
    DateTime tonightAt(int lead) =>
        (plan(now: DateTime(2026, 9, 16, 8), leadHours: lead).first
                as ScheduleReminder)
            .plan
            .at;

    expect(tonightAt(1), DateTime(2026, 9, 16, 23));
    expect(tonightAt(5), DateTime(2026, 9, 16, 19));
    expect(tonightAt(0), DateTime(2026, 9, 16, 23));
    expect(tonightAt(12), DateTime(2026, 9, 16, 18));
  });

  test('the window crosses a month end on calendar days', () {
    final List<ReminderAction> actions = plan(now: DateTime(2026, 9, 29, 12));

    expect(
      (actions[2] as ScheduleReminder).plan.at,
      DateTime(2026, 10, 1, 22),
    );
  });

  test('nutrition reads in grams of protein and uses its own ids', () {
    final List<ReminderAction> actions = plan(
      kind: ReminderKind.nutrition,
      now: DateTime(2026, 9, 16, 15),
      logged: 96,
      target: 150,
      leadHours: 1,
    );

    final ReminderPlan tonight = (actions.first as ScheduleReminder).plan;
    expect(tonight.id, 2000);
    expect(tonight.at, DateTime(2026, 9, 16, 23));
    expect(tonight.title, '54 g protein to go today');
    expect(
      tonight.body,
      "You're at 96 of 150 g protein. 1 hour until the day resets - log a meal.",
    );
  });

  test('with no protein logged, the nudge says so', () {
    final ReminderPlan tomorrow = (plan(
      kind: ReminderKind.nutrition,
      now: DateTime(2026, 9, 16, 15),
      logged: 40,
      target: 150,
    )[1] as ScheduleReminder)
        .plan;

    expect(tomorrow.title, '150 g protein to go today');
    expect(tomorrow.body, startsWith('No protein logged yet'));
  });

  test('hitting the protein target cancels tonight', () {
    final List<ReminderAction> actions = plan(
      kind: ReminderKind.nutrition,
      now: DateTime(2026, 9, 16, 15),
      logged: 150,
      target: 150,
    );
    expect(actions.first, isA<CancelReminder>());
  });
}
