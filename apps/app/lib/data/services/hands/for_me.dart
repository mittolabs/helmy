import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// Whether something said near the computer was meant for Hands, asked of the
/// model on this computer (Ollama), so nothing leaves it and nothing is spent.
///
/// Measured 2026-12-16 on 24 lines, most from real Hands chats, with qwen3 8B
/// in about 0.6 s each: taking its answer as it is, it set aside three real
/// requests ("Explain what this error means" among them). Set aside only when
/// it is at least [sure] of it, none were, and songs, "hmm" and talking to
/// someone else still were. qwen3 0.6B got half wrong, so a model under 2 GB
/// is not asked. Without one, everything is for Hands, as before.
class ForMe {
  ForMe({String? Function()? model, this.host = 'http://localhost:11434'})
    : _chosen = model ?? (() => null);

  final String? Function() _chosen;
  final String host;

  static const _instructions =
      'Someone is talking near their computer, which has an assistant, Hands, that they talk to: '
      'it does things in apps, and answers questions. Its last words and what the person said just '
      'before are given, then what they just said. Is it meant for Hands?\n'
      'Answer with one option:\n'
      '- me: any order, request or question for an assistant (about the computer, what it said, or '
      'anything they want explained or done), an answer to it, or the rest of what they were just '
      'telling it.\n'
      '- no: clearly talking to someone else, thinking aloud, a sound like "hmm" or "okay" that asks '
      'for nothing, words of a song or video, or words that make no sense as an order.';

  /// How sure it must be that something was not for Hands to set it aside.
  static const sure = .96;

  /// Which model it asks: the one chosen in Settings, else the largest
  /// installed one of 2 GB or more. Null when there is none to ask.
  Future<String?> model() async {
    final j = await _call('GET', '/api/tags', null, const Duration(seconds: 2));
    final models = [
      for (final m in (j?['models'] as List? ?? const []).whereType<Map>())
        (name: '${m['name']}', size: (m['size'] as num?)?.toInt() ?? 0),
    ];
    final chosen = _chosen();
    if (models.any((m) => m.name == chosen && m.size >= 2e9)) return chosen;
    final big = models.where((m) => m.size >= 2e9).toList()
      ..sort((a, b) => b.size.compareTo(a.size));
    return big.firstOrNull?.name;
  }

  String? _model;
  DateTime _checked = DateTime.fromMillisecondsSinceEpoch(0);

  /// Whether [said] was for Hands, after it said [last]. Null when it cannot
  /// tell in time, or there is nothing to ask: then it is taken as for Hands.
  Future<bool?> check(
    String said, {
    required String last,
    String before = '',
    Duration wait = const Duration(seconds: 2),
  }) async {
    if (DateTime.now().difference(_checked) > const Duration(minutes: 1)) {
      _checked = DateTime.now();
      _model = await model();
    }
    final m = _model;
    if (m == null) return null;
    final j = await _call('POST', '/api/chat', {
      'model': m,
      'think': false,
      'stream': false,
      'keep_alive': '15m',
      'options': {'temperature': 0},
      'logprobs': true,
      'top_logprobs': 5,
      'format': {
        'type': 'object',
        'properties': {
          'answer': {
            'type': 'string',
            'enum': ['me', 'no'],
          },
        },
        'required': ['answer'],
      },
      'messages': [
        {'role': 'system', 'content': _instructions},
        {
          'role': 'user',
          'content':
              'Hands said: ${last.isEmpty ? '(nothing yet)' : last}\n'
              'Just before: ${before.isEmpty ? '(nothing)' : before}\n'
              'The person said: $said',
        },
      ],
    }, wait);
    final content = (j?['message'] as Map?)?['content'];
    if (content is! String) return null;
    try {
      final answer = (jsonDecode(content) as Map)['answer'];
      if (answer != 'me' && answer != 'no') return null;
      final p = probabilityOf('$answer', j?['logprobs']);
      final no = answer == 'no' ? p : 1 - p;
      return no < sure;
    } on FormatException {
      return null;
    }
  }

  /// The probability of [answer], from the first token of it; 0.5 when it
  /// cannot be found, so an unread answer is never sure.
  static double probabilityOf(String answer, Object? logprobs) {
    for (final t in (logprobs as List? ?? const []).whereType<Map>()) {
      final token = '${t['token']}'.trim();
      if (token.isNotEmpty && token != '"' && answer.startsWith(token)) {
        final lp = (t['logprob'] as num?)?.toDouble();
        if (lp != null) return math.exp(lp);
      }
    }
    return .5;
  }

  Future<Map<String, Object?>?> _call(
    String method,
    String path,
    Map<String, Object?>? body,
    Duration timeout,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    try {
      final req = await client.openUrl(method, Uri.parse('$host$path'));
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) return null;
      return (jsonDecode(await res.transform(utf8.decoder).join().timeout(timeout)) as Map).cast();
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
