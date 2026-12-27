import '../data/db/app_database.dart';
import '../data/db/seed_data.dart';
import 'models.dart';

const int kMaxNameLength = 80;
const int kMinSets = 1;
const int kMaxSets = 10;
const int kMinRestSeconds = 15;
const int kMaxRestSeconds = 600;
const int kRestStepSeconds = 15;

/// What the user typed for an exercise, before it is saved.
class ExerciseDraft {
  const ExerciseDraft({
    required this.nameEn,
    this.nameAr = '',
    this.sets = 3,
    this.restSeconds = 90,
  });

  final String nameEn;

  /// Optional; blank means the exercise has no Arabic name.
  final String nameAr;
  final int sets;
  final int restSeconds;
}

String setsLabel(int sets) => sets == 1 ? '1 set' : '$sets sets';

extension ExerciseArabicName on Exercise {
  bool get hasArabicName => nameAr != nameEn;
}

extension TrainingDayArabicTitle on TrainingDay {
  bool get hasArabicName => titleAr != titleEn;
}

/// The built-in cycle, used until the database has loaded.
final List<TrainingDay> kDefaultDays = <TrainingDay>[
  for (final SeedDay d in kSeedDays)
    TrainingDay(
      id: d.id,
      titleEn: d.titleEn,
      titleAr: d.titleAr,
      isRest: d.isRest,
    ),
];

/// The day to put forward on [today]: the one after the last finished
/// workout, wrapping round at the end of the cycle.
///
/// Rest days are not logged, so they pass with the calendar instead. A rest
/// day is offered until the end of the day after the workout, then skipped,
/// otherwise the cycle would stay on it forever.
int suggestedDayIndex({
  required DateTime today,
  required List<SessionSummary> finished,
  required List<TrainingDay> days,
}) {
  int firstTraining() => days.firstWhere((TrainingDay d) => !d.isRest).id;
  if (finished.isEmpty) return firstTraining();

  final SessionSummary last = finished.reduce(
    (SessionSummary a, SessionSummary b) =>
        b.startedAt.isAfter(a.startedAt) ? b : a,
  );
  final int position = days.indexWhere((TrainingDay d) => d.id == last.dayIndex);
  if (position < 0) return firstTraining();

  // UTC dates, so a daylight-saving change cannot shorten a day.
  final int daysSince = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(
        last.startedAt.year,
        last.startedAt.month,
        last.startedAt.day,
      ))
      .inDays;

  int next = (position + 1) % days.length;
  int restDaysLeft = daysSince - 1;
  while (days[next].isRest && restDaysLeft > 0) {
    next = (next + 1) % days.length;
    restDaysLeft--;
  }
  return days[next].id;
}
