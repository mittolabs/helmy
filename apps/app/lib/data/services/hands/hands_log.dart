import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// One thing that happened in a Hands chat, as it was written down.
class const HandsEvent({
  required final DateTime at,

  /// opened, engine, heard, you, sent, said, call, step, ask, answer, result,
  /// waits, trouble, stopped, end, listen, closed
  required final String kind,
  required final Map<String, Object?> fields,

  /// The picture that went with it, where it is kept.
  final String? picture,
}) {
  String get text => '${fields['text'] ?? ''}';

  /// Whether it is part of the talk itself, and not how it was done.
  bool get isTalk => const {
    'you', 'said', 'step', 'ask', 'answer', 'trouble', 'stopped', 'learned', //
  }.contains(kind);

  String get label => switch (kind) {
    'opened' => 'Opened',
    'engine' => 'Started on',
    'heard' => 'Heard',
    'you' => 'You',
    'sent' => 'Sent to the model',
    'said' => 'Hands',
    'call' => 'Tool call',
    'step' => 'Did',
    'ask' => 'Asked',
    'answer' => 'Answer',
    'result' => fields['error'] == true ? 'Tool error' : 'Tool answer',
    'waits' => 'Waiting',
    'unseen' => 'No picture',
    'fresh' => 'New conversation',
    'trouble' => 'Trouble',
    'learned' => 'Learned',
    'stopped' => 'Stopped',
    'end' => 'Turn ended',
    'listen' => 'Microphone',
    'closed' => 'Closed',
    _ => kind,
  };

  /// The rest of what was written, on one line.
  String get notes => [
    for (final MapEntry(:key, :value) in fields.entries)
      if (key != 'text' && value != null && value != false && value != '')
        value == true ? key : '$key $value',
  ].join(' · ');
}

/// A chat kept, for the list of them.
typedef HandsChat = ({
  String id,
  DateTime at,
  Duration took,
  String title,
  int asked,
  String model,
});

/// Every Hands chat, kept on this computer to be read back: what was heard and
/// said, exactly what the model was sent and answered, each step with its
/// time, and the pictures it looked at. A folder for each chat, with a JSON
/// line for each event, written as it happens so a crash loses none.
class HandsLog extends ChangeNotifier {
  HandsLog(this.root, {this.keep = 50, DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Directory root;

  /// How many chats stay: the oldest go when a new one starts.
  final int keep;
  final DateTime Function() _now;

  Directory? _open;
  int _pictures = 0;
  bool _worth = false;

  Directory folder(String id) => Directory('${root.path}/$id');
  File _file(Directory d) => File('${d.path}/log.jsonl');

  void begin(Map<String, Object?> fields) {
    end();
    try {
      final id = _now().toIso8601String().replaceAll(RegExp('[:.]'), '-');
      final d = folder(id)..createSync(recursive: true);
      _open = d;
      _pictures = 0;
      _worth = false;
      final all = _ids();
      for (final old in all.skip(keep)) {
        folder(old).deleteSync(recursive: true);
      }
    } on FileSystemException {
      // A log that cannot be written never stops the work.
      _open = null;
    }
    add('opened', fields);
  }

  /// The chat being written now.
  String? get current => _open?.uri.pathSegments.lastWhere((s) => s.isNotEmpty);

  /// Adds to chat [id], which may have ended since.
  void addTo(String? id, String kind, Map<String, Object?> fields) {
    if (id == null) return;
    if (id == current) return add(kind, fields);
    try {
      final f = _file(folder(id));
      if (!f.existsSync()) return;
      f.writeAsStringSync(
        '${jsonEncode({'kind': kind, 'at': _now().toIso8601String(), ...fields})}\n',
        mode: FileMode.append,
      );
    } on Object {
      // As in add.
    }
  }

  void add(String kind, [Map<String, Object?> fields = const {}, Uint8List? picture]) {
    final d = _open;
    if (d == null) return;
    if (kind == 'you' || kind == 'trouble') _worth = true;
    try {
      String? name;
      if (picture != null) {
        name = '${++_pictures}.jpg';
        File('${d.path}/$name').writeAsBytesSync(picture);
      }
      _file(d).writeAsStringSync(
        '${jsonEncode({'kind': kind, 'at': _now().toIso8601String(), ...fields, 'picture': ?name})}\n',
        mode: FileMode.append,
      );
    } on Object {
      // As above.
    }
    if (kind == 'you') notifyListeners();
  }

  /// Opened and closed with nothing said is not a chat: it is not kept.
  void end() {
    final d = _open;
    if (d == null) return;
    add('closed');
    _open = null;
    if (!_worth) _delete(d);
    notifyListeners();
  }

  void _delete(Directory d) {
    try {
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // Still listed, so it can be tried again.
    }
  }

  void remove(String id) {
    if (_open?.path == folder(id).path) _open = null;
    _delete(folder(id));
    notifyListeners();
  }

  void clear() {
    _open = null;
    _delete(root);
    notifyListeners();
  }

  /// Newest first.
  List<String> _ids() {
    if (!root.existsSync()) return const [];
    return [
      for (final d in root.listSync())
        if (d is Directory) d.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
    ]..sort((a, b) => b.compareTo(a));
  }

  List<HandsChat> chats() => [for (final id in _ids()) ?_about(id)];

  HandsChat? _about(String id) {
    try {
      final lines = _file(folder(id)).readAsLinesSync();
      // Only the lines the list needs are read whole: the rest are long.
      List<HandsEvent> of(String kind) => [
        for (final l in lines)
          if (l.startsWith('{"kind":"$kind"')) ?_parse(id, l),
      ];
      final first = _parse(id, lines.first), last = _parse(id, lines.last);
      if (first == null) return null;
      final you = of('you');
      if (you.isEmpty && of('trouble').isEmpty) return null;
      // The first thing said names it, past a greeting.
      final words =
          (you.where((e) => e.text.split(' ').length > 2).firstOrNull ?? you.firstOrNull)?.text ??
          '';
      return (
        id: id,
        at: first.at,
        took: (last ?? first).at.difference(first.at),
        title: words.isEmpty ? 'Nothing was said' : words,
        asked: you.length,
        model: of('engine').lastOrNull?.text ?? '',
      );
    } on Object {
      return null;
    }
  }

  HandsEvent? _parse(String id, String line) {
    try {
      final j = (jsonDecode(line) as Map).cast<String, Object?>();
      final picture = j.remove('picture');
      return HandsEvent(
        kind: '${j.remove('kind')}',
        at: DateTime.parse('${j.remove('at')}'),
        fields: j,
        picture: picture == null ? null : '${folder(id).path}/$picture',
      );
    } on Object {
      // A line cut short by a crash.
      return null;
    }
  }

  List<HandsEvent> read(String id) {
    try {
      return [for (final l in _file(folder(id)).readAsLinesSync()) ?_parse(id, l)];
    } on FileSystemException {
      return const [];
    }
  }

  /// All of it as text, to paste where a bug is being looked into.
  String transcript(String id) {
    final all = read(id);
    if (all.isEmpty) return '';
    return [
      'Hands chat, ${all.first.at}',
      'Files: ${folder(id).path}',
      for (final e in all)
        [
          '\n[${since(all.first.at, e.at)}] ${e.label}${e.notes.isEmpty ? '' : ' (${e.notes})'}',
          if (e.text.isNotEmpty) e.text,
          if (e.picture != null) 'Picture: ${e.picture}',
        ].join('\n'),
    ].join('\n');
  }

  static String since(DateTime from, DateTime at) {
    final ms = at.difference(from).inMilliseconds;
    return ms < 60000
        ? '${(ms / 1000).toStringAsFixed(1)} s'
        : '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';
  }
}
