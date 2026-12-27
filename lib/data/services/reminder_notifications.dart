import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/theme/app_colors.dart';
import '../../domain/reminders.dart';

/// The OS side of the evening reminders: what the scheduler talks to.
///
/// An interface so widget tests - and any platform without the plugin - can
/// run the app without a notification backend.
abstract class ReminderNotifications {
  /// Whether the OS will actually show our notifications. Null when that
  /// cannot be determined, which the UI treats as "don't nag about it".
  Future<bool?> areEnabled();

  /// Shows the Android 13+ permission dialog. Returns whether notifications
  /// are allowed afterwards; false as well when Android declined to show the
  /// dialog because the user already refused twice.
  Future<bool> requestPermission();

  Future<void> schedule(ReminderPlan plan);

  Future<void> cancel(int id);
}

/// [ReminderNotifications] backed by flutter_local_notifications.
///
/// Every call swallows a missing plugin: in widget tests and on platforms
/// FitPulse is not built for there is no native side, and a reminder is
/// never worth taking a screen down over.
class LocalReminderNotifications implements ReminderNotifications {
  LocalReminderNotifications({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<bool>? _ready;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  /// Initialises once, lazily, so app start does not wait on it.
  Future<bool> _init() => _ready ??= _guard<bool>(
        () async {
          if (defaultTargetPlatform != TargetPlatform.android) return false;
          await _plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('ic_stat_water'),
            ),
          );
          return true;
        },
        fallback: false,
      );

  @override
  Future<bool?> areEnabled() async {
    if (!await _init()) return null;
    return _guard<bool?>(() => _android!.areNotificationsEnabled(),
        fallback: null);
  }

  @override
  Future<bool> requestPermission() async {
    if (!await _init()) return false;
    return _guard<bool>(
      () async => await _android!.requestNotificationsPermission() ?? false,
      fallback: false,
    );
  }

  @override
  Future<void> schedule(ReminderPlan plan) async {
    if (!await _init()) return;
    final ReminderKind kind = plan.kind;
    await _guard<void>(
      () => _plugin.zonedSchedule(
        id: plan.id,
        title: plan.title,
        body: plan.body,
        // A one-off instant, not a repeating wall-clock time, so UTC is exact
        // and no timezone database has to be loaded. The local wall-clock
        // maths already happened in reminderTimeFor.
        scheduledDate: tz.TZDateTime.from(plan.at, tz.UTC),
        // Inexact: exact alarms need a permission Android 14 denies by
        // default. Doze may hold the nudge back a little, which is fine for a
        // reminder measured in hours. timeoutAfter clears it about when the day
        // resets, so it does not linger into tomorrow.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            kind.channelId,
            kind.channelName,
            channelDescription: kind.channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.reminder,
            icon: kind.icon,
            color: kind == ReminderKind.hydration
                ? AppColors.neonCyan
                : AppColors.neonBlue,
            styleInformation: BigTextStyleInformation(plan.body),
            timeoutAfter: Duration(hours: plan.leadHours).inMilliseconds,
          ),
        ),
      ),
      fallback: null,
    );
  }

  @override
  Future<void> cancel(int id) async {
    if (!await _init()) return;
    await _guard<void>(() => _plugin.cancel(id: id), fallback: null);
  }

  static Future<T> _guard<T>(
    Future<T> Function() body, {
    required T fallback,
  }) async {
    try {
      return await body();
    } on MissingPluginException {
      return fallback;
    } on PlatformException catch (error) {
      debugPrint('Reminder notification failed: ${error.message}');
      return fallback;
    }
  }
}
