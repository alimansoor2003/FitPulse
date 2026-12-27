import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/app_database.dart';
import '../data/services/reminder_notifications.dart';
import '../domain/reminders.dart';
import 'hydration_providers.dart';
import 'nutrition_providers.dart';
import 'settings_controller.dart';

final Provider<ReminderNotifications> reminderNotificationsProvider =
    Provider<ReminderNotifications>((ref) => LocalReminderNotifications());

// -------------------------------------------------------------- permission

/// Whether Android will show FitPulse notifications. Null when unknown.
///
/// Re-read on every resume, because the only way back from a refusal is the
/// system settings screen, and the Settings banner should disappear as soon
/// as the user returns from it.
///
/// Nothing asks for the permission on its own. The prompt appears only when
/// the user turns a reminder on - the moment it is obvious why it is needed.
class NotificationPermission extends AsyncNotifier<bool?> {
  @override
  Future<bool?> build() {
    final _ResumeObserver observer = _ResumeObserver(ref.invalidateSelf);
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
    return ref.read(reminderNotificationsProvider).areEnabled();
  }

  /// Shows the system dialog and records the answer.
  Future<bool> request() async {
    final bool allowed =
        await ref.read(reminderNotificationsProvider).requestPermission();
    state = AsyncValue<bool?>.data(allowed);
    return allowed;
  }
}

final AsyncNotifierProvider<NotificationPermission, bool?>
    notificationPermissionProvider =
    AsyncNotifierProvider<NotificationPermission, bool?>(
  NotificationPermission.new,
);

// --------------------------------------------------------------- scheduler

/// Keeps the OS's queue of evening reminders in line with today's intake.
///
/// A scheduled notification cannot check anything when it fires, so its
/// decision is made here instead, ahead of time, and redone whenever an input
/// changes: a drink or meal logged or removed, a goal or reminder setting
/// changed, the day turning over, or the app coming back to the foreground.
/// Everything that can change today's totals happens inside the app, so the
/// queue is always current by the time the reminder is due.
///
/// Watched from the root shell, which keeps it alive for the app's lifetime.
class ReminderScheduler extends Notifier<void> {
  /// What the OS currently holds for each id, as far as this run knows, so a
  /// rebuild that changes nothing makes no platform calls.
  final Map<int, String?> _synced = <int, String?>{};

  /// Syncs run one after another. Two overlapping syncs could otherwise
  /// finish out of order and leave the older plan scheduled.
  Future<void> _queue = Future<void>.value();

  @override
  void build() {
    final _ResumeObserver observer = _ResumeObserver(ref.invalidateSelf);
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));

    final AppSettings settings = ref.watch(settingsProvider);
    ref.watch(currentDayProvider);
    final AsyncValue<List<WaterLog>> water = ref.watch(todayWaterLogsProvider);
    final AsyncValue<List<FoodLog>> food = ref.watch(todayFoodLogsProvider);

    // Before the first emission, "nothing logged" would be a guess - and a
    // wrong one would briefly queue a nudge for a goal already reached.
    if (!water.hasValue || !food.hasValue) return;

    final DateTime now = ref.read(nowProvider)();
    final List<ReminderAction> actions = <ReminderAction>[
      ...planReminders(
        kind: ReminderKind.hydration,
        enabled: settings.hydrationReminder,
        now: now,
        leadHours: settings.hydrationReminderLeadHours,
        loggedToday: ref
            .read(hydrationRepositoryProvider)
            .todayFrom(water.requireValue)
            .totalMl,
        target: settings.waterGoalMl,
      ),
      ...planReminders(
        kind: ReminderKind.nutrition,
        enabled: settings.nutritionReminder,
        now: now,
        leadHours: settings.nutritionReminderLeadHours,
        // Whole grams: the nudge is about being meaningfully short, and a
        // half-gram does not change what anyone eats next.
        loggedToday: ref
            .read(nutritionRepositoryProvider)
            .macrosFrom(food.requireValue)
            .proteinG
            .round(),
        target: settings.macroTargets.proteinG.round(),
      ),
    ];

    final ReminderNotifications os = ref.read(reminderNotificationsProvider);
    _queue = _queue.then((_) => _apply(os, actions)).catchError(
          // A failed sync must not wedge the queue for every later one.
          (Object error) => debugPrint('Reminder sync failed: $error'),
        );
  }

  Future<void> _apply(
    ReminderNotifications os,
    List<ReminderAction> actions,
  ) async {
    for (final ReminderAction action in actions) {
      switch (action) {
        case ScheduleReminder(:final ReminderPlan plan):
          if (_synced[action.id] == plan.signature) continue;
          await os.schedule(plan);
          _synced[action.id] = plan.signature;
        case CancelReminder():
          // null means "known cancelled"; a missing key means unknown, which
          // is always cancelled once per launch in case a previous run left
          // something queued.
          if (_synced.containsKey(action.id) && _synced[action.id] == null) {
            continue;
          }
          await os.cancel(action.id);
          _synced[action.id] = null;
        case KeepReminder():
          // Tonight's reminder already fired; leave it in the tray.
          _synced.remove(action.id);
      }
    }
  }
}

final NotifierProvider<ReminderScheduler, void> reminderSchedulerProvider =
    NotifierProvider<ReminderScheduler, void>(ReminderScheduler.new);

class _ResumeObserver with WidgetsBindingObserver {
  _ResumeObserver(this.onResumed);

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResumed();
  }
}
