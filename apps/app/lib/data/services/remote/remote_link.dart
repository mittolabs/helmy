import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:helmy_relay/protocol.dart' show RelayClose;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../domain/browser_page.dart';
import '../../../domain/models/chat.dart';
import '../../../domain/models/chat_item.dart';
import '../chat_apps.dart';
import 'remote_crypto.dart';
import 'served.dart';
import '../machine_load.dart';

/// A thread as a phone sees it: enough for its row and its state.
typedef RemoteThread = ({
  String id,
  String title,
  String cwd,
  DateTime updatedAt,
  bool archived,
  bool busy,
  bool needsYou,
  DateTime? heldUntil,
  String last,
  // It has a design in its folder, to look at on the phone.
  bool design,
});

/// A chat as a phone sees it, its threads newest first.
typedef RemoteChat = ({Chat chat, List<RemoteThread> threads});

/// One conversation as a phone has it: what was said, and whether it works.
class RemoteConversation {
  final List<ChatItem> items = [];
  bool busy = false;
  DateTime? heldUntil;
}

enum LinkState { connecting, connected, unreachable }

/// What this phone is called, for the Mac's list of paired phones:
/// "Mittos-iPhone" as "Mittos iPhone".
String phoneName() {
  // A browser has no name of its own to give: what it is, and where.
  if (kIsWeb && !inExtension) {
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'iPhone browser',
      TargetPlatform.android => 'Android browser',
      TargetPlatform.macOS => 'Browser on a Mac',
      TargetPlatform.windows => 'Browser on Windows',
      _ => 'Browser',
    };
  }
  if (kIsWeb) {
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS => 'Chrome on a Mac',
      TargetPlatform.windows => 'Chrome on Windows',
      TargetPlatform.linux => 'Chrome on Linux',
      _ => 'Chrome',
    };
  }
  final n = Platform.localHostname.replaceAll(RegExp(r'\.local$'), '').replaceAll('-', ' ').trim();
  // iOS gives apps "localhost", not the phone's name.
  if (n.isEmpty || n == 'localhost') return Platform.isIOS ? 'iPhone' : 'Phone';
  return n;
}

/// A phone's line to Helmy on a Mac (see [RemoteServer]): the chats there,
/// the conversations it has open, and what it asks of them. Reconnects by
/// itself, trying each of the Mac's addresses.
class RemoteLink extends ChangeNotifier {
  RemoteLink(this.pairing) : _sealer = Sealer(pairing.key);

  final Pairing pairing;
  final Sealer _sealer;

  LinkState state = LinkState.connecting;

  /// Why it is not connected, in words; null while connected or trying.
  String? trouble;

  List<RemoteChat> chats = const [];
  final _conversations = <String, RemoteConversation>{};

  WebSocketChannel? _ws;
  Timer? _retry;
  var _attempt = 0;
  bool _closed = false;

  /// The ids opened, to open again after a reconnect.
  final _open = <String>{};

  /// A chat made on the Mac at the phone's asking, for the screen to open.
  final made = ValueNotifier<String?>(null);

  /// The Mac's screen, newest frame as JPEG, while this phone watches it.
  final frame = ValueNotifier<Uint8List?>(null);

  /// Whether the Mac is showing its screen to this phone, and why not
  /// (or what is wrong while it does), in words.
  bool screenOn = false;
  String? screenTrouble;
  bool _wantScreen = false;

  RemoteConversation of(String id) => _conversations.putIfAbsent(id, RemoteConversation.new);

  /// Where to look for the computer in [p], asking with [query]: the
  /// computer that served this page, as the browser reached it; its
  /// addresses on the network; and the relay, which reaches it from
  /// anywhere. A page over HTTPS can only open secure sockets, so it skips
  /// the network's addresses.
  static List<Uri> targets(Pairing p, Map<String, String> query) {
    final served = servedFrom();
    final relay = p.relay == null ? null : p.relaySocket(query);
    final local = query.isEmpty ? '' : '?${Uri(queryParameters: query).query}';
    return [
      if (served != null && served.host != relay?.host)
        Uri.parse('${served.secure ? 'wss' : 'ws'}://${served.host}:${served.port}/ws$local'),
      if (served == null || !served.secure)
        for (final host in p.hosts)
          if (host != served?.host) Uri.parse('ws://$host:${p.port}/ws$local'),
      ?relay,
    ];
  }

  /// The first of [targets] to answer, tried all at once: the network's
  /// address is quicker at home, the relay's the one that answers away.
  static Future<WebSocketChannel?> firstOf(List<Uri> targets) async {
    if (targets.isEmpty) return null;
    final won = Completer<WebSocketChannel?>();
    var left = targets.length;
    for (final t in targets) {
      final WebSocketChannel ws;
      try {
        ws = WebSocketChannel.connect(t);
      } on Object {
        if (--left == 0 && !won.isCompleted) won.complete(null);
        continue;
      }
      unawaited(
        ws.ready
            .timeout(const Duration(seconds: 6))
            .then(
              (_) => won.isCompleted ? ws.sink.close() : won.complete(ws),
              onError: (Object _) {
                unawaited(ws.sink.close());
                if (--left == 0 && !won.isCompleted) won.complete(null);
              },
            ),
      );
    }
    return won.future;
  }

  /// Uses [offer], a one-time code: this phone and the computer agree on its
  /// key, and the code is spent. The pairing to keep, or why not in words.
  static Future<({Pairing? pairing, String? trouble})> exchange(Pairing offer) async {
    final ws = await firstOf(targets(offer, {'d': offer.device!, 'x': '1'}));
    if (ws == null) {
      return (
        pairing: null,
        trouble:
            "Can't reach ${offer.name}. Helmy needs to be open there, with the phone turned on "
            'in Settings.',
      );
    }
    final said = StreamIterator<Object?>(ws.stream);
    try {
      final started = await PairingExchange.start(offer);
      ws.sink.add(jsonEncode(started.message));
      if (!await said.moveNext().timeout(const Duration(seconds: 20))) {
        return (pairing: null, trouble: _closedWhy(offer.name, ws.closeCode));
      }
      final m = jsonDecode('${said.current}');
      if (m is! Map || m['type'] != 'exchanged') {
        return (
          pairing: null,
          trouble: m is Map && m['why'] == 'wrong'
              ? "That code didn't check out. On ${offer.name}, open Settings, then Phone, and "
                    'scan the code it shows now.'
              : 'That code was already used, or it expired. On ${offer.name}, open Settings, '
                    'then Phone, and scan the new code it shows.',
        );
      }
      final key = await PairingExchange.finish(offer, started, m.cast());
      if (key == null) {
        return (
          pairing: null,
          trouble:
              "What answered isn't ${offer.name}: its reply did not prove it has the code. "
              'Nothing was paired. Scan the code again.',
        );
      }
      return (pairing: offer.exchanged(key), trouble: null);
    } on Object {
      return (
        pairing: null,
        trouble: '${offer.name} took too long to answer. Scan the code again.',
      );
    } finally {
      unawaited(said.cancel());
      unawaited(ws.sink.close());
    }
  }

  /// Why the relay or the computer closed a socket, in words.
  static String _closedWhy(String name, int? code) => switch (code) {
    RelayClose.offline =>
      "$name isn't connected to Helmy Connect right now. Helmy needs to be open there, "
          'with the phone turned on in Settings.',
    RelayClose.busy =>
      '$name has as many phones connected as it can take. Close one and try again.',
    RelayClose.overQuota =>
      "$name used today's share of Helmy Connect. On the same Wi-Fi, it still works.",
    _ => 'The connection to $name closed. Try again.',
  };

  Future<void> connect() async {
    _retry?.cancel();
    state = LinkState.connecting;
    notifyListeners();
    final device = pairing.device;
    final ws = await firstOf(targets(pairing, {'d': ?device}));
    if (_closed) {
      unawaited(ws?.sink.close());
      return;
    }
    if (ws == null) {
      _lost(unreachable: true);
      return;
    }
    _ws = ws;
    _attempt = 0;
    ws.stream.listen(
      (data) => unawaited(_receive(data)),
      onDone: () => _lost(code: ws.closeCode),
      onError: (_) => _lost(code: ws.closeCode),
      cancelOnError: true,
    );
    await _send({'type': 'hello', 'name': phoneName()});
    for (final id in _open) {
      await _send({'type': 'open', 'id': id});
    }
    if (_wantScreen) await _send({'type': 'screen', 'on': true});
  }

  void _lost({bool unreachable = false, int? code}) {
    _ws = null;
    if (_closed) return;
    state = LinkState.unreachable;
    trouble = unreachable
        ? "Can't reach ${pairing.name}. It needs Helmy open with the phone turned on in "
              'Settings, and this phone on the same Wi-Fi or online.'
        : code != null && code >= 4000
        ? code == 4403
              ? '${pairing.name} turned this phone away: it was unpaired there. Scan its code '
                    'again.'
              : _closedWhy(pairing.name, code)
        : 'The connection to ${pairing.name} dropped. Trying again.';
    notifyListeners();
    // Again soon, then less often: 2, 4, 8, up to 30 seconds.
    final wait = Duration(seconds: (2 << _attempt.clamp(0, 4)).clamp(2, 30));
    _attempt++;
    _retry = Timer(wait, () => unawaited(connect()));
  }

  Future<void> _send(Map<String, Object?> m) async {
    final ws = _ws;
    if (ws == null) return;
    ws.sink.add(await _sealer.seal(m));
  }

  Future<void> _receive(Object? data) async {
    // A frame of the screen: shown, then the Mac told it arrived, which is
    // when it sends the next.
    if (data is List<int>) {
      final jpeg = await _sealer.openBytes(data);
      if (jpeg == null || _closed || !_wantScreen) return;
      frame.value = jpeg;
      await _send({'type': 'got'});
      return;
    }
    final m = data is String ? await _sealer.open(data) : null;
    // Closed while it was being opened: nothing left to tell.
    if (m == null || _closed) return;
    if (state != LinkState.connected) {
      state = LinkState.connected;
      trouble = null;
    }
    switch (m['type']) {
      case 'load':
        _load?.complete(loadFromJson(m.cast()));
      case 'forward':
        _forwards['${m['ask']}']?.complete(m.cast());
      case 'state':
        chats = [
          for (final j in (m['chats'] as List? ?? const []).whereType<Map>())
            (
              chat: Chat.fromJson(j.cast()),
              threads: [
                for (final t in (j['threads'] as List? ?? const []).whereType<Map>())
                  _thread(t.cast()),
              ],
            ),
          for (final t in (m['loose'] as List? ?? const []).whereType<Map>())
            (
              chat: Chat(id: '${t['id']}', title: '${t['title']}', createdAt: DateTime.now()),
              threads: [_thread(t.cast())],
            ),
        ];
      case 'conversation':
        final c = of('${m['id']}');
        final from = (m['from'] as num?)?.toInt() ?? 0;
        if (from <= c.items.length) c.items.removeRange(from, c.items.length);
        c.items.addAll([
          for (final j in (m['items'] as List? ?? const []).whereType<Map>()) _item(j.cast()),
        ]);
        c.busy = m['busy'] == true;
        c.heldUntil = DateTime.tryParse('${m['heldUntil'] ?? ''}');
      case 'moved':
        _moving['${m['ask']}']?.complete((id: '${m['id']}', found: m['found'] == true));
        return;
      case 'made':
        // One this link started for itself (a background agent): its own.
        if (_starting.remove('${m['ask'] ?? ''}') case final waiting?) {
          waiting.complete('${m['id']}');
          return;
        }
        made.value = '${m['id']}';
      case 'file':
        final path = '${m['path']}';
        final data = m['data'];
        _files.remove(path)?.complete(data is String ? base64.decode(data) : null);
        return;
      case 'design':
        _designs.remove('${m['id']}')?.complete(m['none'] == true ? null : m);
        return;
      case 'designChanged':
        _designChanges.add('${m['id']}');
        return;
      case 'appState':
        final id = '${m['id']}', path = '${m['path']}';
        if (m['asked'] == true) {
          _appStates.remove(path)?.complete(m['state']);
        } else {
          _appChanges.add((session: id, path: path, state: m['state'], page: m['page'] == true));
        }
        return;
      case 'screen':
        screenOn = m['on'] == true;
        screenTrouble = m['trouble'] as String?;
        if (!screenOn) {
          _wantScreen = false;
          frame.value = null;
        }
    }
    notifyListeners();
  }

  static RemoteThread _thread(Map<String, Object?> t) => (
    id: '${t['id']}',
    title: '${t['title'] ?? ''}',
    cwd: '${t['cwd'] ?? ''}',
    updatedAt: DateTime.tryParse('${t['updatedAt']}') ?? DateTime.now(),
    archived: t['archived'] == true,
    busy: t['busy'] == true,
    needsYou: t['needsYou'] == true,
    heldUntil: DateTime.tryParse('${t['heldUntil'] ?? ''}'),
    last: '${t['last'] ?? ''}',
    design: t['design'] == true,
  );

  /// Follows [id]'s conversation as it goes.
  /// One item of a conversation the Mac sent. One this build cannot read (the
  /// Mac is newer) stands as a note in its place, so the rest still shows:
  /// an unreadable item once left the whole chat loading for ever.
  static ChatItem _item(Map<String, Object?> json) {
    try {
      return ChatItem.fromJson(json);
    } on Object {
      return Notice('A step this phone can’t show yet. Update Helmy on this phone to see it.');
    }
  }

  Future<void> open(String id) async {
    _open.add(id);
    await _send({'type': 'open', 'id': id});
  }

  Future<void> close(String id) async {
    _open.remove(id);
    await _send({'type': 'close', 'id': id});
  }

  /// Sends [text] in [id], with the [page] the browser is on when it was
  /// taken (Helmy in Chrome).
  Future<void> send(String id, String text, {BrowserPage? page}) =>
      _send({'type': 'send', 'id': id, 'text': text, 'page': ?page?.toJson()});

  /// Answers [prompt] in [id]: 'allow', 'allowForSession' or 'deny'.
  Future<void> answer(String id, PermissionPrompt prompt, String answer) =>
      _send({'type': 'answer', 'id': id, 'request': prompt.requestId, 'answer': answer});

  /// Answers [prompt]'s questions in [id], with what was chosen in it.
  Future<void> answerQuestion(String id, PermissionPrompt prompt) =>
      _send({'type': 'question', 'id': id, 'request': prompt.requestId, 'answers': prompt.answers});

  Future<void> interrupt(String id) => _send({'type': 'interrupt', 'id': id});

  final _forwards = <String, Completer<Map<String, Object?>?>>{};
  var _forwardCount = 0;

  /// [method] [path] on [port] of the other computer's loopback: its status,
  /// headers and body (base64), or its trouble; null when it did not answer.
  Future<Map<String, Object?>?> forward({
    required int port,
    required String method,
    required String path,
    Map<String, String> headers = const {},
    List<int> body = const [],
  }) async {
    final ask = 'fwd-${_forwardCount++}';
    final waiting = _forwards[ask] = Completer<Map<String, Object?>?>();
    await _send({
      'type': 'forward',
      'ask': ask,
      'port': port,
      'method': method,
      'path': path,
      'headers': headers,
      if (body.isNotEmpty) 'body': base64.encode(body),
    });
    try {
      return await waiting.future.timeout(const Duration(seconds: 45));
    } on TimeoutException {
      return null;
    } finally {
      _forwards.remove(ask);
    }
  }

  Completer<MachineLoad?>? _load;

  /// How much room the computer at the other end has, as it measures it;
  /// null when it did not answer in time.
  Future<MachineLoad?> load() async {
    final waiting = _load ??= Completer<MachineLoad?>();
    await _send({'type': 'load'});
    try {
      return await waiting.future.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      return null;
    } finally {
      _load = null;
    }
  }

  /// A new chat on the Mac, starting with [text]; [made] says its id.
  final _starting = <String, Completer<String>>{};

  /// Moves a chat here to there: [items] (as JSON) become a new chat named
  /// [title], in the same project if that computer has it ([cwd] there, or
  /// a folder whose `origin` is [remote]). Nothing is sent to an agent: its
  /// first message there carries what was said. The new chat's id, and
  /// whether the project was found; null when it did not answer in time.
  Future<({String id, bool found})?> moveChat({
    required String title,
    required List<Map<String, Object?>> items,
    required String from,
    String? cwd,
    String? remote,
  }) async {
    final ask = 'move-${DateTime.now().microsecondsSinceEpoch}';
    final waiting = _moving[ask] = Completer<({String id, bool found})>();
    await _send({
      'type': 'move',
      'ask': ask,
      'title': title,
      'items': items,
      'from': from,
      'cwd': ?cwd,
      'remote': ?remote,
    });
    try {
      return await waiting.future.timeout(const Duration(seconds: 30));
    } on TimeoutException {
      return null;
    } finally {
      _moving.remove(ask);
    }
  }

  final _moving = <String, Completer<({String id, bool found})>>{};

  /// Starts a chat there with [text], in [cwd] (else where it last worked):
  /// its id, or null when it did not answer in time.
  Future<String?> startChat(String text, {String? cwd, String? from}) async {
    final ask = 'start-${DateTime.now().microsecondsSinceEpoch}';
    final waiting = _starting[ask] = Completer<String>();
    await _send({'type': 'new', 'text': text, 'ask': ask, 'cwd': ?cwd, 'from': ?from});
    try {
      return await waiting.future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      _starting.remove(ask);
      return null;
    }
  }

  Future<void> newChat(String text, {BrowserPage? page}) =>
      _send({'type': 'new', 'text': text, 'page': ?page?.toJson()});

  final _files = <String, Completer<Uint8List?>>{};

  /// The file at [path] on the Mac, which [id]'s conversation shows; null
  /// when the Mac would not or could not send it.
  Future<Uint8List?> file(String id, String path) {
    final waiting = _files[path];
    if (waiting != null) return waiting.future;
    final c = _files[path] = Completer<Uint8List?>();
    unawaited(_send({'type': 'file', 'id': id, 'path': path}));
    return c.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () {
        _files.remove(path);
        return null;
      },
    );
  }

  final _designs = <String, Completer<Map<String, Object?>?>>{};
  final _designChanges = StreamController<String>.broadcast();

  /// The chats whose design changed on the Mac, while watched.
  Stream<String> get designChanges => _designChanges.stream;

  /// [id]'s design: its index ('canvas'), its screens in order ('order') and
  /// each screen's page ('screens'); null when it has none, or the Mac did
  /// not answer.
  Future<Map<String, Object?>?> design(String id) {
    final waiting = _designs[id];
    if (waiting != null) return waiting.future;
    final c = _designs[id] = Completer<Map<String, Object?>?>();
    unawaited(_send({'type': 'design', 'id': id}));
    return c.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () {
        _designs.remove(id);
        return null;
      },
    );
  }

  /// Whether thread [id] has a design.
  bool hasDesign(String id) => chats.any((c) => c.threads.any((t) => t.id == id && t.design));

  /// Told of changes to [id]'s design while [on].
  Future<void> watchDesign(String id, {required bool on}) =>
      _send({'type': 'designWatch', 'id': id, 'on': on});

  final _appStates = <String, Completer<Object?>>{};
  final _appChanges = StreamController<AppChange>.broadcast();

  /// Chat apps changed on the Mac (by the agent, or used there).
  Stream<AppChange> get appChanges => _appChanges.stream;

  /// A chat app's state, as the Mac keeps it.
  Future<Object?> appState(String id, String path) {
    final waiting = _appStates[path];
    if (waiting != null) return waiting.future;
    final c = _appStates[path] = Completer<Object?>();
    unawaited(_send({'type': 'appState', 'id': id, 'path': path}));
    return c.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _appStates.remove(path);
        return null;
      },
    );
  }

  /// What a chat app says to the agent, on the Mac.
  Future<void> appSay(String id, String path, String text) =>
      _send({'type': 'appSay', 'id': id, 'path': path, 'text': text});

  /// Keeps what a chat app saved, on the Mac.
  Future<void> appSave(String id, String path, Object? state) =>
      _send({'type': 'appSave', 'id': id, 'path': path, 'state': state});

  /// Asks the Mac to show its screen here.
  Future<void> showScreen() async {
    _wantScreen = true;
    screenTrouble = null;
    notifyListeners();
    await _send({'type': 'screen', 'on': true});
  }

  Future<void> hideScreen() async {
    _wantScreen = false;
    screenOn = false;
    frame.value = null;
    await _send({'type': 'screen', 'on': false});
  }

  /// A touch or key on the Mac's screen: [kind] with where (x and y from 0
  /// to 1 across it) or what (text, key).
  Future<void> input(String kind, {double? x, double? y, Map<String, Object?> more = const {}}) =>
      _send({
        'type': 'input',
        'input': {'kind': kind, 'x': ?x, 'y': ?y, ...more},
      });

  @override
  void dispose() {
    _closed = true;
    frame.dispose();
    _retry?.cancel();
    unawaited(_ws?.sink.close());
    made.dispose();
    unawaited(_appChanges.close());
    unawaited(_designChanges.close());
    super.dispose();
  }
}
