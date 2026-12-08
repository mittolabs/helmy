import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../domain/browser_page.dart';
import '../../../domain/models/chat_item.dart';
import '../../../domain/models/session.dart';
import '../../repositories/chat_repository.dart';
import '../../repositories/conversation_repository.dart';
import '../../repositories/session_repository.dart';
import '../engines/agent_engine.dart';
import '../../../utils/result.dart';
import '../chat_apps.dart';
import '../design_bundle.dart';
import '../engines/attachments.dart';
import 'remote_crypto.dart';
import 'remote_page.dart';
import 'screen_source.dart';
import '../machine_load.dart';
import 'port_forward.dart';
import '../../../utils/platform.dart';

/// Helmy on this Mac, reachable from a paired phone: its chats, each one's
/// conversation as it goes, and sending, approving and stopping. One
/// WebSocket per phone; every message sealed with the pairing's key, so a
/// phone that has not paired can neither read nor ask anything.
///
/// The work stays here: the phone only shows it and says what to do.
class RemoteServer {
  RemoteServer({
    required this._sessions,
    required this._conversations,
    this._chats,
    this.port = defaultPort,
    this._screen,
    this._apps,
    Directory? pages,
    Future<Uint8List?> Function()? page,
  }) : _pagesAt = pages,
       _loadPage = page {
    _screen?.onFrame = _onFrame;
    _apps?.changes.listen(_onApp);
    _screen?.onStopped = _onScreenStopped;
  }

  /// The chats' apps (games and things to use), kept in step on phones.
  final ChatApps? _apps;

  /// An app changed: each phone following its chat hears of it.
  void _onApp(AppChange a) {
    for (final c in [..._clients]) {
      if (c.open.contains(a.session)) {
        unawaited(
          _send(c, {
            'type': 'appState',
            'id': a.session,
            'path': a.path,
            'state': a.state,
            'page': a.page,
          }),
        );
      }
    }
  }

  /// This Mac's screen, for phones to see and use; null where it cannot be.
  final ScreenSource? _screen;

  /// Whether paired phones may see and use this Mac's screen, as Settings
  /// says.
  bool Function() screenAllowed = () => true;

  /// A phone's own key, by its id; null for one not paired (or turned
  /// away). Set by whoever keeps the phones.
  String? Function(String device) keyOf = (_) => null;

  /// A phone said hello: its id and the name it goes by.
  void Function(String device, String name)? onHello;

  /// The one-time secret of phone [device]'s code, while it can still be
  /// used; null once used, or when there is no such code.
  String? Function(String device) secretOf = (_) => null;

  /// Phone [device] used its code: [key] is the key agreed on, to keep (and
  /// the code to spend) before the phone is told.
  Future<void> Function(String device, String key)? onExchanged;

  final SessionRepository _sessions;
  final ConversationRepository _conversations;

  /// Where pages sent from a browser are kept, each in a folder of its own;
  /// with the other attachments unless a test says otherwise.
  final Directory? _pagesAt;

  /// [page] (from Helmy in Chrome) kept as a file for the agent to read; its
  /// path, or null with none.
  Future<String?> _keep(BrowserPage? page) async {
    if (page == null) return null;
    final root = _pagesAt ?? Directory('${attachmentsDir().path}/pages');
    final dir = Directory('${root.path}/${DateTime.now().microsecondsSinceEpoch}');
    await dir.create(recursive: true);
    final file = File('${dir.path}/${page.fileName}');
    await file.writeAsString(page.markdown);
    return file.path;
  }

  final ChatRepository? _chats;
  final int port;

  static const defaultPort = 47823;

  HttpServer? _server;
  Sealer? _sealer;
  final _clients = <_Client>[];

  bool get running => _server != null;

  /// How many phones are connected now.
  int get connected => _clients.length;

  /// Listens on every address of this Mac, sealing with [key].
  Future<void> start(String key) async {
    if (_server != null) await stop();
    _sealer = Sealer(key);
    final server = _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
    _sessions.addListener(_onState);
    _chats?.addListener(_onState);
    _conversations.addListener(_onConversations);
    server.listen((req) async {
      if (req.uri.path != '/ws') {
        await _page(req);
        return;
      }
      if (!WebSocketTransformer.isUpgradeRequest(req)) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final query = req.uri.queryParameters;
      // Refused before the socket opens, as before: a phone whose key is
      // gone. A code being used is answered on the socket, to say why not.
      final device = query['d'];
      if (query['x'] != '1' && device != null && keyOf(device) == null) {
        req.response.statusCode = HttpStatus.forbidden;
        await req.response.close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(req);
      ws.pingInterval = const Duration(seconds: 20);
      await accept(SocketPipe(ws), query);
    });
  }

  /// A phone on [pipe], from this network or through the relay, asking
  /// with [query]: its id ('d'), and 'x' when it is using its code.
  Future<void> accept(RemotePipe pipe, Map<String, String> query) async {
    if (_sealer == null) {
      await pipe.close(4503, 'off');
      return;
    }
    final device = query['d'];
    if (query['x'] == '1') {
      await _exchange(pipe, device);
      return;
    }
    // A phone with its own key says which it is; one paired before has
    // the shared key.
    final own = device == null ? null : keyOf(device);
    if (device != null && own == null) {
      await pipe.close(4403, 'not paired');
      return;
    }
    final client = _Client(pipe, device: device, sealer: own == null ? null : Sealer(own));
    pipe.messages.listen(
      (data) => unawaited(_receive(client, data)),
      onDone: () => _gone(client),
      onError: (_) => _gone(client),
      cancelOnError: true,
    );
  }

  /// Codes being used now, so one cannot be used twice at once.
  final _exchanging = <String>{};

  /// A phone using its code: proves it has it, and it and this computer
  /// agree on its key (`PairingExchange`). Said in the clear, as nothing
  /// secret passes: what passes cannot give the key.
  Future<void> _exchange(RemotePipe pipe, String? device) async {
    Future<void> refuse(String why) async {
      pipe.add(jsonEncode({'type': 'refused', 'why': why}));
      await pipe.close(4403, why);
    }

    final secret = device == null ? null : secretOf(device);
    if (device == null || secret == null || _exchanging.contains(device)) {
      await refuse('used');
      return;
    }
    _exchanging.add(device);
    // Read without letting go: letting go of a WebSocket's stream closes it.
    final said = StreamIterator(pipe.messages);
    try {
      final got = await said.moveNext().timeout(const Duration(seconds: 15));
      final first = got ? said.current : null;
      final m = first is String ? jsonDecode(first) : null;
      final answer = m is Map && m['type'] == 'exchange'
          ? await PairingExchange.answer(secret, device, m.cast())
          : null;
      // Used by someone else meanwhile.
      if (secretOf(device) != secret) return await refuse('used');
      if (answer == null) return await refuse('wrong');
      await onExchanged?.call(device, answer.key);
      pipe.add(jsonEncode(answer.message));
      await pipe.close(1000, 'paired');
    } on Object {
      await pipe.close(4408, 'too slow');
    } finally {
      _exchanging.remove(device);
      unawaited(said.cancel());
    }
  }

  /// The page phones open in a browser, read once; null where this build
  /// has none.
  final Future<Uint8List?> Function()? _loadPage;
  Future<RemotePage?>? _pageRead;

  Future<void> _page(HttpRequest req) async {
    try {
      if (req.method != 'GET' && req.method != 'HEAD') {
        req.response.statusCode = HttpStatus.methodNotAllowed;
        await req.response.close();
        return;
      }
      final page = await (_pageRead ??= () async {
        final bytes = await _loadPage?.call();
        return bytes == null ? null : RemotePage.read(bytes);
      }());
      final path = req.uri.path.substring(1);
      if (page == null) {
        req.response
          ..statusCode = path.isEmpty ? HttpStatus.ok : HttpStatus.notFound
          ..headers.contentType = ContentType.html
          ..write(path.isEmpty ? RemotePage.missing : '');
        await req.response.close();
        return;
      }
      await page.serve(req, path);
    } on Object {
      // The browser went away mid-answer.
    }
  }

  Future<void> stop() async {
    _sessions.removeListener(_onState);
    _chats?.removeListener(_onState);
    _conversations.removeListener(_onConversations);
    for (final c in [..._clients]) {
      await c.ws.close();
    }
    _clients.clear();
    await _stopScreen();
    await _server?.close(force: true);
    _server = null;
  }

  /// This Mac's addresses a phone can reach: the local network's and
  /// Tailscale's, loopback left out.
  static Future<List<String>> addresses() async {
    final out = <({String address, int rank})>[];
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLoopback) out.add((address: a.address, rank: addressRank(i.name, a.address)));
      }
    }
    // Stable: the system's own order within a rank.
    final sorted = [for (var i = 0; i < out.length; i++) (i: i, a: out[i])]
      ..sort((x, y) => x.a.rank != y.a.rank ? x.a.rank - y.a.rank : x.i - y.i);
    return [for (final x in sorted) x.a.address];
  }

  /// Which of this computer's addresses a phone should try first, lowest
  /// first. The Wi-Fi's and the wired network's first: a phone's browser
  /// only ever reaches the one in the code's link. Tailscale's (100.64.0.0/10)
  /// last, as the local network is faster when both work; between them, the
  /// networks of virtual machines, containers and VPNs, which a phone on
  /// the same Wi-Fi seldom reaches.
  static int addressRank(String interface, String address) {
    final o = address.split('.').map(int.tryParse).toList();
    if (o.length == 4 && o[0] == 100 && (o[1] ?? 0) >= 64 && (o[1] ?? 0) < 128) return 2;
    final virtual = RegExp(
      r'^(bridge|vmnet|vboxnet|docker|br-|veth|virbr|utun|tun|tap|ipsec|ppp|zt|wg|llw|awdl|anpi)'
      r'|vethernet|virtual|vpn|hyper-v|wsl',
      caseSensitive: false,
    );
    return virtual.hasMatch(interface) ? 1 : 0;
  }

  /// Turns phone [device] away now: its connections close.
  Future<void> drop(String device) async {
    for (final c in [..._clients.where((c) => c.device == device)]) {
      _gone(c);
      await c.ws.close(WebSocketStatus.policyViolation, 'unpaired');
    }
  }

  /// The phones connected now, by id (null for one paired before).
  Set<String?> get connectedDevices => {for (final c in _clients) c.device};

  Future<void> _send(_Client c, Map<String, Object?> message) async {
    final s = c.sealer ?? _sealer;
    if (s == null) return;
    try {
      c.ws.add(await s.seal(message));
    } on Object {
      _clients.remove(c);
    }
  }

  Future<void> _receive(_Client c, Object? data) async {
    final m = data is String ? await (c.sealer ?? _sealer)?.open(data) : null;
    if (m == null) {
      // Not sealed with this pairing's key: not a paired phone.
      await c.ws.close(WebSocketStatus.policyViolation, 'not paired');
      _clients.remove(c);
      return;
    }
    if (!c.paired) {
      c.paired = true;
      _clients.add(c);
    }
    final id = '${m['id'] ?? ''}';
    switch (m['type']) {
      case 'hello':
        c.name = '${m['name'] ?? ''}';
        if (c.device case final d?) onHello?.call(d, c.name);
        await _send(c, _state());
      case 'open':
        c.open.add(id);
        await _conversations.load(id);
        await _send(c, _conversation(id, from: 0));
      case 'close':
        c.open.remove(id);
      // Another computer of the person's asking how much room this one has.
      // A dev server on this computer, asked for from another of the person's.
      case 'forward':
        await _send(c, await answerForward(m.cast()));
      case 'load':
        await _send(c, {'type': 'load', ...loadToJson(await measureLoad())});
      case 'send':
        final s = _sessions.byId(id);
        final text = '${m['text'] ?? ''}'.trim();
        final page = BrowserPage.fromJson(m['page']);
        if (s != null && (text.isNotEmpty || page != null)) {
          await _conversations.send(
            s,
            text.isEmpty ? BrowserPage.bare : text,
            attachments: [?await _keep(page)],
          );
        }
      case 'answer':
        final p = _conversations
            .of(id)
            .items
            .whereType<PermissionPrompt>()
            .where((p) => p.requestId == m['request'])
            .firstOrNull;
        final answer = PermissionAnswer.values.asNameMap()[m['answer']];
        if (p != null && answer != null) _conversations.answerPermission(id, p, answer);
      case 'question':
        final p = _conversations
            .of(id)
            .items
            .whereType<PermissionPrompt>()
            .where((p) => p.requestId == m['request'])
            .firstOrNull;
        if (p == null || m['answers'] is! Map) return;
        p.answers
          ..clear()
          ..addAll((m['answers'] as Map).map((k, v) => MapEntry('$k', '$v')));
        _conversations.answerQuestion(id, p);
      case 'file':
        await _send(c, await _file(id, '${m['path'] ?? ''}'));
      case 'appState':
        final path = '${m['path'] ?? ''}';
        await _send(c, {
          'type': 'appState',
          'id': id,
          'path': path,
          'state': await _apps?.state(id, path),
          'asked': true,
        });
      case 'appSay':
        await _apps?.say(id, '${m['path'] ?? ''}', '${m['text'] ?? ''}');
      case 'appSave':
        await _apps?.save(id, '${m['path'] ?? ''}', m['state']);
      case 'design':
        final s = _sessions.byId(id);
        final bundle = s == null ? null : await designBundle('${s.cwd}/design');
        await _send(c, {'type': 'design', 'id': id, ...?bundle, if (bundle == null) 'none': true});
      case 'designWatch':
        // While the phone shows a chat's design: told when its files change.
        unawaited(c.designs.remove(id)?.cancel());
        final s = _sessions.byId(id);
        final dir = s == null ? null : Directory('${s.cwd}/design');
        if (m['on'] != true || dir == null || !dir.existsSync()) return;
        Timer? settle;
        c.designs[id] = dir.watch(recursive: true).listen((e) {
          if (e.path.endsWith('.helmy-saving')) return;
          settle?.cancel();
          settle = Timer(const Duration(milliseconds: 300), () {
            if (c.designs.containsKey(id)) unawaited(_send(c, {'type': 'designChanged', 'id': id}));
          });
        });
      case 'interrupt':
        _conversations.interrupt(id);
      case 'screen':
        await (m['on'] == true ? _watch(c) : _unwatch(c));
      case 'got':
        c.awaiting = false;
        _askFrame();
      case 'input':
        final screen = _screen;
        if (!c.watching || screen == null || m['input'] is! Map) return;
        final wrong = await screen.input((m['input'] as Map).cast());
        if (wrong != null) await _send(c, {'type': 'screen', 'on': true, 'trouble': _says(wrong)});
      // A chat moved here from another of the person's computers.
      case 'move':
        final (folder, found) = await _projectFor('${m['cwd'] ?? ''}', '${m['remote'] ?? ''}');
        final made = await _sessions.create(cwd: folder, title: '${m['title'] ?? ''}');
        if (made case Ok(value: final s)) {
          final items = [
            for (final j in (m['items'] as List? ?? const []).whereType<Map>())
              ChatItem.fromJson(j.cast()),
          ];
          final from = '${m['from'] ?? 'another computer'}';
          await _conversations.adopt(
            s.id,
            items,
            note: found
                ? 'Moved here from $from. The next message carries what was said.'
                : "Moved here from $from, whose project is not on this computer: it "
                      'starts in $folder. The next message carries what was said.',
          );
          await _send(c, {'type': 'moved', 'ask': m['ask'], 'id': s.id, 'found': found});
        }
      case 'new':
        final cwd = _sessions.sessions.where((s) => s.sideOf == null).firstOrNull?.cwd;
        final text = '${m['text'] ?? ''}'.trim();
        final page = BrowserPage.fromJson(m['page']);
        final made = await _sessions.create(
          cwd: '${m['cwd'] ?? cwd ?? Directory.current.path}',
          // A page sent without words: the chat is named after it.
          title: text.isEmpty && page != null ? page.name : null,
        );
        if (made case Ok(value: final s)) {
          await _send(c, {'type': 'made', 'id': s.id, 'ask': m['ask']});
          if (text.isNotEmpty || page != null) {
            await _conversations.send(
              s,
              text.isEmpty ? BrowserPage.bare : text,
              attachments: [?await _keep(page)],
              // Helmy on another computer starting a background agent here:
              // Helmy's words, never the person's.
              from: m['from'] is String && '${m['from']}'.startsWith('Helmy, ')
                  ? '${m['from']}'
                  : null,
            );
          }
        }
    }
  }

  /// Where a moved chat works: [cwd] when this computer has that folder, a
  /// project it knows whose `origin` is [remote], or (not found) where it
  /// last worked.
  Future<(String, bool)> _projectFor(String cwd, String remote) async {
    if (cwd.isNotEmpty && Directory(cwd).existsSync()) return (cwd, true);
    final known = {
      for (final s in _sessions.sessions) ...[?s.repo, s.cwd],
    }.where((d) => Directory(d).existsSync());
    if (remote.isNotEmpty) {
      for (final d in known) {
        if (await originOf(d) == remote) return (d, true);
      }
    }
    final last = _sessions.sessions.where((s) => s.sideOf == null).firstOrNull?.cwd;
    return (last != null && Directory(last).existsSync() ? last : homeDir, false);
  }

  /// Every chat and its threads, for the phone's list.
  Map<String, Object?> _state() {
    final chats = _chats;
    return {
      'type': 'state',
      'chats': [
        for (final c in chats?.chats ?? const [])
          {
            ...c.toJson(),
            'threads': [for (final t in chats!.threadsOf(c.id)) _thread(t)],
          },
      ],
      // Threads in no chat (no chats here): each its own row.
      'loose': [
        for (final s in _sessions.sessions)
          if (s.sideOf == null && (s.chatId == null || chats?.byId(s.chatId!) == null)) _thread(s),
      ],
    };
  }

  Map<String, Object?> _thread(Session s) {
    final c = _conversations.of(s.id);
    final last = c.items
        .whereType<AssistantText>()
        .where((a) => a.text.trim().isNotEmpty)
        .lastOrNull;
    return {
      'id': s.id,
      'title': s.title,
      'cwd': s.cwd,
      'updatedAt': s.updatedAt.toIso8601String(),
      'archived': s.archived,
      'busy': c.busy,
      'needsYou': c.pendingPrompts > 0,
      'heldUntil': c.heldUntil?.toIso8601String(),
      'last': last == null ? '' : last.text.trim().split('\n').first,
      'design': File('${s.cwd}/design/canvas.json').existsSync(),
    };
  }

  /// [id]'s conversation from item [from] on: all of it when a phone opens
  /// it, then what changed at its end as it goes.
  Map<String, Object?> _conversation(String id, {required int from}) {
    final c = _conversations.of(id);
    return {
      'type': 'conversation',
      'id': id,
      'from': from,
      'items': [for (final i in c.items.skip(from)) _live(i)],
      'busy': c.busy,
      'heldUntil': c.heldUntil?.toIso8601String(),
    };
  }

  /// An item as it is now. Saved, a waiting approval reads as cancelled (a
  /// restart ends what asked); sent live, it still waits, so the phone can answer it.
  static Map<String, Object?> _live(ChatItem i) => switch (i) {
    PermissionPrompt(decision: .pending) => {...i.toJson(), 'decision': 'pending'},
    _ => i.toJson(),
  };

  /// A file a conversation shows (a picture made, one in an answer), for
  /// the phone to show too. Only a file that conversation names is given:
  /// a phone cannot ask for anything else on this Mac.
  Future<Map<String, Object?>> _file(String id, String path) async {
    Map<String, Object?> no(String why) => {'type': 'file', 'path': path, 'trouble': why};
    final named = jsonEncode([for (final i in _conversations.of(id).items) i.toJson()]);
    // A chat's own apps are its, shown yet or not.
    final app = path.isNotEmpty && await _apps?.page(id, path) != null;
    if (path.isEmpty || !(named.contains(path) || app)) return no('That file is not in this chat.');
    final f = File(path);
    if (!f.existsSync()) return no('That file is no longer on the Mac.');
    if (f.lengthSync() > 25 * 1024 * 1024) return no('That file is too big to send to the phone.');
    return {'type': 'file', 'path': path, 'data': base64.encode(await f.readAsBytes())};
  }

  /// A phone gone: no longer watching either.
  void _gone(_Client c) {
    _clients.remove(c);
    for (final w in c.designs.values) {
      unawaited(w.cancel());
    }
    c.designs.clear();
    if (c.watching) unawaited(_unwatch(c));
  }

  Iterable<_Client> get _watchers => _clients.where((c) => c.watching);

  /// What went wrong with the screen, as the phone shows it.
  static String _says(String why) => switch (why) {
    'off' => "Showing this Mac is turned off, in Helmy's Settings, under Phone, on the Mac.",
    'record' =>
      'Helmy on the Mac needs the Screen Recording permission. On the Mac, open System '
          'Settings, Privacy & Security, Screen & System Audio Recording, and turn Helmy on.',
    'accessibility' =>
      'You can see the Mac, but Helmy there needs the Accessibility permission to click and '
          'type. On the Mac, open System Settings, Privacy & Security, Accessibility, and turn '
          'Helmy on.',
    final other => other,
  };

  Future<void> _watch(_Client c) async {
    final screen = _screen;
    if (screen == null || !screenAllowed()) {
      await _send(c, {
        'type': 'screen',
        'on': false,
        'trouble': _says(screen == null ? 'This computer cannot share its screen.' : 'off'),
      });
      return;
    }
    final names = {..._watchers.map((w) => w.name), c.name}.where((n) => n.isNotEmpty).toList();
    final who = names.isEmpty ? 'A phone' : names.join(' and ');
    final wrong = await screen.start(
      mark: '$who ${names.length > 1 ? 'are' : 'is'} viewing this screen',
    );
    if (wrong != null) {
      await _send(c, {'type': 'screen', 'on': false, 'trouble': _says(wrong)});
      return;
    }
    c
      ..watching = true
      ..awaiting = false;
    await _send(c, {'type': 'screen', 'on': true});
    _askFrame();
  }

  Future<void> _unwatch(_Client c) async {
    c
      ..watching = false
      ..awaiting = false;
    if (_watchers.isEmpty) await _stopScreen();
  }

  Future<void> _stopScreen() async {
    _frameLate?.cancel();
    await _screen?.stop();
  }

  Timer? _frameLate;

  /// The next frame, once every phone watching has the last one; a phone
  /// that has not said so in two seconds is not waited for.
  void _askFrame() {
    if (_watchers.isEmpty || _watchers.any((w) => w.awaiting)) return;
    _frameLate?.cancel();
    _screen?.next();
  }

  Future<void> _onFrame(Uint8List jpeg) async {
    for (final c in [..._watchers.where((w) => !w.awaiting)]) {
      final s = c.sealer ?? _sealer;
      if (s == null) continue;
      c.awaiting = true;
      try {
        c.ws.add(await s.sealBytes(jpeg));
      } on Object {
        _gone(c);
      }
    }
    _frameLate?.cancel();
    _frameLate = Timer(const Duration(seconds: 2), () {
      for (final c in _watchers) {
        c.awaiting = false;
      }
      _askFrame();
    });
  }

  /// Ends every phone's view of the screen: turned off in Settings.
  Future<void> endScreen() async {
    if (_watchers.isEmpty) return;
    _onScreenStopped('off');
    await _stopScreen();
  }

  void _onScreenStopped(String why) {
    for (final c in [..._watchers]) {
      c
        ..watching = false
        ..awaiting = false;
      unawaited(
        _send(c, {
          'type': 'screen',
          'on': false,
          'trouble': switch (why) {
            'mark' => 'Sharing was stopped on the Mac.',
            'off' => _says('off'),
            _ => 'Sharing stopped on the Mac: $why',
          },
        }),
      );
    }
    _frameLate?.cancel();
  }

  Timer? _stateLater;

  void _onState() {
    // Many changes come together (a save per field): one message for them.
    _stateLater?.cancel();
    _stateLater = Timer(const Duration(milliseconds: 250), () {
      final m = _state();
      for (final c in [..._clients]) {
        unawaited(_send(c, m));
      }
    });
  }

  Timer? _convLater;

  void _onConversations() {
    _onState();
    // Streaming answers change many times a second: at most four a second
    // to each phone, each the end that changed.
    _convLater ??= Timer(const Duration(milliseconds: 250), () {
      _convLater = null;
      for (final c in [..._clients]) {
        for (final id in c.open) {
          final n = _conversations.of(id).items.length;
          final sent = c.sent[id] ?? 0;
          // The last few again too: the latest answer grows, and an
          // approval near the end can be answered.
          final from = (sent < n ? sent : n) - 3;
          c.sent[id] = n;
          unawaited(_send(c, _conversation(id, from: from < 0 ? 0 : from)));
        }
      }
    });
  }
}

/// One phone's connection, wherever it comes from: a WebSocket on this
/// network, or a channel through the relay.
abstract class RemotePipe {
  /// What the phone sends: text (sealed messages) or bytes.
  Stream<Object?> get messages;

  void add(Object data);

  Future<void> close([int? code, String? reason]);
}

/// A phone's WebSocket on this network.
class SocketPipe implements RemotePipe {
  SocketPipe(this.ws);
  final WebSocket ws;

  @override
  Stream<Object?> get messages => ws;

  @override
  void add(Object data) => ws.add(data);

  @override
  Future<void> close([int? code, String? reason]) => ws.close(code, reason);
}

class _Client {
  _Client(this.ws, {this.device, this.sealer});
  final RemotePipe ws;

  /// Which phone, and its own key's sealer; both null for one paired before.
  final String? device;
  final Sealer? sealer;
  bool paired = false;

  /// What it calls itself, from its hello.
  String name = '';

  /// Whether it is watching the screen, and has a frame it has not yet
  /// said it got.
  bool watching = false;
  bool awaiting = false;

  /// The conversations it has open, and how many items it was sent of each.
  final open = <String>{};
  final sent = <String, int>{};

  /// The designs it has open, by chat: their folders watched.
  final designs = <String, StreamSubscription<FileSystemEvent>>{};
}
