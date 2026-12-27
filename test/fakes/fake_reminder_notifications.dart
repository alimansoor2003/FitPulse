import 'package:fitpulse/data/services/reminder_notifications.dart';
import 'package:fitpulse/domain/reminders.dart';

/// Records what would have been handed to Android.
class FakeReminderNotifications implements ReminderNotifications {
  final Map<int, ReminderPlan> pending = <int, ReminderPlan>{};
  final List<int> cancelled = <int>[];
  int scheduleCalls = 0;
  bool? allowed = true;
  int permissionRequests = 0;

  @override
  Future<bool?> areEnabled() async => allowed;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed ?? false;
  }

  @override
  Future<void> schedule(ReminderPlan plan) async {
    scheduleCalls++;
    pending[plan.id] = plan;
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    pending.remove(id);
  }
}
