import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/keyboard_inset.dart';
import '../../core/widgets/neon_button.dart';
import '../../data/db/app_database.dart';
import '../../domain/routine.dart';

/// What the user chose in the exercise sheet.
sealed class ExerciseSheetResult {
  const ExerciseSheetResult();
}

class SaveExercise extends ExerciseSheetResult {
  const SaveExercise(this.draft);

  final ExerciseDraft draft;
}

class ReplaceExercise extends ExerciseSheetResult {
  const ReplaceExercise();
}

class RemoveExercise extends ExerciseSheetResult {
  const RemoveExercise();
}

/// Adds an exercise, or edits [exercise] when one is given. Returns null if
/// dismissed.
Future<ExerciseSheetResult?> showExerciseSheet(
  BuildContext context, {
  Exercise? exercise,
  String title = 'Add exercise',
  String subtitle = 'Type any exercise you like.',
}) =>
    _showSheet<ExerciseSheetResult>(
      context,
      _ExerciseSheet(exercise: exercise, title: title, subtitle: subtitle),
    );

/// Renames a training day. Returns the two names, or null if dismissed.
Future<({String nameEn, String nameAr})?> showDayNameSheet(
  BuildContext context,
  TrainingDay day,
) =>
    _showSheet<({String nameEn, String nameAr})>(context, _DayNameSheet(day));

/// [sheet] is built by the caller, outside the builder: the route re-runs its
/// builder on every keyboard frame, and a new instance each time would rebuild
/// the whole sheet.
Future<T?> _showSheet<T>(BuildContext context, Widget sheet) =>
    showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xCC050A14),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext context) => sheet,
    );

bool _nameFits(String text) =>
    text.trim().isNotEmpty && text.trim().length <= kMaxNameLength;

class _ExerciseSheet extends StatefulWidget {
  const _ExerciseSheet({
    required this.exercise,
    required this.title,
    required this.subtitle,
  });

  final Exercise? exercise;
  final String title;
  final String subtitle;

  @override
  State<_ExerciseSheet> createState() => _ExerciseSheetState();
}

class _ExerciseSheetState extends State<_ExerciseSheet> {
  late final Exercise? _old = widget.exercise;
  late final TextEditingController _name =
      TextEditingController(text: _old?.nameEn ?? '');
  late final TextEditingController _arabic = TextEditingController(
    text: _old != null && _old.hasArabicName ? _old.nameAr : '',
  );
  late int _sets = _old?.defaultSets ?? 3;
  late int _rest = _old?.restSeconds ?? 90;

  @override
  void dispose() {
    _name.dispose();
    _arabic.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_nameFits(_name.text)) return;
    Navigator.of(context).pop(
      SaveExercise(
        ExerciseDraft(
          nameEn: _name.text,
          nameAr: _arabic.text,
          sets: _sets,
          restSeconds: _rest,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: widget.title,
      subtitle: widget.subtitle,
      children: <Widget>[
        _NameField(
          controller: _name,
          hint: 'Exercise name',
          // Editing often means only the sets or rest, so the keyboard waits
          // for a tap there.
          autofocus: _old == null,
        ),
        const SizedBox(height: 10),
        _NameField(
          controller: _arabic,
          hint: 'Arabic name (optional)',
          arabic: true,
          onSubmitted: _submit,
        ),
        const SizedBox(height: 10),
        _Stepper(
          label: 'Sets',
          value: '$_sets',
          onLess: _sets > kMinSets ? () => setState(() => _sets--) : null,
          onMore: _sets < kMaxSets ? () => setState(() => _sets++) : null,
        ),
        const SizedBox(height: 10),
        _Stepper(
          label: 'Rest',
          value: '$_rest s',
          onLess: _rest > kMinRestSeconds
              ? () => setState(
                    () => _rest = (_rest - kRestStepSeconds)
                        .clamp(kMinRestSeconds, kMaxRestSeconds),
                  )
              : null,
          onMore: _rest < kMaxRestSeconds
              ? () => setState(
                    () => _rest = (_rest + kRestStepSeconds)
                        .clamp(kMinRestSeconds, kMaxRestSeconds),
                  )
              : null,
        ),
        const SizedBox(height: 16),
        _SaveButton(
          label: _old == null ? 'ADD EXERCISE' : 'SAVE',
          name: _name,
          onPressed: _submit,
        ),
        if (_old != null) ...<Widget>[
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: GhostButton(
                  label: 'Replace',
                  icon: Icons.swap_horiz_rounded,
                  onPressed: () =>
                      Navigator.of(context).pop(const ReplaceExercise()),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GhostButton(
                  label: 'Remove',
                  icon: Icons.remove_circle_outline_rounded,
                  color: AppColors.danger,
                  onPressed: () =>
                      Navigator.of(context).pop(const RemoveExercise()),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _DayNameSheet extends StatefulWidget {
  const _DayNameSheet(this.day);

  final TrainingDay day;

  @override
  State<_DayNameSheet> createState() => _DayNameSheetState();
}

class _DayNameSheetState extends State<_DayNameSheet> {
  late final TextEditingController _name =
      TextEditingController(text: widget.day.titleEn);
  late final TextEditingController _arabic = TextEditingController(
    text: widget.day.hasArabicName ? widget.day.titleAr : '',
  );

  @override
  void dispose() {
    _name.dispose();
    _arabic.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_nameFits(_name.text)) return;
    Navigator.of(context).pop((nameEn: _name.text, nameAr: _arabic.text));
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: 'Rename day',
      subtitle: 'Past workouts of this day show the new name too.',
      children: <Widget>[
        _NameField(controller: _name, hint: 'Day name', autofocus: true),
        const SizedBox(height: 10),
        _NameField(
          controller: _arabic,
          hint: 'Arabic name (optional)',
          arabic: true,
          onSubmitted: _submit,
        ),
        const SizedBox(height: 16),
        _SaveButton(label: 'SAVE', name: _name, onPressed: _submit),
      ],
    );
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return KeyboardInset(
      child: GlassCard(
        radius: 28,
        opaque: true,
        highlighted: true,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: AppText.title),
              const SizedBox(height: 4),
              Text(subtitle, style: AppText.caption),
              const SizedBox(height: 16),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    required this.hint,
    this.autofocus = false,
    this.arabic = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final bool autofocus;
  final bool arabic;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.glassFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        textCapitalization: TextCapitalization.words,
        textInputAction:
            onSubmitted == null ? TextInputAction.next : TextInputAction.done,
        onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
        inputFormatters: <TextInputFormatter>[
          LengthLimitingTextInputFormatter(kMaxNameLength),
        ],
        style: arabic
            ? cairo(15, 500, color: AppColors.textPrimary)
            : sora(15, 600),
        cursorColor: AppColors.neonCyan,
        decoration: InputDecoration(
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          hintText: hint,
          hintStyle: sora(14, 500, color: AppColors.textTertiary),
        ),
      ),
    );
  }
}

/// Follows the name field by itself, so typing does not rebuild the sheet.
class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.label,
    required this.name,
    required this.onPressed,
  });

  final String label;
  final TextEditingController name;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: name,
      builder: (BuildContext context, TextEditingValue value, _) => NeonButton(
        label: label,
        height: 48,
        icon: Icons.check_rounded,
        enabled: _nameFits(value.text),
        onPressed: onPressed,
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onLess,
    required this.onMore,
  });

  final String label;
  final String value;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tooltip, VoidCallback? onTap) =>
        IconButton(
          icon: Icon(icon, size: 20),
          tooltip: tooltip,
          color: AppColors.neonCyan,
          disabledColor: AppColors.textTertiary,
          onPressed: onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap();
                },
        );

    return Container(
      padding: const EdgeInsets.only(left: 14, right: 4),
      decoration: BoxDecoration(
        color: AppColors.glassFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: sora(14, 600))),
          button(Icons.remove_rounded, 'Less ${label.toLowerCase()}', onLess),
          SizedBox(
            width: 64,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: sora(14, 700),
            ),
          ),
          button(Icons.add_rounded, 'More ${label.toLowerCase()}', onMore),
        ],
      ),
    );
  }
}
