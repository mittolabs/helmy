import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/ui/chat/widgets/screen/auto_route.dart';

/// On Auto the picker says what it chose last, and why (decision 0017).
void main() {
  String? name(String id) => const {'claude': 'Claude Code', 'codex': 'Codex'}[id];

  test('before any answer, it is just Auto', () {
    expect(autoRoute(null, name).label, 'Auto');
    expect(autoRoute(TurnSummary(ok: true), name).label, 'Auto');
  });

  test('after an answer, the model it chose, and why on hover', () {
    final t = TurnSummary(ok: true)
      ..engineId = 'claude'
      ..model = 'claude-opus-5-5'
      ..why = 'the most room left';
    final r = autoRoute(t, name);
    expect(r.label, startsWith('Auto · '));
    expect(r.label, isNot('Auto · claude-opus-5-5'), reason: 'the model by its name, not its id');
    expect(r.tooltip, contains('Auto chose Claude Code ('));
    expect(r.tooltip, contains(': the most room left.'));
  });

  test('without a model, the connection', () {
    final t = TurnSummary(ok: true)..engineId = 'codex';
    expect(autoRoute(t, name).label, 'Auto · Codex');
    expect(autoRoute(t, name).tooltip, startsWith('Auto chose Codex for the last answer.'));
  });
}
