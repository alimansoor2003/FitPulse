import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/fade_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/neon_button.dart';
import '../../core/widgets/section_header.dart';
import '../../data/db/app_database.dart';
import '../../domain/models.dart';
import '../../domain/progress_layout.dart';
import '../../state/progress_layout.dart';
import '../../state/providers.dart';
import '../hydration/widgets/hydration_trend_card.dart';
import '../nutrition/widgets/nutrition_trend_card.dart';
import 'widgets/session_detail_sheet.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  int? _selectedExerciseId;

  /// Whether the section list is in reorder mode.
  bool _editing = false;

  IconData _iconFor(ProgressSection section) {
    switch (section) {
      case ProgressSection.weeklyConsistency:
        return Icons.calendar_month_rounded;
      case ProgressSection.volumeTrend:
        return Icons.bar_chart_rounded;
      case ProgressSection.macroOverview:
        return Icons.restaurant_rounded;
      case ProgressSection.hydrationTrend:
        return Icons.water_drop_rounded;
      case ProgressSection.oneRmChart:
        return Icons.trending_up_rounded;
      case ProgressSection.exerciseHistory:
        return Icons.history_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<SessionSummary> sessions = ref.watch(finishedSessionsProvider);
    final DashboardStats stats = ref.watch(dashboardStatsProvider);
    final List<WeeklyLoad> weeks = ref.watch(weeklyLoadProvider);
    final List<ProgressSection> order = ref.watch(progressLayoutProvider);
    final AsyncValue<List<Exercise>> exercisesAsync =
        ref.watch(chartExercisesProvider);
    final List<Exercise> exercises = exercisesAsync.maybeWhen(
      data: (List<Exercise> e) => e,
      orElse: () => const <Exercise>[],
    );

    // The chosen exercise can leave the list when the routine is edited.
    final int? exerciseId =
        exercises.any((Exercise e) => e.id == _selectedExerciseId)
            ? _selectedExerciseId
            : (exercises.isEmpty ? null : exercises.first.id);

    Widget bodyFor(ProgressSection section) {
      switch (section) {
        case ProgressSection.weeklyConsistency:
          return _ConsistencyStrip(weeks: weeks, goal: stats.weeklyGoal);
        case ProgressSection.volumeTrend:
          return _VolumeChartCard(sessions: sessions);
        case ProgressSection.macroOverview:
          return const NutritionTrendCard();
        case ProgressSection.hydrationTrend:
          return const HydrationTrendCard();
        case ProgressSection.oneRmChart:
          return _ProgressionCard(
            exercises: exercises,
            selectedId: exerciseId,
            onSelect: (int id) => setState(() => _selectedExerciseId = id),
          );
        case ProgressSection.exerciseHistory:
          return _SessionList(
            sessions: sessions,
            onTap: (SessionSummary s) => showSessionDetailSheet(context, s),
          );
      }
    }

    // buildDefaultDragHandles is off, so outside edit mode this behaves like
    // the plain list it replaced: no long-press drag competing with the
    // charts, the exercise chip strip, or a tap on a session row.
    return ReorderableListView(
      buildDefaultDragHandles: false,
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.paddingOf(context).top + 18,
        20,
        120,
      ),
      onReorder: (int oldIndex, int newIndex) {
        HapticFeedback.selectionClick();
        ref.read(progressLayoutProvider.notifier).reorder(oldIndex, newIndex);
      },
      header: _ProgressHeader(
        stats: stats,
        editing: _editing,
        customised: ref.read(progressLayoutProvider.notifier).isCustomised,
        onToggleEdit: () {
          HapticFeedback.mediumImpact();
          setState(() => _editing = !_editing);
        },
        onReset: () {
          HapticFeedback.mediumImpact();
          ref.read(progressLayoutProvider.notifier).resetToDefault();
        },
      ),
      children: <Widget>[
        for (int i = 0; i < order.length; i++)
          if (_editing)
            _SectionEditRow(
              key: ValueKey<String>(order[i].storageKey),
              index: i,
              section: order[i],
              icon: _iconFor(order[i]),
            )
          else
            Padding(
              key: ValueKey<String>(order[i].storageKey),
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SectionHeader(title: order[i].title),
                  FadeIn(
                    delay: Duration(milliseconds: 100 + i * 40),
                    child: bodyFor(order[i]),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// Title, summary tiles and the Edit Layout control. Pinned above the
/// reorderable sections rather than being one of them - it is the screen's
/// identity, and there is nothing to compare it against.
class _ProgressHeader extends StatelessWidget {
  const _ProgressHeader({
    required this.stats,
    required this.editing,
    required this.customised,
    required this.onToggleEdit,
    required this.onReset,
  });

  final DashboardStats stats;
  final bool editing;
  final bool customised;
  final VoidCallback onToggleEdit;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Progress', style: AppText.display),
                  const SizedBox(height: 4),
                  Text(
                    editing
                        ? 'Drag the sections into the order you want.'
                        : 'Every session you have banked so far.',
                    style: AppText.body,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            GlassIconButton(
              icon: editing ? Icons.check_rounded : Icons.swap_vert_rounded,
              tooltip: editing ? 'Done' : 'Edit layout',
              onTap: onToggleEdit,
            ),
          ],
        ),
        if (editing && customised) ...<Widget>[
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: GhostButton(
              label: 'Reset to default order',
              icon: Icons.restart_alt_rounded,
              onPressed: onReset,
            ),
          ),
        ],
        const SizedBox(height: 22),
        if (!editing) ...<Widget>[
          FadeIn(
            delay: const Duration(milliseconds: 60),
            child: _SummaryGrid(stats: stats),
          ),
          const SizedBox(height: 24),
        ],
      ],
    );
  }
}

/// A section collapsed to a single draggable row while editing.
///
/// The full cards are deliberately not rendered here. Dragging a live
/// fl_chart means re-rasterising it into the drag proxy every frame, which is
/// exactly the per-frame cost this app has been keeping out of scrolling
/// content - and a 200px chart in flight is harder to aim than a compact row.
class _SectionEditRow extends StatelessWidget {
  const _SectionEditRow({
    super.key,
    required this.index,
    required this.section,
    required this.icon,
  });

  final int index;
  final ProgressSection section;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.neonCyan.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.neonCyan.withOpacity(0.22),
                ),
              ),
              child: Icon(icon, size: 18, color: AppColors.neonCyan),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                section.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sora(14, 600),
              ),
            ),
            const SizedBox(width: 8),
            ReorderableDragStartListener(
              index: index,
              child: const Padding(
                // A little slop around the grip so it is comfortable to grab.
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  size: 22,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The All Sessions list, extracted so it can be placed as one section.
class _SessionList extends StatelessWidget {
  const _SessionList({required this.sessions, required this.onTap});

  final List<SessionSummary> sessions;
  final ValueChanged<SessionSummary> onTap;

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) {
      return GlassCard(
        child: Text(
          'Nothing logged yet. Finish a workout and it will show up here '
          'with its volume, duration and set count.',
          style: AppText.caption,
        ),
      );
    }
    return Column(
      children: <Widget>[
        for (final SessionSummary s in sessions)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _HistoryRow(summary: s, onTap: () => onTap(s)),
          ),
      ],
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({required this.stats});

  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _SummaryTile(
            icon: Icons.calendar_month_rounded,
            value: '${stats.totalSessions}',
            label: 'Sessions',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _SummaryTile(
            icon: Icons.scale_rounded,
            value: '${formatVolume(stats.totalVolumeKg)} kg',
            label: 'Total volume',
            accent: AppColors.neonBlue,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _SummaryTile(
            icon: Icons.local_fire_department_rounded,
            value: '${stats.streakWeeks}w',
            label: 'Streak',
            accent: AppColors.neonGreen,
          ),
        ),
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.icon,
    required this.value,
    required this.label,
    this.accent = AppColors.neonCyan,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 17, color: accent),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: sora(17, 700, letterSpacing: -0.5)),
          ),
          const SizedBox(height: 2),
          Text(label, style: AppText.caption),
        ],
      ),
    );
  }
}

class _ConsistencyStrip extends StatelessWidget {
  const _ConsistencyStrip({required this.weeks, required this.goal});

  /// Tall enough for the two labels plus a bar of roughly the old 46px at
  /// the default font scale. It is only a look-and-feel number now - the bar
  /// flexes, so this can no longer be the cause of an overflow.
  static const double _stripHeight = 86;

  /// How much of the bar track a zero-session week still fills, so an empty
  /// week reads as an empty slot rather than as nothing at all. Matches the
  /// 12px floor the fixed-height version used against its 46px maximum.
  static const double _minBarFraction = 0.26;

  final List<WeeklyLoad> weeks;
  final int goal;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Last ${weeks.length} weeks', style: AppText.caption),
          const SizedBox(height: 14),
          SizedBox(
            height: _stripHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: weeks.map((WeeklyLoad w) {
                final double ratio =
                    goal == 0 ? 0 : (w.sessions / goal).clamp(0.0, 1.0);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      children: <Widget>[
                        Text('${w.sessions}', style: AppText.caption),
                        const SizedBox(height: 5),
                        // The bar takes whatever height is left once the two
                        // labels have been measured, instead of adding a
                        // fixed 46px on top of them. That is what keeps the
                        // column inside its box: a bigger font (the app
                        // allows up to 1.15x) shortens the bar rather than
                        // pushing the date label out of the bottom.
                        Expanded(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 0, end: ratio),
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeOutCubic,
                            builder: (BuildContext context, double value,
                                Widget? _) {
                              return FractionallySizedBox(
                                alignment: Alignment.bottomCenter,
                                heightFactor: _minBarFraction +
                                    (1 - _minBarFraction) * value,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: value > 0
                                        ? AppColors.accentGradient
                                        : null,
                                    color: value > 0
                                        ? null
                                        : Colors.white.withOpacity(0.06),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${w.weekStart.day}/${w.weekStart.month}',
                          style: sora(9, 400, color: AppColors.textTertiary),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _VolumeChartCard extends StatelessWidget {
  const _VolumeChartCard({required this.sessions});

  final List<SessionSummary> sessions;

  @override
  Widget build(BuildContext context) {
    // Oldest to newest, last 8 sessions.
    final List<SessionSummary> data =
        sessions.take(8).toList().reversed.toList();

    if (data.isEmpty) {
      return GlassCard(
        child: Text(
          'Volume per session appears here once you finish your first '
          'workout.',
          style: AppText.caption,
        ),
      );
    }

    final double maxVolume = data
        .map((SessionSummary s) => s.volumeKg)
        .fold<double>(0, (double a, double b) => a > b ? a : b);

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 18, 18, 10),
      child: SizedBox(
        height: 190,
        child: BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: maxVolume <= 0 ? 10 : maxVolume * 1.25,
            barTouchData: BarTouchData(enabled: false),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              getDrawingHorizontalLine: (double value) => FlLine(
                color: Colors.white.withOpacity(0.05),
                strokeWidth: 1,
              ),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              leftTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              topTitles: const AxisTitles(),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 26,
                  getTitlesWidget: (double value, TitleMeta meta) {
                    final int index = value.toInt();
                    if (index < 0 || index >= data.length) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        shortDate(data[index].startedAt),
                        style: sora(9, 400, color: AppColors.textTertiary),
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: List<BarChartGroupData>.generate(data.length, (int i) {
              return BarChartGroupData(
                x: i,
                barRods: <BarChartRodData>[
                  BarChartRodData(
                    toY: data[i].volumeKg,
                    width: 14,
                    borderRadius: BorderRadius.circular(6),
                    gradient: const LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: <Color>[AppColors.neonBlue, AppColors.neonCyan],
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _ProgressionCard extends ConsumerWidget {
  const _ProgressionCard({
    required this.exercises,
    required this.selectedId,
    required this.onSelect,
  });

  final List<Exercise> exercises;
  final int? selectedId;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (exercises.isEmpty || selectedId == null) {
      return GlassCard(
        child: Text('Loading your exercises...', style: AppText.caption),
      );
    }

    final AsyncValue<List<ProgressPoint>> seriesAsync =
        ref.watch(progressSeriesProvider(selectedId!));
    final List<ProgressPoint> series = seriesAsync.maybeWhen(
      data: (List<ProgressPoint> p) => p,
      orElse: () => const <ProgressPoint>[],
    );

    final double first =
        series.isEmpty ? 0 : series.first.estimatedOneRm;
    final double last = series.isEmpty ? 0 : series.last.estimatedOneRm;
    final double delta = last - first;

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: exercises.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int i) {
                final Exercise e = exercises[i];
                final bool selected = e.id == selectedId;
                // The same exercise on two days has two histories.
                final bool repeated = exercises.any(
                  (Exercise o) => o.id != e.id && o.nameEn == e.nameEn,
                );
                final String label = repeated
                    ? '${e.nameEn} (${ref.watch(trainingDayProvider(e.dayIndex)).titleEn})'
                    : e.nameEn;
                return GestureDetector(
                  onTap: () => onSelect(e.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: selected ? AppColors.accentGradient : null,
                      color: selected ? null : Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected
                            ? Colors.transparent
                            : AppColors.glassBorder,
                      ),
                    ),
                    child: Text(
                      label,
                      style: sora(
                        11,
                        600,
                        color: selected
                            ? Colors.white
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 18),
          if (series.length < 2)
            SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  series.isEmpty
                      ? 'No completed sets for this exercise yet.'
                      : 'Log this exercise once more to draw the trend.',
                  textAlign: TextAlign.center,
                  style: AppText.caption,
                ),
              ),
            )
          else ...<Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  '${last.toStringAsFixed(1)} kg',
                  style: sora(24, 700, letterSpacing: -1),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'est. 1RM',
                    style: AppText.caption,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: (delta >= 0 ? AppColors.neonGreen : AppColors.danger)
                        .withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} kg',
                    style: sora(
                      11,
                      700,
                      color: delta >= 0
                          ? AppColors.neonGreen
                          : AppColors.danger,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 150,
              child: LineChart(
                LineChartData(
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (double value) => FlLine(
                      color: Colors.white.withOpacity(0.05),
                      strokeWidth: 1,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    leftTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    topTitles: const AxisTitles(),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        interval: (series.length / 4).ceilToDouble(),
                        getTitlesWidget: (double value, TitleMeta meta) {
                          final int index = value.round();
                          if (index < 0 || index >= series.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              shortDate(series[index].date),
                              style: sora(
                                9,
                                400,
                                color: AppColors.textTertiary,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  lineTouchData: LineTouchData(enabled: false),
                  lineBarsData: <LineChartBarData>[
                    LineChartBarData(
                      spots: List<FlSpot>.generate(
                        series.length,
                        (int i) => FlSpot(
                          i.toDouble(),
                          series[i].estimatedOneRm,
                        ),
                      ),
                      isCurved: true,
                      curveSmoothness: 0.28,
                      barWidth: 3,
                      gradient: const LinearGradient(
                        colors: <Color>[
                          AppColors.neonBlue,
                          AppColors.neonCyan,
                        ],
                      ),
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (
                          FlSpot spot,
                          double percent,
                          LineChartBarData bar,
                          int index,
                        ) {
                          return FlDotCirclePainter(
                            radius: 3.5,
                            color: AppColors.neonCyan,
                            strokeWidth: 2,
                            strokeColor: AppColors.bgDeep,
                          );
                        },
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            AppColors.neonBlue.withOpacity(0.28),
                            AppColors.neonBlue.withOpacity(0.0),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryRow extends ConsumerWidget {
  const _HistoryRow({required this.summary, required this.onTap});

  final SessionSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TrainingDay day = ref.watch(trainingDayProvider(summary.dayIndex));
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.neonCyan.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.neonCyan.withOpacity(0.2)),
            ),
            child: Text(
              'D${summary.dayIndex}',
              style: sora(13, 700, color: AppColors.neonCyan),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(day.titleEn, style: sora(13, 600)),
                const SizedBox(height: 2),
                Text(
                  '${friendlyDate(summary.startedAt)} - '
                  '${summary.completedSets} sets - '
                  '${formatDuration(summary.duration)}',
                  style: AppText.caption,
                ),
              ],
            ),
          ),
          Text(
            '${formatVolume(summary.volumeKg)} kg',
            style: sora(13, 700, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
