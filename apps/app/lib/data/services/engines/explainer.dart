import '../../../domain/identity.dart';
import 'engine_registry.dart';
import 'engine_router.dart';
import '../../../domain/models/work.dart';

/// Explains a shell command in plain words, asking the connection with the
/// most room first, then the rest, and the model on this computer last.
class CommandExplainer {
  CommandExplainer(this._engines, this._router, this._enabled);
  final EngineRegistry _engines;
  final EngineRouter _router;
  final bool Function(String engineId) _enabled;

  static const _instructions =
      '$helmyIdentity\n\n'
      'You explain shell commands to a developer in plain words: first what the whole '
      'command does, then each part in one short line as a Markdown list. Mention anything '
      'risky. No preamble. Under 150 words.';

  // Tried on real commands (2026-12-17): without "you do not speak as that agent",
  // a model answered as the agent ("I'm waiting on your approval to run it").
  static const _gistInstructions =
      '$helmyIdentity\n\n'
      'You write the one line on an approval card. Another agent wants to run the shell '
      "command below on the person's computer; you never run anything and you do not speak "
      'as that agent or to the person. Write one short sentence, starting with a verb, saying '
      'what the command will do, for someone who does not read commands: name what it touches '
      '(which app, which folder, which service), and say plainly if it deletes, installs, '
      'changes settings or sends anything online. No command names, no flags, no quotes, no '
      'preamble. Under 20 words. Reply with the sentence only.';

  /// What [command] will do, in one plain sentence (for a card that asks the
  /// person); null when no connection could say.
  Future<String?> gist(String command) async {
    final said = await _ask(_gistInstructions, 'The command:\n\n$command');
    // Its first sentence only: a model that says more has stopped describing.
    return said == null
        ? null
        : RegExp(r'^.*?[.!?](?=\s|$)', dotAll: true).firstMatch(said)?[0] ?? said;
  }

  /// The explanation of [command]; null when no connection could give one.
  Future<String?> explain(String command) =>
      _ask(_instructions, 'Explain this command:\n\n$command');

  Future<String?> _ask(String instructions, String question) async {
    final ready = [
      for (final e in _engines.engines)
        if (_enabled(e.info.id)) e,
    ];
    final online = ready.where((e) => !e.info.localOnly).toList();
    final first = online.isEmpty
        ? null
        : _router.choose(
            candidates: [for (final e in online) e.info],
            current: null,
            kind: WorkKind.quick,
            needs: const {},
          );
    final order = [
      ...online.where((e) => e.info.id == first),
      ...online.where((e) => e.info.id != first),
      ...ready.where((e) => e.info.localOnly),
    ];
    for (final e in order) {
      final answer = await e.ask(instructions, question);
      if (answer != null && answer.text.trim().isNotEmpty) return answer.text.trim();
    }
    return null;
  }
}
