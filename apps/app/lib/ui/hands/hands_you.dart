import 'dart:async';
import 'dart:math' as math;

import 'package:ashlar_icons/ashlar_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/repositories/hands_repository.dart';
import '../../domain/hands.dart';
import '../core/ashlar/input.dart';
import '../core/ashlar/pressable.dart';
import '../core/ashlar/theme.dart';

/// The person, while Hands works: one small orb in the bottom right corner
/// that moves with their voice, and nothing else of theirs on screen (the
/// owner, 2026-12-16, boards design/board/hands-you and hands-v3). Pointed at,
/// their last words come up beside it with Edit, Add more and Say again under
/// them, and a short column rises out of it: the microphone, saying it again,
/// and the marker. The marker opens its colors in a row and its kinds in a
/// column. Typing is a field that grows with what is typed, and closes on Esc,
/// on a click elsewhere, or on its own x.
class HandsYou extends StatefulWidget {
  const HandsYou({super.key, required this.hands, required this.onSize, required this.onKeys});
  final HandsRepository hands;

  /// Its size, each time what is in it changes: the window follows, kept in the corner.
  final ValueChanged<Size> onSize;

  /// It needs the keyboard, to type in.
  final VoidCallback onKeys;

  static const orb = 46.0;

  /// Helmy's own colors, for everything here (the owner: "the blue is off").
  static const red = Color(0xFFE2452C);
  static const cream = Color(0xFFF6EAD9);

  @override
  State<HandsYou> createState() => _HandsYouState();
}

/// Glass, as far as a window can have it: his black, a little see-through, a thin light edge.
const _glass = Color(0xD916161A);
const _edge = Color(0x47FFFFFF);
const _white = Color(0xFFF4F2EE);

/// One tool in the column.
typedef _Item = ({IconData icon, String label, VoidCallback? press});

/// What the field is for.
enum _Typing { no, edit, add }

class _HandsYouState extends State<HandsYou> with SingleTickerProviderStateMixin {
  final _card = GlobalKey();
  final _text = TextEditingController();
  final _focus = FocusNode();
  late final _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _over = false, _marker = false;
  _Typing _typing = .no;

  /// What was typed when the field closed by a click elsewhere: there again next time.
  String _draft = '';
  Timer? _leaving;
  Size? _told;

  HandsRepository get hands => widget.hands;

  @override
  void initState() {
    super.initState();
    hands.addListener(_changed);
    // A click anywhere else takes the keyboard away: the field closes, the words kept.
    _focus.addListener(() {
      if (!_focus.hasFocus && _typing != .no) _close(keep: true);
    });
    _changed();
  }

  @override
  void dispose() {
    hands.removeListener(_changed);
    _leaving?.cancel();
    _wave.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    final moving = hands.speaking || hands.hearing.isNotEmpty;
    if (moving && !_wave.isAnimating) unawaited(_wave.repeat());
    if (!moving && _wave.isAnimating) _wave.stop();
    if (mounted) setState(() {});
  }

  void _measure() {
    if (!mounted) return;
    final raw = _card.currentContext?.size;
    if (raw == null) return;
    // Whole points: an animation's sub-pixel steps are not each a resize.
    final size = Size(raw.width.ceilToDouble(), raw.height.ceilToDouble());
    if (size == _told) return;
    _told = size;
    widget.onSize(size);
  }

  void _enter() {
    _leaving?.cancel();
    if (!_over) setState(() => _over = true);
  }

  /// Not at once: moving from the orb to a tool must not close them.
  void _exit() {
    _leaving?.cancel();
    _leaving = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      setState(() {
        _over = false;
        // The marker's pickers stay while it is in the hand.
        _marker = _marker && hands.tool != null;
      });
    });
  }

  /// Their last words, as heard.
  HandsLine? get _lastYou {
    for (final l in hands.lines.reversed) {
      if (l.who == .you || l.who == .aside) return l;
    }
    return null;
  }

  void _type(_Typing why) {
    final last = _lastYou;
    setState(() {
      _typing = why;
      _text.text = why == .edit ? last?.text ?? '' : _draft;
    });
    widget.onKeys();
  }

  void _close({bool keep = false}) {
    if (!mounted) return;
    setState(() {
      _draft = keep && _typing == .add ? _text.text : '';
      _typing = .no;
      _text.clear();
    });
  }

  void _send(String text) {
    if (text.trim().isEmpty) return _close();
    unawaited(_typing == .edit ? hands.fix(text) : hands.tell(text));
    _draft = '';
    _close();
  }

  void _putDown() {
    hands.pick(null);
    setState(() => _marker = false);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final drawing = hands.tool != null;
    final open = _over && _typing == .no;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _typing != .no ? _close() : _putDown(),
      },
      child: OverflowBox(
        alignment: .bottomRight,
        minWidth: 0,
        maxWidth: double.infinity,
        minHeight: 0,
        maxHeight: double.infinity,
        child: NotificationListener<SizeChangedLayoutNotification>(
          // Every change of its size, an animation's frames too, goes to its window: measured only
          // when it rebuilt, the window kept an old size and cut it off (the owner, 2026-12-16).
          onNotification: (_) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
            return false;
          },
          child: SizeChangedLayoutNotifier(
            child: MouseRegion(
              onEnter: (_) => _enter(),
              onHover: (_) => _enter(),
              onExit: (_) => _exit(),
              child: Container(
                key: _card,
                // Room for the shadows, and for the field's x above it.
                padding: const .fromLTRB(16, 18, 14, 14),
                child: _typing != .no
                    ? _field(context)
                    : Column(
                        mainAxisSize: .min,
                        crossAxisAlignment: .end,
                        spacing: 10,
                        children: [
                          if (_marker || drawing) _kinds() else if (open) _tools(),
                          Row(
                            mainAxisSize: .min,
                            spacing: 10,
                            children: [
                              if (_marker || drawing)
                                _colorsAndDone(context)
                              else if (open)
                                _words(context),
                              _orb(),
                            ],
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color get _ink => Color(0xFF000000 | int.parse(hands.color.substring(1), radix: 16));

  /// The orb: its bars move with their voice; it is the marker, in its color, while they draw.
  Widget _orb() {
    final tool = hands.tool;
    final off = !hands.listening;
    final light = _ink.computeLuminance() > .5;
    return Pressable(
      // On the orb, the marker is put down; else it opens what it has.
      onPressed: () => tool != null ? _putDown() : _enter(),
      semanticLabel: tool != null ? 'Put the marker down' : 'You',
      builder: (context, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: HandsYou.orb,
        height: HandsYou.orb,
        decoration: BoxDecoration(
          shape: .circle,
          color: tool != null ? _ink : _glass.withValues(alpha: _over || hands.speaking ? .9 : .62),
          border: Border.all(color: _edge, width: .5),
          boxShadow: const [
            BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
          ],
        ),
        alignment: .center,
        child: tool != null
            ? SizedBox.square(
                dimension: 22,
                child: CustomPaint(painter: _Scribble(light ? const Color(0xFF16161A) : _white)),
              )
            : off
            ? const AshlarIcon(
                AshlarIconsRoundedStroke.microphoneOff,
                size: 19,
                color: Color(0xB3FFFFFF),
              )
            : AnimatedBuilder(
                animation: _wave,
                builder: (context, _) => CustomPaint(
                  size: const Size(22, 20),
                  painter: _Bars(_wave.isAnimating ? _wave.value : null),
                ),
              ),
      ),
    );
  }

  /// The short column: only what has no other home. Stop and closing are on Helmy; typing
  /// and fixing are on their words.
  Widget _tools() {
    final last = _lastYou;
    final said = last != null && last.text.isNotEmpty;
    final items = <_Item>[
      (
        icon: hands.listening
            ? AshlarIconsRoundedStroke.microphone
            : AshlarIconsRoundedStroke.microphoneOff,
        label: hands.listening ? 'Stop listening' : 'Listen',
        press: () => unawaited(hands.listen(on: !hands.listening)),
      ),
      (
        icon: AshlarIconsRoundedStroke.reload,
        label: 'Say it again',
        press: said ? () => unawaited(hands.again()) : null,
      ),
    ];
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .end,
      spacing: 6,
      children: [
        for (final (i, t) in items.indexed)
          _Rise(
            key: ValueKey(t.label),
            order: items.length - i + 1,
            child: _Tool(
              icon: AshlarIcon(t.icon, size: 18, color: _white),
              label: t.label,
              onPressed: t.press,
            ),
          ),
        _Rise(
          key: const ValueKey('marker'),
          order: 1,
          child: _Tool(
            icon: const SizedBox.square(
              dimension: 18,
              child: CustomPaint(painter: _Scribble(_white)),
            ),
            label: 'Marker',
            onPressed: () => setState(() => _marker = true),
          ),
        ),
      ],
    );
  }

  /// The marker's kinds, in a column over the orb.
  Widget _kinds() => Container(
    padding: const .all(4),
    margin: const .only(right: 2),
    decoration: BoxDecoration(
      color: _glass,
      borderRadius: .circular(26),
      border: Border.all(color: _edge, width: .5),
      boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6))],
    ),
    child: Column(
      mainAxisSize: .min,
      spacing: 2,
      children: [
        for (final k in HandsTool.values)
          _Kind(
            kind: k,
            on: hands.tool == k,
            onPressed: () => hands.pick(hands.tool == k ? null : k),
          ),
      ],
    ),
  );

  /// The marker's colors in a row beside the orb, and while drawing, the way out.
  Widget _colorsAndDone(BuildContext context) {
    final t = AshlarTheme.of(context);
    return Row(
      mainAxisSize: .min,
      spacing: 10,
      children: [
        if (hands.tool != null)
          Pressable(
            onPressed: _putDown,
            semanticLabel: 'Done drawing',
            builder: (context, s) => Container(
              padding: const .symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: s.hovered ? const Color(0xFFFFF3E3) : HandsYou.cream,
                borderRadius: .circular(999),
                boxShadow: const [
                  BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 5)),
                ],
              ),
              child: Text(
                'Done drawing',
                style: t.text.sm.copyWith(color: const Color(0xFF16161A), fontWeight: .w700),
              ),
            ),
          ),
        Container(
          padding: const .all(7),
          decoration: BoxDecoration(
            color: _glass,
            borderRadius: .circular(999),
            border: Border.all(color: _edge, width: .5),
            boxShadow: const [
              BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
            ],
          ),
          child: Row(
            mainAxisSize: .min,
            spacing: 9,
            children: [
              for (final c in handsColors)
                Pressable(
                  onPressed: () {
                    hands.paintWith(c);
                    if (hands.tool == null) hands.pick(.pen);
                  },
                  semanticLabel: 'Color $c',
                  builder: (context, _) => Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Color(0xFF000000 | int.parse(c.substring(1), radix: 16)),
                      shape: .circle,
                      border: Border.all(
                        color: hands.color == c ? _white : const Color(0x80FFFFFF),
                        width: hands.color == c ? 2.5 : 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Their last words, beside the orb, while it is pointed at, with what can be done to them.
  Widget _words(BuildContext context) {
    final t = AshlarTheme.of(context);
    final last = _lastYou;
    final text = hands.hearing.isNotEmpty ? hands.hearing : last?.text ?? '';
    final aside = hands.hearing.isEmpty && last?.who == .aside;
    final said = last != null && last.text.isNotEmpty && hands.hearing.isEmpty;
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const .fromLTRB(16, 11, 12, 10),
      decoration: BoxDecoration(
        color: _glass,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(18),
          topRight: Radius.circular(18),
          bottomLeft: Radius.circular(18),
          bottomRight: Radius.circular(6),
        ),
        border: Border.all(color: _edge, width: .5),
        boxShadow: const [
          BoxShadow(color: Color(0x38000000), blurRadius: 24, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 9,
        children: [
          Text(
            text.isEmpty
                ? hands.listening
                      ? 'Say what you want done.'
                      : 'Turn the microphone on, or type it.'
                : aside
                ? '${last!.why}: $text'
                : text,
            style: t.text.base.copyWith(
              color: text.isEmpty || aside ? const Color(0xB3FFFFFF) : _white,
              fontStyle: aside ? .italic : null,
              fontWeight: .w500,
              height: 1.3,
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (aside)
                _Act(
                  icon: AshlarIconsRoundedStroke.send,
                  label: 'It was for Hands',
                  onPressed: () => unawaited(hands.sendAside(last!)),
                )
              else if (said)
                _Act(
                  icon: AshlarIconsRoundedStroke.squarePen,
                  label: 'Edit',
                  onPressed: () => _type(.edit),
                ),
              _Act(
                icon: AshlarIconsRoundedStroke.plus,
                label: said ? 'Add more' : 'Type',
                onPressed: () => _type(.add),
              ),
              if (said && !aside)
                _Act(
                  icon: AshlarIconsRoundedStroke.reload,
                  label: 'Say again',
                  onPressed: () => unawaited(hands.again()),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Typing: black glass, his cream for the words, his red to send. It grows with what is
  /// typed; Esc, a click elsewhere or its x close it.
  Widget _field(BuildContext context) {
    final t = AshlarTheme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: HandsYou.orb, end: 440),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, w, child) => w < 300
          ? Container(
              width: w,
              height: HandsYou.orb + 2,
              decoration: BoxDecoration(
                color: _glass,
                borderRadius: .circular(24),
                border: Border.all(color: _edge, width: .5),
              ),
            )
          : SizedBox(width: w, child: child),
      child: Stack(
        clipBehavior: .none,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: HandsYou.orb + 2),
            padding: const .fromLTRB(18, 6, 7, 6),
            decoration: BoxDecoration(
              color: _glass,
              borderRadius: .circular(24),
              border: Border.all(color: _edge, width: .5),
              boxShadow: const [
                BoxShadow(color: Color(0x47000000), blurRadius: 22, offset: Offset(0, 8)),
              ],
            ),
            child: Row(
              crossAxisAlignment: .end,
              spacing: 8,
              children: [
                Expanded(
                  child: Padding(
                    padding: const .only(bottom: 6),
                    child: Input(
                      controller: _text,
                      focusNode: _focus,
                      autofocus: true,
                      decorated: false,
                      minLines: 1,
                      maxLines: 8,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.send,
                      style: t.text.base.copyWith(color: HandsYou.cream, height: 1.35),
                      placeholder: _typing == .edit ? 'What you meant' : 'Tell Helmy…',
                      semanticLabel: _typing == .edit
                          ? 'Fix what Hands heard'
                          : 'Tell Hands what to do',
                      onSubmitted: _send,
                    ),
                  ),
                ),
                Padding(
                  padding: const .only(bottom: 10),
                  child: Text(
                    'esc',
                    style: t.text.xs.copyWith(color: const Color(0x73F6EAD9), fontWeight: .w600),
                  ),
                ),
                Pressable(
                  onPressed: () => _send(_text.text),
                  semanticLabel: 'Send',
                  builder: (context, _) => Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(color: HandsYou.red, shape: .circle),
                    alignment: .center,
                    child: const AshlarIcon(
                      AshlarIconsRoundedStroke.arrowUp,
                      size: 16,
                      color: _white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Its x, on its corner, as Helmy's is on his.
          Positioned(
            right: -6,
            top: -20,
            child: HandsCornerX(semanticLabel: 'Stop typing', onPressed: _close),
          ),
        ],
      ),
    );
  }
}

/// A tool rising out of the orb, the nearest first.
class _Rise extends StatelessWidget {
  const _Rise({super.key, required this.order, required this.child});
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: 150 + order * 40),
    curve: Curves.easeOutCubic,
    builder: (context, v, child) => Opacity(
      opacity: v,
      child: Transform.translate(offset: Offset(0, (1 - v) * 16), child: child),
    ),
    child: child,
  );
}

/// A small round x on a corner: Helmy's helmet's, and the field's.
class HandsCornerX extends StatelessWidget {
  const HandsCornerX({super.key, required this.semanticLabel, required this.onPressed});
  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    semanticLabel: semanticLabel,
    builder: (context, s) => Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: s.hovered ? const Color(0xF0262630) : const Color(0xE016161A),
        shape: .circle,
        border: Border.all(color: const Color(0x59FFFFFF), width: .5),
        boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      alignment: .center,
      child: const AshlarIcon(AshlarIconsRoundedStroke.x, size: 12, color: _white),
    ),
  );
}

/// An action under their words.
class _Act extends StatelessWidget {
  const _Act({required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    semanticLabel: label,
    builder: (context, s) => Container(
      padding: const .symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Color(s.hovered ? 0x33FFFFFF : 0x1FFFFFFF),
        borderRadius: .circular(999),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: 5,
        children: [
          AshlarIcon(icon, size: 13, color: _white),
          Text(
            label,
            style: AshlarTheme.of(context).text.xs.copyWith(color: _white, fontWeight: .w600),
          ),
        ],
      ),
    ),
  );
}

/// One of the marker's kinds.
class _Kind extends StatelessWidget {
  const _Kind({required this.kind, required this.on, required this.onPressed});
  final HandsTool kind;
  final bool on;
  final VoidCallback onPressed;

  static const _names = {
    HandsTool.pen: 'Pen',
    HandsTool.highlight: 'Highlighter',
    HandsTool.circle: 'Circle',
    HandsTool.arrow: 'Arrow',
    HandsTool.box: 'Box',
    HandsTool.erase: 'Rubber',
  };

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    semanticLabel: _names[kind]!,
    builder: (context, s) => Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: on
            ? const Color(0x2EFFFFFF)
            : s.hovered
            ? const Color(0x17FFFFFF)
            : null,
        shape: .circle,
      ),
      alignment: .center,
      child: SizedBox.square(dimension: 20, child: CustomPaint(painter: _KindPainter(kind))),
    ),
  );
}

class _KindPainter extends CustomPainter {
  const _KindPainter(this.kind);
  final HandsTool kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Paint()
      ..color = _white
      ..style = .stroke
      ..strokeWidth = 1.8
      ..strokeCap = .round
      ..strokeJoin = .round;
    switch (kind) {
      case HandsTool.pen:
        canvas.drawPath(
          Path()
            ..moveTo(w * .12, h * .78)
            ..cubicTo(w * .35, h * .72, w * .45, h * .35, w * .62, h * .3)
            ..quadraticBezierTo(w * .8, h * .25, w * .88, h * .3),
          p,
        );
      case HandsTool.highlight:
        canvas
          ..drawLine(
            Offset(w * .12, h * .62),
            Offset(w * .88, h * .62),
            Paint()
              ..color = const Color(0x8CF5C451)
              ..strokeWidth = 7,
          )
          ..drawLine(Offset(w * .12, h * .62), Offset(w * .88, h * .62), p);
      case HandsTool.circle:
        canvas.drawOval(Rect.fromLTRB(w * .08, h * .22, w * .92, h * .78), p);
      case HandsTool.arrow:
        canvas.drawPath(
          Path()
            ..moveTo(w * .15, h * .85)
            ..lineTo(w * .85, h * .15)
            ..moveTo(w * .45, h * .15)
            ..lineTo(w * .85, h * .15)
            ..lineTo(w * .85, h * .55),
          p,
        );
      case HandsTool.box:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(w * .12, h * .25, w * .88, h * .75),
            const Radius.circular(2.5),
          ),
          p,
        );
      case HandsTool.erase:
        canvas.drawPath(
          Path()
            ..moveTo(w * .3, h * .82)
            ..lineTo(w * .88, h * .82)
            ..moveTo(w * .18, h * .62)
            ..lineTo(w * .55, h * .22)
            ..lineTo(w * .82, h * .48)
            ..lineTo(w * .48, h * .82)
            ..lineTo(w * .32, h * .82)
            ..close(),
          p,
        );
    }
  }

  @override
  bool shouldRepaint(_KindPainter old) => old.kind != kind;
}

/// The marker's mark: a scribble (the owner's board: the pen read as "edit").
class _Scribble extends CustomPainter {
  const _Scribble(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawPath(
      Path()
        ..moveTo(w * .1, h * .72)
        ..cubicTo(w * .22, h * .45, w * .32, h * .2, w * .42, h * .32)
        ..cubicTo(w * .5, h * .42, w * .3, h * .78, w * .42, h * .8)
        ..cubicTo(w * .55, h * .82, w * .62, h * .35, w * .72, h * .38)
        ..cubicTo(w * .82, h * .42, w * .72, h * .68, w * .8, h * .7)
        ..quadraticBezierTo(w * .86, h * .72, w * .92, h * .62),
      Paint()
        ..color = color
        ..style = .stroke
        ..strokeWidth = 1.9
        ..strokeCap = .round
        ..strokeJoin = .round,
    );
  }

  @override
  bool shouldRepaint(_Scribble old) => old.color != color;
}

/// One tool in the column: a small glass circle, its name to its left when pointed at.
class _Tool extends StatefulWidget {
  const _Tool({required this.icon, required this.label, required this.onPressed});
  final Widget icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  State<_Tool> createState() => _ToolState();
}

class _ToolState extends State<_Tool> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final off = widget.onPressed == null;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Row(
        mainAxisSize: .min,
        spacing: 8,
        children: [
          AnimatedOpacity(
            opacity: _over ? 1 : 0,
            duration: const Duration(milliseconds: 120),
            child: Container(
              padding: const .symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: _glass, borderRadius: .circular(8)),
              child: Text(
                widget.label,
                style: t.text.xs.copyWith(color: _white, fontWeight: .w600),
              ),
            ),
          ),
          Pressable(
            onPressed: widget.onPressed,
            semanticLabel: widget.label,
            builder: (context, _) => Container(
              width: 40,
              height: 40,
              margin: const .symmetric(horizontal: 3),
              decoration: BoxDecoration(
                shape: .circle,
                color: _glass.withValues(alpha: _over ? .95 : .82),
                border: Border.all(color: _edge, width: .5),
                boxShadow: const [
                  BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4)),
                ],
              ),
              alignment: .center,
              child: Opacity(opacity: off ? .35 : 1, child: widget.icon),
            ),
          ),
        ],
      ),
    );
  }
}

/// The orb's bars: still at rest, moving with the voice ([t] 0 to 1, or null when still).
class _Bars extends CustomPainter {
  const _Bars(this.t);
  final double? t;

  @override
  void paint(Canvas canvas, Size size) {
    const heights = [.45, .75, 1.0, .65, .4];
    final p = Paint()
      ..color = _white.withValues(alpha: .9)
      ..strokeWidth = 3
      ..strokeCap = .round;
    final gap = size.width / heights.length;
    for (var i = 0; i < heights.length; i++) {
      final live = t == null
          ? 1.0
          : .45 + .55 * (.5 + .5 * math.sin((t! * 2 + i * .27) * math.pi * 2));
      final h = math.max(3.0, size.height * heights[i] * (t == null ? .55 : live));
      final x = gap * (i + .5);
      canvas.drawLine(Offset(x, size.height / 2 - h / 2), Offset(x, size.height / 2 + h / 2), p);
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.t != t;
}
