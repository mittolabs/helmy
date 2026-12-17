import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/repositories/hands_repository.dart';
import '../../domain/hands.dart';
import '../core/ashlar/theme.dart';
import 'hands_bar.dart';

/// What Hands draws over the screen: its glove, and what it shows the person.
/// Sits over every app and lets clicks through.
///
/// Helmy works like a teammate in a shared file (the owner, 2026-12-16, board
/// design/board/hands-ef, E and F together): his glove is his cursor, what he
/// means is selected in his color with "Helmy" on a tag, and once the glove is
/// there the screen eases in on it, holds, and eases back out. His words are
/// beside his head (HandsBar), never on the screen.
class HandsDrawings extends StatefulWidget {
  const HandsDrawings({super.key, required this.hands, required this.pace, this.look});
  final HandsRepository hands;
  final Duration pace;

  /// A picture of the whole screen, without Hands' own windows, for the
  /// camera to ease in on. Null: no zoom.
  final Future<Uint8List?> Function()? look;

  /// Its own color: it is over other apps, light and dark, not over Helmy.
  static const ink = Color(0xFFE8452C);

  static Color colorOf(HandsMark m) =>
      m.color.isEmpty ? ink : Color(0xFF000000 | int.parse(m.color.substring(1), radix: 16));

  @override
  State<HandsDrawings> createState() => _HandsDrawingsState();
}

class _HandsDrawingsState extends State<HandsDrawings> {
  /// Marks on screen, those going included, so they can fade.
  final _shown = <HandsMark>[];
  final _going = <HandsMark>{};

  /// Where the glove last was, so the next one comes from there.
  Offset? _glove;

  @override
  void initState() {
    super.initState();
    widget.hands.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(HandsDrawings old) {
    super.didUpdateWidget(old);
    if (old.hands != widget.hands) {
      old.hands.removeListener(_changed);
      widget.hands.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.hands.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final now = widget.hands.marks;
    for (final m in now) {
      if (!_shown.contains(m)) _shown.add(m);
      _going.remove(m);
    }
    for (final m in _shown) {
      if (!now.contains(m) && _going.add(m)) {
        Future<void>.delayed(const Duration(milliseconds: 320), () {
          if (!mounted || !_going.contains(m)) return;
          setState(() {
            _going.remove(m);
            _shown.remove(m);
          });
        });
      }
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final hands = widget.hands;
    final latest = _shown.where((m) => !_going.contains(m)).lastOrNull;
    return Stack(
      fit: .expand,
      children: [
        for (final m in _shown)
          _Shown(
            key: ValueKey(m),
            mark: m,
            going: _going.contains(m),
            // One glove: on the newest thing shown.
            glove: m == latest,
            from: _glove,
            onGlove: (at) => _glove = at,
            look: m == latest ? widget.look : null,
            onClear: () => hands.clear(m),
          ),
        // While it shows something the glove is there; else it goes where it works.
        if (latest == null) _Glide(to: hands.aim, pace: widget.pace, onAt: (at) => _glove = at),
        // The person's own marks, over his, and their pen while it is in their hand.
        Positioned.fill(child: _Ink(hands: hands)),
      ],
    );
  }
}

/// The glove, in one of its poses, with where its acting fingertip is.
class HandsGlove {
  const HandsGlove._(this.file, this.tip, this.aspect);
  final String file;

  /// The fingertip, as fractions of its width and height.
  final Offset tip;

  /// Width over height.
  final double aspect;

  static const point = HandsGlove._('point', Offset(.101, .003), 157 / 240);
  static const press = HandsGlove._('press', Offset(.113, .003), 171 / 240);
  static const open = HandsGlove._('open', Offset(.443, .003), 159 / 240);
  static const thumbsUp = HandsGlove._('thumbs-up', Offset(.274, .003), 136 / 240);

  /// How tall it is on screen.
  static const height = 64.0;

  Size get size => Size(height * aspect, height);

  /// Its top left, for its fingertip to be at [p].
  Offset placeAt(Offset p) => p - Offset(tip.dx * size.width, tip.dy * size.height);

  Widget image() => Image.asset(
    'assets/helmy/hands/glove-$file.png',
    width: size.width,
    height: size.height,
    filterQuality: .medium,
  );
}

/// Where the glove points on something shown: toward its right, a little below the middle,
/// so the glove does not cover what it is about.
Offset _pointOn(Box b) => Offset(b.x + b.w - math.min(b.w * .28, 90.0), b.y + b.h * .62);

/// Its way from one place to another: bowed a little to one side, easing out and in.
Offset _along(Offset from, Offset to, double t) {
  final e = Curves.easeInOutCubic.transform(t);
  final d = to - from;
  final bend = Offset.lerp(from, to, .5)! + Offset(-d.dy, d.dx) * .14;
  final u = 1 - e;
  return from * (u * u) + bend * (2 * u * e) + to * (e * e);
}

/// One mark: the glove going to it, its selection and tag, its x, and the camera.
class _Shown extends StatefulWidget {
  const _Shown({
    super.key,
    required this.mark,
    required this.going,
    required this.glove,
    required this.from,
    required this.onGlove,
    required this.onClear,
    this.look,
  });
  final HandsMark mark;
  final bool going;
  final bool glove;
  final Offset? from;
  final ValueChanged<Offset> onGlove;
  final VoidCallback onClear;
  final Future<Uint8List?> Function()? look;

  @override
  State<_Shown> createState() => _ShownState();
}

class _ShownState extends State<_Shown> with TickerProviderStateMixin {
  /// The glove gliding in; the selection comes when it lands.
  late final _arrive = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))
    ..forward();

  /// The camera: in by a fifth of the way, held, out by the end.
  late final _cam = AnimationController(vsync: this, duration: const Duration(milliseconds: 4400));
  Uint8List? _pic;
  late final Offset _from = widget.from ?? _pointOn(widget.mark.box) + const Offset(160, 120);

  @override
  void initState() {
    super.initState();
    _arrive.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onGlove(_pointOn(widget.mark.box));
    });
    if (widget.look != null) {
      // Once the glove has said where to look (the owner's board: the zoom comes after it).
      Future<void>.delayed(const Duration(milliseconds: 900), () async {
        if (!mounted || widget.going || _zoom(MediaQuery.sizeOf(context)) == null) return;
        final pic = await widget.look!();
        if (!mounted || pic == null || widget.going) return;
        setState(() => _pic = pic);
        unawaited(_cam.forward(from: 0));
      });
    }
  }

  @override
  void dispose() {
    _arrive.dispose();
    _cam.dispose();
    super.dispose();
  }

  /// How far in, around where: null when what is shown is already large.
  ({double k, Rect to})? _zoom(Size screen) {
    final b = widget.mark.box;
    final k = math.min(1.4, math.min(screen.width * .7 / b.w, screen.height * .7 / b.h));
    if (k < 1.12) return null;
    final w = screen.width / k, h = screen.height / k;
    final cx = (b.x + b.w / 2).clamp(w / 2, screen.width - w / 2);
    final cy = (b.y + b.h / 2).clamp(h / 2, screen.height - h / 2);
    return (k: k, to: Rect.fromCenter(center: Offset(cx, cy), width: w, height: h));
  }

  /// How far in the camera is now, 0 to 1.
  double get _in {
    final t = _cam.value;
    if (!_cam.isAnimating && t == 0) return 0;
    if (t < .22) return Curves.easeInOutCubic.transform(t / .22);
    if (t < .78) return 1;
    return 1 - Curves.easeInOutCubic.transform(((t - .78) / .22).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.mark;
    final color = HandsDrawings.colorOf(m);
    final screen = MediaQuery.sizeOf(context);
    final whole = Offset.zero & screen;
    return AnimatedOpacity(
      opacity: widget.going ? 0 : 1,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      child: AnimatedBuilder(
        animation: Listenable.merge([_arrive, _cam]),
        builder: (context, _) {
          final zoom = _pic == null ? null : _zoom(screen);
          final p = zoom == null ? 0.0 : _in;
          final seen = zoom == null ? whole : Rect.lerp(whole, zoom.to, p)!;
          final s = screen.width / seen.width;
          // A place on the screen, where it is drawn now.
          Offset at(Offset o) => (o - seen.topLeft) * s;
          final b = m.box;
          final sel = Rect.fromPoints(
            at(Offset(b.x, b.y)),
            at(Offset(b.x + b.w, b.y + b.h)),
          ).inflate(4);
          final landed = Curves.easeOut.transform(((_arrive.value - .75) / .25).clamp(0.0, 1.0));
          final tip = at(_along(_from, _pointOn(b), _arrive.value));
          final x = markX(b);
          return Stack(
            fit: .expand,
            children: [
              if (zoom != null && (_cam.isAnimating || p > 0))
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      // The picture is the screen itself, so it can come and go without a jump.
                      opacity: _cam.value < .04
                          ? _cam.value / .04
                          : _cam.value > .96
                          ? (1 - _cam.value) / .04
                          : 1.0,
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: .topLeft,
                          maxWidth: double.infinity,
                          maxHeight: double.infinity,
                          child: Transform.translate(
                            offset: -seen.topLeft * s,
                            child: Image.memory(
                              _pic!,
                              width: screen.width * s,
                              height: screen.height * s,
                              fit: .fill,
                              gaplessPlayback: true,
                              filterQuality: .medium,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: landed,
                    child: CustomPaint(painter: _SelectionPainter(sel, color, m.kind)),
                  ),
                ),
              ),
              Positioned(
                left: sel.right - 62,
                top: sel.top - 22,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: landed,
                    child: _Tag(color: color),
                  ),
                ),
              ),
              if (p == 0)
                Positioned(
                  left: x.x,
                  top: x.y,
                  child: Opacity(
                    opacity: landed,
                    child: HandsX(onPressed: widget.onClear),
                  ),
                ),
              if (widget.glove)
                Positioned(
                  left: HandsGlove.point.placeAt(tip).dx,
                  top: HandsGlove.point.placeAt(tip).dy,
                  child: IgnorePointer(
                    child: Transform.rotate(
                      angle: (1 - _arrive.value) * -.24,
                      alignment: .topLeft,
                      child: Transform.scale(
                        scale: 1 + p * ((zoom?.k ?? 1) - 1),
                        alignment: .topLeft,
                        child: _Shadowed(child: HandsGlove.point.image()),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// What he means, selected in his color: a thin edge and a faint fill.
class _SelectionPainter extends CustomPainter {
  const _SelectionPainter(this.r, this.color, [this.kind = 'box']);
  final Rect r;
  final Color color;

  /// circle, box, arrow, highlight or note: the same marker the person has.
  final String kind;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 3.5
      ..strokeCap = .round
      ..strokeJoin = .round;
    switch (kind) {
      case 'circle':
        canvas.drawOval(r.inflate(10), line);
        return;
      case 'arrow':
        canvas.drawPath(_arrowTo(r, size), line);
        return;
      case 'highlight':
        canvas.drawRRect(
          RRect.fromRectAndRadius(r.deflate(2), const Radius.circular(3)),
          Paint()
            ..color = const Color(0xFFF5C451).withValues(alpha: .45)
            ..blendMode = .multiply,
        );
        return;
    }
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(4));
    canvas
      ..drawRRect(rr, Paint()..color = color.withValues(alpha: .09))
      ..drawRRect(
        rr,
        Paint()
          ..color = color
          ..style = .stroke
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_SelectionPainter old) => old.r != r || old.color != color;
}

/// "Helmy", on his selection, the way a teammate's name sits on theirs.
class _Tag extends StatelessWidget {
  const _Tag({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    return Container(
      padding: const .symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(4),
          topRight: Radius.circular(10),
          bottomLeft: Radius.circular(10),
          bottomRight: Radius.circular(10),
        ),
      ),
      child: Text(
        'Helmy',
        style: t.text.xs.copyWith(fontWeight: .w600, color: const Color(0xFFFFFFFF)),
      ),
    );
  }
}

class _Shadowed extends StatelessWidget {
  const _Shadowed({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 5))],
      shape: .circle,
    ),
    child: child,
  );
}

/// The glove while it works: glides to where it is going and presses there.
class _Glide extends StatefulWidget {
  const _Glide({required this.to, required this.pace, required this.onAt});
  final Box? to;
  final Duration pace;
  final ValueChanged<Offset> onAt;

  @override
  State<_Glide> createState() => _GlideState();
}

class _GlideState extends State<_Glide> with TickerProviderStateMixin {
  late final _move = AnimationController(vsync: this);
  late final _tap = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  Offset? _from, _at;

  static Offset? _centerOf(Box? b) => b == null ? null : Offset(b.x + b.w / 2, b.y + b.h / 2);

  @override
  void initState() {
    super.initState();
    _at = _centerOf(widget.to);
    _move.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        if (_at case final a?) widget.onAt(a);
        unawaited(_tap.forward(from: 0));
      }
    });
  }

  @override
  void didUpdateWidget(_Glide old) {
    super.didUpdateWidget(old);
    final next = _centerOf(widget.to);
    if (next == null || next == _at) {
      _at = next;
      return;
    }
    _from = _here ?? next + const Offset(140, 100);
    _at = next;
    final far = (next - _from!).distance;
    // Never instant: a jump reads as a machine. Longer for longer ways.
    final ms = math.max(widget.pace.inMilliseconds, 220 + (far / 6).round()).clamp(220, 900);
    _move.duration = Duration(milliseconds: ms);
    unawaited(_move.forward(from: 0));
  }

  @override
  void dispose() {
    _move.dispose();
    _tap.dispose();
    super.dispose();
  }

  /// Where its fingertip is now.
  Offset? get _here {
    final a = _at, f = _from;
    if (a == null) return null;
    if (f == null || !_move.isAnimating) return a;
    return _along(f, a, _move.value);
  }

  @override
  Widget build(BuildContext context) {
    if (_at == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge([_move, _tap]),
        builder: (context, _) {
          final p = _here!;
          // Pressing: the fingertip goes in a little and comes back.
          final press = math.sin(_tap.value * math.pi);
          final glove = _move.isAnimating ? HandsGlove.point : HandsGlove.press;
          final top = glove.placeAt(p + Offset(0, press * 3));
          return Stack(
            children: [
              if (_tap.isAnimating)
                Positioned(
                  left: p.dx - 24,
                  top: p.dy - 24,
                  child: CustomPaint(size: const Size(48, 48), painter: _TapPainter(_tap.value)),
                ),
              Positioned(
                left: top.dx,
                top: top.dy,
                child: Transform.rotate(
                  angle: _move.isAnimating ? (1 - _move.value) * -.2 : 0,
                  alignment: .topLeft,
                  child: Transform.scale(
                    scale: 1 - press * .04,
                    alignment: .topLeft,
                    child: _Shadowed(child: glove.image()),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A ring that widens and fades where it presses.
class _TapPainter extends CustomPainter {
  const _TapPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final e = Curves.easeOut.transform(t);
    canvas.drawCircle(
      size.center(Offset.zero),
      6 + 16 * e,
      Paint()
        ..color = HandsDrawings.ink.withValues(alpha: .55 * (1 - e))
        ..style = .stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_TapPainter old) => old.t != t;
}

/// What the person draws: blue for the pen, yellow for the highlighter (the owner's board:
/// never Helmy's red). While a tool is up the whole screen takes the pointer, to draw on.
class _Ink extends StatefulWidget {
  const _Ink({required this.hands});
  final HandsRepository hands;

  @override
  State<_Ink> createState() => _InkState();
}

class _InkState extends State<_Ink> {
  List<({double x, double y})>? _now;

  @override
  Widget build(BuildContext context) {
    final hands = widget.hands;
    final tool = hands.tool;
    final paint = CustomPaint(
      painter: _InkPainter([
        for (final i in hands.ink) (points: i.points, kind: i.kind, color: i.color),
        if (_now case final now? when tool != null && tool != .erase)
          (points: now, kind: tool, color: hands.color),
      ]),
    );
    if (tool == null) return IgnorePointer(child: paint);
    return MouseRegion(
      cursor: SystemMouseCursors.precise,
      child: GestureDetector(
        behavior: .opaque,
        onPanStart: (d) => setState(() => _now = [(x: d.localPosition.dx, y: d.localPosition.dy)]),
        onPanUpdate: (d) =>
            setState(() => _now?.add((x: d.localPosition.dx, y: d.localPosition.dy))),
        onPanEnd: (_) {
          final done = _now;
          setState(() => _now = null);
          if (done != null) hands.drew(done);
        },
        child: paint,
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  const _InkPainter(this.strokes);
  final List<({List<({double x, double y})> points, HandsTool kind, String color})> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.points.length < 2) continue;
      final color = Color(0xFF000000 | int.parse(s.color.substring(1), radix: 16));
      final a = Offset(s.points.first.x, s.points.first.y);
      final z = Offset(s.points.last.x, s.points.last.y);
      final line = Paint()
        ..color = color
        ..style = .stroke
        ..strokeWidth = 4
        ..strokeCap = .round
        ..strokeJoin = .round;
      switch (s.kind) {
        case HandsTool.circle:
          canvas.drawOval(Rect.fromPoints(a, z), line);
        case HandsTool.box:
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromPoints(a, z), const Radius.circular(4)),
            line,
          );
        case HandsTool.arrow:
          canvas.drawPath(_arrow(a, z), line);
        case HandsTool.pen || HandsTool.highlight || HandsTool.erase:
          final path = Path()..moveTo(a.dx, a.dy);
          for (final p in s.points.skip(1)) {
            path.lineTo(p.x, p.y);
          }
          final hl = s.kind == HandsTool.highlight;
          canvas.drawPath(
            path,
            line
              ..color = hl ? color.withValues(alpha: .5) : color
              ..strokeWidth = hl ? 22 : 4.5
              ..strokeCap = hl ? .butt : .round
              ..blendMode = hl ? .multiply : .srcOver,
          );
      }
    }
  }

  @override
  bool shouldRepaint(_InkPainter old) => true;
}

/// An arrow from the side with more room, its head at the middle of [r]'s nearer edge.
Path _arrowTo(Rect r, Size size) {
  final fromRight = r.center.dx < size.width / 2;
  final tip = fromRight ? r.centerRight + const Offset(6, 0) : r.centerLeft - const Offset(6, 0);
  final tail = tip + Offset(fromRight ? 120 : -120, 70);
  return _arrow(tail, tip);
}

/// A straight arrow from [from] to [to], with its head.
Path _arrow(Offset from, Offset to) {
  final d = to - from;
  if (d.distance < 1) return Path();
  final u = d / d.distance, n = Offset(-u.dy, u.dx);
  return Path()
    ..moveTo(from.dx, from.dy)
    ..lineTo(to.dx, to.dy)
    ..moveTo((to - u * 16 + n * 9).dx, (to - u * 16 + n * 9).dy)
    ..lineTo(to.dx, to.dy)
    ..lineTo((to - u * 16 - n * 9).dx, (to - u * 16 - n * 9).dy);
}
