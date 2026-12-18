import 'dart:async';
import 'dart:io';

import 'package:ashlar_icons/ashlar_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/repositories/hands_repository.dart';
import '../core/ashlar/button.dart';
import '../core/ashlar/pressable.dart';
import '../core/ashlar/theme.dart';
import 'hands_drawings.dart';
import 'hands_you.dart';

/// Helmy, in the corner of the screen, while Hands works: his head, and one
/// short, large line beside it (the owner, 2026-12-16, board
/// design/board/hands-ef: "larger, shorter and straight forward", no bar).
/// His line is only ever his: what the person says is at their orb (HandsYou).
/// Pointed at, three chips come under it (what runs, how much of the plan is
/// used, how to stop: board hands-you 6B), and they open into the whole card
/// (6A), with a way to the connections page.
class HandsBar extends StatefulWidget {
  const HandsBar({
    super.key,
    required this.hands,
    required this.onSize,
    required this.onDrag,
    required this.onFix,
    this.onConnections,
    this.shortcut = '',
    this.left = false,
  });
  final HandsRepository hands;

  /// Its size, each time what is in it changes.
  final ValueChanged<Size> onSize;

  /// He is being dragged.
  final VoidCallback onDrag;

  /// Opens the system's pane for a permission (HandsLine.code).
  final ValueChanged<String> onFix;

  /// Opens Helmy at its connections page.
  final VoidCallback? onConnections;
  final String shortcut;

  /// He sits on the left of the screen: his line goes to his right.
  final bool left;

  /// The widest his line gets.
  static const lineWidth = 380.0;

  /// His head.
  static const head = 64.0;

  /// How long a person takes to read [text]: about 230 words a minute, and a moment to
  /// look up, never under 2.5 seconds nor over 20.
  static Duration readingTime(String text) {
    final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    return Duration(milliseconds: (1200 + words * 260).clamp(2500, 20000));
  }

  @override
  State<HandsBar> createState() => _HandsBarState();
}

const _glass = Color(0xC4181820);
const _edge = Color(0x47FFFFFF);
const _white = Color(0xFFF4F2EE);

class _HandsBarState extends State<HandsBar> {
  final _card = GlobalKey();
  bool _hover = false, _more = false;

  /// How far back through what he said the person has gone: 0 is the latest.
  int _back = 0, _count = 0;

  /// What his bubble last said, and until when it stays up: as long as a person takes to
  /// read it (the owner, 2026-12-16: "Helmy doesn't have to seem like talking all the time").
  String? _heard;
  Timer? _quiet;
  bool _talking = false;
  Timer? _leaving;
  Size? _told;

  /// It just finished: thumbs up for a moment.
  HandsState? _was;
  Timer? _done;

  HandsRepository get hands => widget.hands;

  @override
  void dispose() {
    _done?.cancel();
    _leaving?.cancel();
    _quiet?.cancel();
    super.dispose();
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

  /// Working, then not, with something said: done.
  void _watchDone() {
    final now = hands.state;
    final was = _was;
    _was = now;
    if ((was == .working || was == .yours) &&
        now == .ready &&
        hands.lines.lastOrNull?.who == .agent) {
      _done?.cancel();
      _done = Timer(const Duration(milliseconds: 2800), () {
        if (mounted) setState(() => _done = null);
      });
    }
  }

  bool get _finished => _done?.isActive ?? false;

  /// What the bubble would say now, to notice when he says something new.
  String get _saying {
    if (hands.state == .asking) return 'asking: ${hands.question}';
    final shown = hands.marks.lastOrNull;
    final last = _his;
    if (shown != null && shown.words.isNotEmpty && _newer(shown.id, last)) return shown.words;
    return last?.text ?? (hands.listening ? hands.listeningLine : 'What should I do?');
  }

  /// Something new to say: up for as long as it takes to read.
  void _watchSaying() {
    final now = _saying;
    if (now == _heard) return;
    _heard = now;
    _talking = true;
    _quiet?.cancel();
    _quiet = Timer(HandsBar.readingTime(now), () {
      if (mounted) setState(() => _talking = false);
    });
  }

  /// The bubble is up while he speaks, while a question or a problem waits on the person,
  /// or while he is pointed at (with the way back through what he said).
  bool get _shown =>
      _talking ||
      _hover ||
      _back > 0 ||
      hands.state == .asking ||
      hands.state == .paused ||
      _his?.who == .trouble;

  /// His last line: what he said, or what went wrong. Never the person's words, and never a step
  /// he took: the glove shows those, and each one in his bubble read as chatter ("Clicked
  /// Downloads in the sidebar", the owner, 2026-12-16).
  HandsLine? get _his {
    for (final l in hands.lines.reversed) {
      if (l.who == .agent || l.who == .trouble) return l;
    }
    return null;
  }

  String get _face {
    if (hands.state == .asking || hands.state == .paused || _his?.who == .trouble) {
      return 'needs-you';
    }
    if (hands.busy) return 'thinking';
    if (_finished) return 'done';
    if (hands.listening && _his == null) return 'waking';
    return 'answering';
  }

  void _enter() {
    _leaving?.cancel();
    if (!_hover) setState(() => _hover = true);
  }

  void _exit() {
    _leaving?.cancel();
    _leaving = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _hover = _more = false);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hands,
    builder: (context, _) {
      _watchDone();
      _watchSaying();
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
      return CallbackShortcuts(
        bindings: {
          SingleActivator(
            LogicalKeyboardKey.keyD,
            meta: Platform.isMacOS,
            control: !Platform.isMacOS,
          ): () =>
              unawaited(hands.listen(on: !hands.listening)),
          const SingleActivator(LogicalKeyboardKey.keyW, meta: true): () =>
              unawaited(hands.close()),
        },
        child: OverflowBox(
          alignment: widget.left ? .topLeft : .topRight,
          // Its own size, whatever the window is now: the window follows.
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
                  // Room for the shadows, inside the window.
                  padding: const .fromLTRB(14, 6, 10, 18),
                  child: Row(
                    mainAxisSize: .min,
                    crossAxisAlignment: .start,
                    textDirection: widget.left ? TextDirection.rtl : TextDirection.ltr,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: HandsBar.lineWidth + 20),
                        child: Column(
                          mainAxisSize: .min,
                          crossAxisAlignment: widget.left ? .start : .end,
                          spacing: 8,
                          children: [
                            // Only while he speaks, or is waited on, or is pointed at.
                            AnimatedSize(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOut,
                              child: _shown
                                  ? _Bubble(left: widget.left, child: _withPast(context))
                                  : const SizedBox.shrink(),
                            ),
                            if (_more) _card6(context) else if (_hover) _chips(context),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      _him(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  /// His head, which is also where he is dragged from, and his thumbs up when he is done.
  Widget _him() => Column(
    mainAxisSize: .min,
    children: [
      Stack(
        clipBehavior: .none,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: GestureDetector(
              behavior: .opaque,
              onPanStart: (_) => widget.onDrag(),
              child: Semantics(
                label: 'Helmy',
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Image.asset(
                    'assets/helmy/hands/face-$_face.png',
                    key: ValueKey(_face),
                    width: HandsBar.head,
                    height: HandsBar.head,
                    filterQuality: .medium,
                  ),
                ),
              ),
            ),
          ),
          // Closing Hands is on him: an x on his helmet's corner, while he is pointed at.
          if (_hover)
            Positioned(
              right: widget.left ? null : -2,
              left: widget.left ? -2 : null,
              top: 2,
              child: HandsCornerX(
                semanticLabel: 'Close Hands',
                onPressed: () => unawaited(hands.close()),
              ),
            ),
        ],
      ),
      if (_finished)
        Padding(
          padding: const .only(top: 2),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutBack,
            builder: (context, v, child) => Opacity(
              opacity: v.clamp(0.0, 1.0),
              child: Transform.translate(offset: Offset(0, (1 - v) * 14), child: child),
            ),
            child: SizedBox.fromSize(
              size: HandsGlove.thumbsUp.size * .8,
              child: HandsGlove.thumbsUp.image(),
            ),
          ),
        ),
    ],
  );

  /// What he said, oldest first: his answers and what went wrong, not each step he did.
  List<HandsLine> get _said => [
    for (final l in hands.lines)
      // His answers, not each "Got it".
      if ((l.who == .agent && !l.ack) || l.who == .trouble) l,
  ];

  /// His line, and while he is pointed at, a way back through what he said before.
  Widget _withPast(BuildContext context) {
    final said = _said;
    // Something new from him: back to the latest.
    if (said.length != _count) {
      _count = said.length;
      _back = 0;
    }
    final waiting = hands.state == .asking || hands.state == .paused;
    final past = _back > 0 && !waiting ? said[said.length - 1 - _back] : null;
    final line = past == null ? _line(context) : _pastLine(context, past);
    if (said.length < 2 || waiting || !(_hover || _back > 0)) return line;
    final t = AshlarTheme.of(context);
    final at = said.length - _back;
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        line,
        Row(
          mainAxisSize: .min,
          spacing: 2,
          children: [
            _Step(
              icon: AshlarIconsRoundedStroke.chevronLeft,
              semanticLabel: 'What he said before',
              onPressed: at > 1 ? () => setState(() => _back++) : null,
            ),
            Text(
              '$at of ${said.length}',
              style: t.text.xs.copyWith(color: const Color(0xFF8A867F), fontWeight: .w600),
            ),
            _Step(
              icon: AshlarIconsRoundedStroke.chevronRight,
              semanticLabel: 'What he said after',
              onPressed: _back > 0 ? () => setState(() => _back--) : null,
            ),
            if (_back > 0)
              _Step(
                icon: AshlarIconsRoundedStroke.chevronsRight,
                semanticLabel: 'The latest',
                onPressed: () => setState(() => _back = 0),
              ),
          ],
        ),
      ],
    );
  }

  /// Something he said before, as he said it, a little quieter than the latest.
  Widget _pastLine(BuildContext context, HandsLine l) {
    final t = AshlarTheme.of(context);
    return Text(
      l.text,
      maxLines: 6,
      overflow: .ellipsis,
      style: t.text.lg.copyWith(
        fontSize: 18,
        height: 1.3,
        fontWeight: .w600,
        color: l.who == .trouble ? t.colors.destructive : const Color(0xFF3A3833),
      ),
    );
  }

  /// The one line: the question it waits on, what it shows, or what it last said or did.
  Widget _line(BuildContext context) {
    final t = AshlarTheme.of(context);
    const ink = Color(0xFF16161A);
    final big = t.text.lg.copyWith(fontSize: 20, height: 1.25, fontWeight: .w700, color: ink);
    final soft = t.text.base.copyWith(color: const Color(0xFF6B6862), height: 1.3);
    // Never cut (the owner's board, 2A): the bubble grows to the whole line.
    Text said(String s, TextStyle style, {int? lines}) => Text(s, maxLines: lines, style: style);

    if (hands.state == .asking) {
      return Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 10,
        children: [
          said(hands.question ?? '', big, lines: 4),
          Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              // No key answers it by accident.
              Button(size: .sm, onPressed: () => hands.answer(true), child: const Text('Yes')),
              Button(
                variant: .outline,
                size: .sm,
                onPressed: () => hands.answer(false),
                child: const Text('No'),
              ),
            ],
          ),
        ],
      );
    }
    if (hands.state == .paused) {
      return Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 10,
        children: [
          said('${((hands.used ?? 0) * 100).round()}% of your plan is used.', big),
          said('Hands uses the same allowance as your chats.', soft),
          Button(size: .sm, onPressed: hands.goOn, child: const Text('Go on')),
        ],
      );
    }
    final last = _his;
    // What it shows is said here, not on the screen.
    final shown = hands.marks.lastOrNull;
    if (shown != null && shown.words.isNotEmpty && _newer(shown.id, last)) {
      return said(shown.words, big);
    }
    if (last == null) {
      return said(hands.listening ? hands.listeningLine : 'What should I do?', big);
    }
    return switch (last.who) {
      .did => said(last.text, soft.copyWith(fontWeight: .w600, color: ink), lines: 2),
      .trouble => Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 10,
        children: [
          said(last.text, big.copyWith(fontSize: 17, color: t.colors.destructive), lines: 4),
          if (last.code case final code?)
            Button(size: .sm, onPressed: () => widget.onFix(code), child: const Text('Allow')),
        ],
      ),
      _ => said(last.text, big),
    };
  }

  /// A mark made after [line]: its id is m and the microseconds it was made at.
  static bool _newer(String markId, HandsLine? line) {
    if (line == null) return true;
    final us = int.tryParse(markId.startsWith('m') ? markId.substring(1) : '');
    return us == null || us >= line.at.microsecondsSinceEpoch;
  }

  /// "Claude Code · sonnet": who, and the model.
  ({String who, String? model}) get _runs {
    final m = hands.model ?? '';
    final at = m.indexOf(' · ');
    return at < 0 ? (who: m, model: null) : (who: m.substring(0, at), model: m.substring(at + 3));
  }

  /// What runs, how much of the plan is used, how to stop: what a glance wants.
  Widget _chips(BuildContext context) {
    final t = AshlarTheme.of(context);
    final small = t.text.sm.copyWith(color: _white, fontWeight: .w600);
    final runs = _runs;
    final used = hands.used;
    return Row(
      mainAxisSize: .min,
      spacing: 6,
      children: [
        if (runs.who.isNotEmpty)
          _Chip(
            semanticLabel: 'More about what runs',
            onPressed: () => setState(() => _more = true),
            children: [
              const _Logo(size: 18),
              Text(runs.model ?? runs.who, style: small),
              const AshlarIcon(
                AshlarIconsRoundedStroke.chevronDown,
                size: 12,
                color: Color(0xB3FFFFFF),
              ),
            ],
          ),
        if (used != null)
          _Chip(
            semanticLabel: 'More about the plan',
            onPressed: () => setState(() => _more = true),
            children: [
              SizedBox.square(dimension: 16, child: CustomPaint(painter: _Ring(used))),
              Text('${(used * 100).round()}%', style: small),
            ],
          ),
        if (hands.busy)
          _Chip(
            semanticLabel: 'Stop',
            onPressed: hands.stop,
            children: [
              const _Key('Esc'),
              const _Key('Esc'),
              Text('stop', style: small),
            ],
          ),
      ],
    );
  }

  /// The whole card: who runs and why, the plan as a meter, the keys, and the way to
  /// connections.
  Widget _card6(BuildContext context) {
    final t = AshlarTheme.of(context);
    final runs = _runs;
    final used = hands.used;
    final dim = t.text.sm.copyWith(color: const Color(0xA8FFFFFF), height: 1.4);
    return Container(
      width: 360,
      padding: const .fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: _glass,
        borderRadius: .circular(18),
        border: Border.all(color: _edge, width: .5),
        boxShadow: const [
          BoxShadow(color: Color(0x52000000), blurRadius: 34, offset: Offset(0, 14)),
        ],
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          Row(
            spacing: 10,
            children: [
              const _Logo(size: 30),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      runs.who.isEmpty ? 'Not started yet' : runs.who,
                      style: t.text.base.copyWith(color: _white, fontWeight: .w600),
                    ),
                    Text(
                      hands.why?.startsWith('Auto') ?? false
                          ? 'Chosen by Auto'
                          : 'Chosen in Settings',
                      style: dim,
                    ),
                  ],
                ),
              ),
              if (runs.model case final m?)
                Container(
                  padding: const .symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0x24FFFFFF),
                    borderRadius: .circular(999),
                  ),
                  child: Text(
                    m,
                    style: t.text.xs.copyWith(color: _white, fontWeight: .w600),
                  ),
                ),
            ],
          ),
          if (used != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: .circular(3),
              child: SizedBox(height: 6, child: CustomPaint(painter: _Meter(used))),
            ),
            const SizedBox(height: 5),
            Text('${(used * 100).round()}% of your plan used', style: dim),
          ],
          if (hands.why case final why?) ...[
            const SizedBox(height: 9),
            Container(height: .5, color: const Color(0x24FFFFFF)),
            const SizedBox(height: 9),
            Text(why.replaceFirst(RegExp(r'^Auto:\s*'), ''), style: dim),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            crossAxisAlignment: .center,
            children: [
              Row(
                mainAxisSize: .min,
                spacing: 3,
                children: [
                  const _Key('Esc'),
                  const _Key('Esc'),
                  Text(' stops it', style: dim),
                ],
              ),
              if (widget.shortcut.isNotEmpty)
                Row(
                  mainAxisSize: .min,
                  spacing: 3,
                  children: [
                    _Key(widget.shortcut),
                    Text(' closes Hands', style: dim),
                  ],
                ),
            ],
          ),
          if (widget.onConnections != null) ...[
            const SizedBox(height: 12),
            Pressable(
              onPressed: widget.onConnections,
              semanticLabel: 'Open connections',
              builder: (context, s) => Container(
                padding: const .symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Color(s.hovered ? 0x2EFFFFFF : 0x1AFFFFFF),
                  borderRadius: .circular(10),
                ),
                child: Row(
                  mainAxisAlignment: .center,
                  spacing: 6,
                  children: [
                    Text(
                      'Open connections',
                      style: t.text.sm.copyWith(color: _white, fontWeight: .w600),
                    ),
                    const AshlarIcon(
                      AshlarIconsRoundedStroke.arrowUpRight,
                      size: 14,
                      color: _white,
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

/// A small step through what he said.
class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.semanticLabel, this.onPressed});
  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    semanticLabel: semanticLabel,
    builder: (context, s) => Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: s.hovered && onPressed != null ? const Color(0x14000000) : null,
        shape: .circle,
      ),
      alignment: .center,
      child: AshlarIcon(icon, size: 14, color: Color(onPressed == null ? 0x40000000 : 0xB3000000)),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.children, required this.semanticLabel, this.onPressed});
  final List<Widget> children;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    semanticLabel: semanticLabel,
    builder: (context, s) => Container(
      padding: const .symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: s.hovered ? _glass.withValues(alpha: .92) : _glass,
        borderRadius: .circular(999),
        border: Border.all(color: _edge, width: .5),
        boxShadow: const [
          BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 6)),
        ],
      ),
      child: Row(mainAxisSize: .min, spacing: 7, children: children),
    ),
  );
}

/// The engine's mark: a warm tile with a spark, as in the card on the board.
class _Logo extends StatelessWidget {
  const _Logo({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: .circular(size * .3),
      gradient: const LinearGradient(
        begin: .topLeft,
        end: .bottomRight,
        colors: [Color(0xFFE7845E), Color(0xFFC8573A)],
      ),
    ),
    alignment: .center,
    child: AshlarIcon(AshlarIconsRoundedStroke.sparkles, size: size * .55, color: _white),
  );
}

/// A key, as a keycap.
class _Key extends StatelessWidget {
  const _Key(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const .symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: const Color(0x24FFFFFF),
      borderRadius: .circular(5),
      border: Border.all(color: const Color(0x38FFFFFF), width: .5),
    ),
    child: Text(
      label,
      style: AshlarTheme.of(context).text.xs.copyWith(color: _white, fontWeight: .w600),
    ),
  );
}

/// The plan used, as a small ring.
class _Ring extends CustomPainter {
  const _Ring(this.used);
  final double used;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final p = Paint()
      ..style = .stroke
      ..strokeWidth = 3
      ..strokeCap = .round;
    canvas.drawArc(r.deflate(1.5), 0, 6.283, false, p..color = const Color(0x33FFFFFF));
    canvas.drawArc(
      r.deflate(1.5),
      -1.5708,
      6.283 * used.clamp(0.0, 1.0),
      false,
      p..color = _meterColor(used),
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.used != used;
}

/// The plan used, as a meter.
class _Meter extends CustomPainter {
  const _Meter(this.used);
  final double used;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x24FFFFFF));
    final w = size.width * used.clamp(0.0, 1.0);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, size.height),
      Paint()
        ..shader = LinearGradient(colors: [const Color(0xFF7EE0A1), _meterColor(used)])
            .createShader(Rect.fromLTWH(0, 0, w == 0 ? 1 : w, size.height)),
    );
  }

  @override
  bool shouldRepaint(_Meter old) => old.used != used;
}

/// Green while there is plenty, amber past half, red near the end.
Color _meterColor(double used) => used < .5
    ? const Color(0xFF7EE0A1)
    : used < .85
    ? const Color(0xFFF5C451)
    : const Color(0xFFF2735C);

/// His line: white, whatever is under it, with a point toward his head.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.child, this.left = false});
  final Widget child;

  /// He is to its left: its point is on its left.
  final bool left;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Point(left: left),
    child: Container(
      constraints: const BoxConstraints(maxWidth: HandsBar.lineWidth),
      padding: const .fromLTRB(18, 13, 18, 13),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: .circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6)),
        ],
      ),
      child: child,
    ),
  );
}

class _Point extends CustomPainter {
  const _Point({this.left = false});
  final bool left;

  @override
  void paint(Canvas canvas, Size size) {
    const y = 22.0;
    final edge = left ? 1.0 : size.width - 1, tip = left ? -8.0 : size.width + 8;
    canvas.drawPath(
      Path()
        ..moveTo(edge, y - 9)
        ..lineTo(tip, y)
        ..lineTo(edge, y + 9)
        ..close(),
      Paint()..color = const Color(0xFFFFFFFF),
    );
  }

  @override
  bool shouldRepaint(_Point old) => old.left != left;
}

/// Its x, on a drawing.
class HandsX extends StatelessWidget {
  const HandsX({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AshlarTheme.of(context).colors;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: 'Take this drawing away',
      builder: (context, _) => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: c.popover,
          shape: .circle,
          border: Border.all(color: c.border),
        ),
        alignment: .center,
        child: AshlarIcon(AshlarIconsRoundedStroke.x, size: 12, color: c.foreground),
      ),
    );
  }
}
