import 'hydration.dart';

/// The two evening nudges: one for water, one for food.
///
/// Each kind owns a block of notification ids, one per day in the
/// [kReminderDaysAhead] window, so a reminder for tomorrow can be replaced
/// without touching tonight's.
enum ReminderKind {
  hydration(
    idBase: 1000,
    channelId: 'fitpulse_hydration_reminders',
    channelName: 'Hydration reminders',
    channelDescription:
        'An evening nudge when you are still short of your water goal.',
    icon: 'ic_stat_water',
  ),
  nutrition(
    idBase: 2000,
    channelId: 'fitpulse_nutrition_reminders',
    channelName: 'Nutrition reminders',
    channelDescription:
        'An evening nudge when you are still under your protein target.',
    icon: 'ic_stat_nutrition',
  );

  const ReminderKind({
    required this.idBase,
    required this.channelId,
    required this.channelName,
    required this.channelDescription,
    required this.icon,
  });

  final int idBase;
  final String channelId;
  final String channelName;
  final String channelDescription;

  /// Drawable resource name under android/app/src/main/res/drawable.
  final String icon;

  /// The notification id for the reminder [dayOffset] days from today.
  int idFor(int dayOffset) => idBase + dayOffset;
}

/// How many hours before the midnight reset the reminder fires.
const int kDefaultReminderLeadHours = 2;
const int kMinReminderLeadHours = 1;
const int kMaxReminderLeadHours = 6;

/// Reminders are queued this many days ahead, tonight included.
///
/// Tonight's reminder is the one that matters, but queueing the following
/// days as well means the nudges keep arriving on a day the app is never
/// opened. Every future day starts at nothing logged, so its reminder is
/// already correct; opening the app re-syncs the whole window.
const int kReminderDaysAhead = 7;

/// The wall-clock moment [leadHours] before the end of [day].
///
/// Built from calendar fields rather than by subtracting a Duration from
/// midnight, so a DST change still lands it on 22:00 and not 21:00 or 23:00.
DateTime reminderTimeFor(DateTime day, int leadHours) =>
    DateTime(day.year, day.month, day.day, 24 - leadHours);

/// One notification ready to hand to the OS.
class ReminderPlan {
  const ReminderPlan({
    required this.kind,
    required this.dayOffset,
    required this.at,
    required this.title,
    required this.body,
    required this.leadHours,
  });

  final ReminderKind kind;
  final int dayOffset;
  final DateTime at;
  final String title;
  final String body;

  /// Also how long the notification stays up: it is dismissed at the reset,
  /// when the day it talks about is over.
  final int leadHours;

  int get id => kind.idFor(dayOffset);

  /// Identity for skipping a re-schedule that would change nothing.
  String get signature => '${at.toIso8601String()}|$title|$body';
}

/// What to do with each slot in a kind's window.
sealed class ReminderAction {
  const ReminderAction(this.id);

  final int id;
}

class ScheduleReminder extends ReminderAction {
  ScheduleReminder(this.plan) : super(plan.id);

  final ReminderPlan plan;
}

/// Cancels a pending reminder, and dismisses it if it is already showing.
class CancelReminder extends ReminderAction {
  const CancelReminder(super.id);
}

/// Tonight's reminder has already fired and the target is still unmet: the
/// notification in the tray is still true, so it is left where it is.
class KeepReminder extends ReminderAction {
  const KeepReminder(super.id);
}

/// Works out the whole window for one kind.
///
/// [loggedToday] and [target] are in the kind's unit: ml of water, or grams
/// of protein. Reaching
/// the target exactly counts as met - the nudge is for falling short.
List<ReminderAction> planReminders({
  required ReminderKind kind,
  required bool enabled,
  required DateTime now,
  required int leadHours,
  required int loggedToday,
  required int target,
}) {
  if (!enabled || target <= 0) {
    return <ReminderAction>[
      for (int i = 0; i < kReminderDaysAhead; i++)
        CancelReminder(kind.idFor(i)),
    ];
  }

  final int lead =
      leadHours.clamp(kMinReminderLeadHours, kMaxReminderLeadHours).toInt();
  final List<ReminderAction> actions = <ReminderAction>[];

  for (int i = 0; i < kReminderDaysAhead; i++) {
    final DateTime day = DateTime(now.year, now.month, now.day + i);
    final DateTime at = reminderTimeFor(day, lead);
    final int logged = i == 0 ? loggedToday : 0;
    final bool met = logged >= target;

    if (met) {
      actions.add(CancelReminder(kind.idFor(i)));
    } else if (!at.isAfter(now)) {
      actions.add(KeepReminder(kind.idFor(i)));
    } else {
      actions.add(
        ScheduleReminder(
          ReminderPlan(
            kind: kind,
            dayOffset: i,
            at: at,
            leadHours: lead,
            title: _title(kind, logged, target),
            body: _body(kind, logged, target, lead),
          ),
        ),
      );
    }
  }
  return actions;
}

String _title(ReminderKind kind, int logged, int target) {
  final int left = target - logged;
  return switch (kind) {
    ReminderKind.hydration => '${formatWaterMl(left)} to go today',
    ReminderKind.nutrition => '$left g protein to go today',
  };
}

String _body(ReminderKind kind, int logged, int target, int leadHours) {
  final String hours = leadHours == 1 ? '1 hour' : '$leadHours hours';
  return switch (kind) {
    ReminderKind.hydration => logged == 0
        ? 'No drinks logged yet against your ${formatWaterMl(target)} goal. '
            '$hours until the day resets - grab a glass.'
        : "You're at ${formatWaterMl(logged)} of ${formatWaterMl(target)}. "
            '$hours until the day resets - grab a glass.',
    // Protein rather than calories: finishing under a calorie target is
    // often the point of the day, so nudging about it would nag on good days.
    ReminderKind.nutrition => logged == 0
        ? 'No protein logged yet against your $target g target. '
            '$hours until the day resets - log a meal.'
        : "You're at $logged of $target g protein. "
            '$hours until the day resets - log a meal.',
  };
}
