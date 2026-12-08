part of '../chat_items.dart';

/// Copy, and Retry on the latest answer, at the end of each answer: shown
/// while the answer is under the mouse, or one of them has the keyboard, and
/// kept in the layout while hidden so nothing below moves.
class _AnswerActions extends StatefulWidget {
  const new(this.ask, this.latest, this.vm, {this.sentAt, this.endedAt, this.end, this.by});

  /// The answer's end: which connection and model answered it, and why.
  final TurnSummary? by;

  /// Where the answer ends, to fork the conversation from.
  final int? end;

  /// When the message went and when the answer finished: how long it took.
  final DateTime? sentAt, endedAt;

  /// The index of the message this answers.
  final int ask;
  final bool latest;
  final ChatViewModel vm;

  @override
  State<_AnswerActions> createState() => _AnswerActionsState();
}

class _AnswerActionsState extends State<_AnswerActions> {
  bool _focused = false;

  int get ask => widget.ask;
  bool get latest => widget.latest;
  ChatViewModel get vm => widget.vm;
  DateTime? get sentAt => widget.sentAt;
  DateTime? get endedAt => widget.endedAt;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _hoveredAnswer,
    builder: (context, hovered, row) => AnimatedOpacity(
      opacity: hovered == ask || _focused ? 1 : 0,
      duration: const Duration(milliseconds: 120),
      // Still there for a screen reader and the keyboard.
      alwaysIncludeSemantics: true,
      child: row,
    ),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (on) => setState(() => _focused = on),
      child: _row(context),
    ),
  );

  Widget _row(BuildContext context) => Row(
    children: [
      _IconAction(
        icon: AshlarIconsRoundedStroke.copy,
        label: 'Copy answer',
        onPressed: () => copyWithToast(context, vm, vm.answerAfter(ask)),
      ),
      // The answer quoted in the next message, as a reply to it.
      _IconAction(
        icon: AshlarIconsRoundedStroke.reply,
        label: 'Reply',
        onPressed: () => vm.comment(vm.answerAfter(ask)),
      ),
      if (widget.end case final end?)
        _IconAction(
          icon: AshlarIconsRoundedStroke.gitFork,
          label: 'Fork: a new thread from here',
          onPressed: () async {
            final id = await vm.fork(end);
            if (id != null && context.mounted) context.go('/s/$id');
          },
        ),
      if (latest)
        _IconAction(
          icon: AshlarIconsRoundedStroke.refreshCw,
          label: 'Retry',
          onPressed: vm.busy ? null : vm.retry,
        ),
      if ((sentAt, endedAt) case (final from?, final to?) when !to.isBefore(from))
        Padding(
          padding: const .only(left: 8),
          child: Tooltip(
            message: 'Sent ${fullTime(from)}\nAnswered ${fullTime(to)}',
            child: Text(
              'Took ${tookLabel(to.difference(from))}',
              style: AshlarTheme.of(context).text.xs
                  .copyWith(color: AshlarTheme.of(context).colors.mutedForeground),
            ),
          ),
        ),
      if (widget.by case TurnSummary(engineId: final id?) && final by) _answeredBy(context, id, by),
    ],
  );

  /// Which connection and model answered, its logo in its maker's color;
  /// why it was the one, a hover away.
  Widget _answeredBy(BuildContext context, String id, TurnSummary by) {
    final t = AshlarTheme.of(context);
    final name = vm.connectionName(id) ?? 'A connection no longer set up';
    final model = by.model == null ? null : modelLabel(by.model!);
    return Padding(
      padding: const .only(left: 10),
      child: Tooltip(
        message: [
          'Answered by $name${model == null ? '' : ', $model'}',
          if (by.effort case final e?) 'Effort: $e',
          if (by.why case final why?) 'Why: $why',
          ...answerCost(by),
        ].join('\n'),
        child: Row(
          mainAxisSize: .min,
          spacing: 5,
          children: [
            ConnectionLogo(id, size: 13, brand: true),
            Text(
              model == null ? name : '$name · $model',
              style: t.text.xs.copyWith(color: t.colors.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}

/// What an answer took and cost, as measured or as its connection reported
/// it; a figure nobody measured is left out, never guessed.
List<String> answerCost(TurnSummary by) => [
  if (by.costUsd case final usd? when usd > 0)
    'At API prices: \$${usd.toStringAsFixed(usd < 1 ? 3 : 2)}',
  if (by.windowShare case final share?)
    'Used ${share < .005 ? 'under 1%' : '${(share * 100).round()}%'} of the 5-hour window',
];

/// "4s", "1m 5s", "1h 2m": how long, as a person says it.
String tookLabel(Duration d) {
  final s = d.inSeconds;
  if (s < 1) return 'under a second';
  if (s < 60) return '${s}s';
  if (d.inHours < 1) return '${d.inMinutes}m${s % 60 == 0 ? '' : ' ${s % 60}s'}';
  return '${d.inHours}h${d.inMinutes % 60 == 0 ? '' : ' ${d.inMinutes % 60}m'}';
}

/// "10:42 PM" today, "Oct 12" this year, "Oct 12, 2025" before.
String shortWhen(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  if (t.year == n.year && t.month == n.month && t.day == n.day) {
    return clock(t);
  }
  return t.year == n.year
      ? '${months[t.month - 1]} ${t.day}'
      : '${months[t.month - 1]} ${t.day}, ${t.year}';
}

/// "Tue, Nov 3, 2026 at 10:42:05 PM".
String fullTime(DateTime t) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${days[t.weekday - 1]}, ${months[t.month - 1]} ${t.day}, ${t.year} at '
      '${clock(t, seconds: true)}';
}

class _IconAction extends StatelessWidget {
  const new({required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Button(
      variant: .ghost,
      size: .iconSm,
      semanticLabel: label,
      onPressed: onPressed,
      child: AshlarIcon(icon, size: 14),
    ),
  );
}

class _Notice extends StatelessWidget {
  const new(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    return Text(text, style: t.text.sm.copyWith(color: t.colors.mutedForeground));
  }
}
