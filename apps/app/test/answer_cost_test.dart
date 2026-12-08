import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/models/engine.dart';
import 'package:helmy/domain/usage_summary.dart';
import 'package:helmy/ui/chat/widgets/chat_items.dart';

/// What an answer used, shown on hover only as measured.
void main() {
  final reset = DateTime.utc(2026, 12, 8, 15);
  Usage read(double used, DateTime at, {DateTime? resets}) => Usage(
    used: used,
    reportedAt: at,
    windows: [
      UsageWindow(name: '5-hour session', used: used, resetsAt: resets ?? reset),
      UsageWindow(name: 'Weekly', used: .4, resetsAt: DateTime.utc(2026, 12, 12)),
    ],
  );
  final t0 = DateTime.utc(2026, 12, 8, 12), t1 = DateTime.utc(2026, 12, 8, 12, 3);

  test("the share is the 5-hour window's rise between two readings", () {
    expect(windowShare(read(.20, t0), read(.23, t1)), closeTo(.03, 1e-9));
  });

  test('unknown, not zero, when nothing new was measured', () {
    expect(windowShare(null, read(.23, t1)), isNull, reason: 'nothing read before');
    expect(windowShare(read(.20, t0), read(.20, t0)), isNull, reason: 'no newer reading');
    expect(
      windowShare(read(.80, t0), read(.05, t1, resets: reset.add(const Duration(hours: 5)))),
      isNull,
      reason: 'the window reset between them',
    );
    final noFive = Usage(used: .3, reportedAt: t1, windows: const []);
    expect(windowShare(noFive, noFive), isNull);
  });

  test('the hover says only what was measured or reported', () {
    final full = TurnSummary(ok: true, costUsd: .4213, durationMs: 65000)..windowShare = .03;
    // How long it took is on the row itself, not repeated here.
    expect(answerCost(full), [r'At API prices: $0.421', 'Used 3% of the 5-hour window']);
    expect(answerCost(TurnSummary(ok: true)), isEmpty, reason: 'nothing measured, nothing said');
  });

  test("a window's even pace is how far through it now is", () {
    final s = UsageSummary.of(
      engines: [const EngineInfo(id: 'claude', name: 'Claude Code')],
      uses: (_) => true,
      usage: (_) => Usage(
        used: .5,
        windows: [
          UsageWindow(
            name: '5-hour session',
            used: .5,
            resetsAt: reset,
            length: const Duration(hours: 5),
          ),
        ],
      ),
      name: (e) => e.name,
      now: reset.subtract(const Duration(hours: 3)),
    );
    expect(s.plans.single.windows.single.pace, closeTo(.4, 1e-9));
  });
}
