/// The starting routine, written to SQLite on first launch. After that the
/// database is the source of truth, because the user can edit it.
class SeedDay {
  const SeedDay({
    required this.id,
    required this.titleEn,
    required this.titleAr,
    this.isRest = false,
  });

  final int id;
  final String titleEn;
  final String titleAr;
  final bool isRest;
}

/// The repeating cycle, in order. Ids 1-4 predate the 7-day cycle and are
/// referenced by logged sessions, so they must keep their meaning.
const List<SeedDay> kSeedDays = <SeedDay>[
  SeedDay(id: 1, titleEn: 'Chest & Triceps', titleAr: 'الصدر والترايسبس'),
  SeedDay(id: 2, titleEn: 'Back & Biceps', titleAr: 'الظهر والبايسبس'),
  SeedDay(id: 3, titleEn: 'Shoulders & Legs', titleAr: 'الأكتاف والأرجل'),
  SeedDay(id: 4, titleEn: 'Rest Day', titleAr: 'يوم راحة', isRest: true),
  SeedDay(id: 5, titleEn: 'Upper', titleAr: 'الجزء العلوي'),
  SeedDay(id: 6, titleEn: 'Arms', titleAr: 'الذراعين'),
  SeedDay(id: 7, titleEn: 'Rest Day', titleAr: 'يوم راحة', isRest: true),
];

class SeedExercise {
  const SeedExercise({
    required this.dayIndex,
    required this.nameEn,
    required this.nameAr,
    required this.targetLabel,
    required this.defaultSets,
    required this.restSeconds,
    required this.orderIndex,
  });

  final int dayIndex;
  final String nameEn;
  final String nameAr;
  final String targetLabel;
  final int defaultSets;
  final int restSeconds;
  final int orderIndex;
}

const List<SeedExercise> kSeedExercises = <SeedExercise>[
  // ---- Day 1: Chest & Triceps ----
  SeedExercise(
    dayIndex: 1,
    nameEn: 'Incline Chest Press',
    nameAr: 'جهاز صدر علوي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 1,
  ),
  SeedExercise(
    dayIndex: 1,
    nameEn: 'Flat Chest Press',
    nameAr: 'صدر مستوي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 2,
  ),
  SeedExercise(
    dayIndex: 1,
    nameEn: 'Cable Chest Flyes',
    nameAr: 'صدر سحاب تفتيح',
    targetLabel: '2-3 sets',
    defaultSets: 3,
    restSeconds: 90,
    orderIndex: 3,
  ),
  SeedExercise(
    dayIndex: 1,
    nameEn: 'Triceps Cable Pushdown',
    nameAr: 'تراي كيبل',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 4,
  ),
  SeedExercise(
    dayIndex: 1,
    nameEn: 'Overhead Triceps Extension',
    nameAr: 'تراي خلفي',
    targetLabel: '2-3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 5,
  ),

  // ---- Day 2: Back & Biceps ----
  SeedExercise(
    dayIndex: 2,
    nameEn: 'Lat Pulldown',
    nameAr: 'سحب عالي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 1,
  ),
  SeedExercise(
    dayIndex: 2,
    nameEn: 'Seated Cable Row',
    nameAr: 'سحب أرضي أفقي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 2,
  ),
  SeedExercise(
    dayIndex: 2,
    nameEn: 'One-Arm Dumbbell Row',
    nameAr: 'سحب بالدمبل فردي',
    targetLabel: '2-3 sets',
    defaultSets: 3,
    restSeconds: 90,
    orderIndex: 3,
  ),
  SeedExercise(
    dayIndex: 2,
    nameEn: 'Biceps Barbell / Cable Curl',
    nameAr: 'بايسبس بالبار أو الكيبل',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 4,
  ),
  SeedExercise(
    dayIndex: 2,
    nameEn: 'Hammer Curls',
    nameAr: 'بايسبس هامر',
    targetLabel: '2-3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 5,
  ),

  // ---- Day 3: Shoulders & Legs ----
  SeedExercise(
    dayIndex: 3,
    nameEn: 'Leg Extension',
    nameAr: 'تراكيز أرجل أمامي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 90,
    orderIndex: 1,
  ),
  SeedExercise(
    dayIndex: 3,
    nameEn: 'Leg Press',
    nameAr: 'مكبس أرجل',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 150,
    orderIndex: 2,
  ),
  SeedExercise(
    dayIndex: 3,
    nameEn: 'Leg Curl',
    nameAr: 'أرجل خلفي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 90,
    orderIndex: 3,
  ),
  SeedExercise(
    dayIndex: 3,
    nameEn: 'Dumbbell Shoulder Press',
    nameAr: 'ضغط أكتاف',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 4,
  ),
  SeedExercise(
    dayIndex: 3,
    nameEn: 'Lateral Raise',
    nameAr: 'رفرفة جانبي',
    targetLabel: '4 sets',
    defaultSets: 4,
    restSeconds: 60,
    orderIndex: 5,
  ),
  SeedExercise(
    dayIndex: 3,
    nameEn: 'Rear Delt Fly',
    nameAr: 'كتف خلفي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 60,
    orderIndex: 6,
  ),

  // ---- Day 5: Upper ----
  SeedExercise(
    dayIndex: 5,
    nameEn: 'Incline Chest Press',
    nameAr: 'جهاز صدر علوي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 1,
  ),
  SeedExercise(
    dayIndex: 5,
    nameEn: 'Lat Pulldown',
    nameAr: 'سحب عالي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 2,
  ),
  SeedExercise(
    dayIndex: 5,
    nameEn: 'Dumbbell Shoulder Press',
    nameAr: 'ضغط أكتاف',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 3,
  ),
  SeedExercise(
    dayIndex: 5,
    nameEn: 'Seated Cable Row',
    nameAr: 'سحب أرضي أفقي',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 120,
    orderIndex: 4,
  ),
  SeedExercise(
    dayIndex: 5,
    nameEn: 'Lateral Raise',
    nameAr: 'رفرفة جانبي',
    targetLabel: '4 sets',
    defaultSets: 4,
    restSeconds: 60,
    orderIndex: 5,
  ),

  // ---- Day 6: Arms ----
  SeedExercise(
    dayIndex: 6,
    nameEn: 'Biceps Barbell / Cable Curl',
    nameAr: 'بايسبس بالبار أو الكيبل',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 1,
  ),
  SeedExercise(
    dayIndex: 6,
    nameEn: 'Triceps Cable Pushdown',
    nameAr: 'تراي كيبل',
    targetLabel: '3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 2,
  ),
  SeedExercise(
    dayIndex: 6,
    nameEn: 'Hammer Curls',
    nameAr: 'بايسبس هامر',
    targetLabel: '2-3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 3,
  ),
  SeedExercise(
    dayIndex: 6,
    nameEn: 'Overhead Triceps Extension',
    nameAr: 'تراي خلفي',
    targetLabel: '2-3 sets',
    defaultSets: 3,
    restSeconds: 75,
    orderIndex: 4,
  ),
];
