import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../utils/platform.dart';
import 'browser/browser_tools.dart';
import 'chat_app_tools.dart';
import 'vault_tools.dart';
import 'agent_tools.dart';
import 'devices.dart';
import 'hands/hands_tools.dart';
import 'mac/mac_tools.dart';
import '../../utils/image_size.dart';
import '../../domain/device_outline.dart';
import 'watch_service.dart';
import '../../domain/models/tool_server.dart';
import 'skill_store.dart';

export '../../utils/image_size.dart';

/// Helmy's own tools, given to every connection: a small MCP server on this
/// computer only (127.0.0.1, at an address with a secret in it), speaking
/// MCP's plain JSON over HTTP. Its tools: watch a video, and see and use a
/// simulator or emulator.
class HelmyTools {
  HelmyTools(this._watch, [this._devices, this._browser, this._showDevice]);
  final WatchService _watch;
  final DeviceService? _devices;
  final BrowserTools? _browser;

  /// Background agents, for a chat's agent: set once conversations are ready.
  AgentTools? agents;

  /// Chat apps (games and things to use in the chat): set once
  /// conversations are ready.
  ChatAppTools? apps;

  /// Helmy's own skills, given to every connection.
  SkillStore? skills;

  /// Tool servers added to Helmy, given to every connection with its own.
  List<ToolServer> Function() servers = () => const [];

  /// The vault: secrets an agent uses by name and never sees.
  VaultTools? vault;

  /// What Helmy does on this Mac (keeping it awake, locking it, its sound):
  /// on a Mac only.
  MacTools? mac;

  /// Hands, for its own session and no other: set once it is ready.
  Future<Map<String, Object?>> Function(String name, Map args)? hands;

  /// The session Hands' agent asks as.
  static const handsSession = 'hands';

  /// Whether a session's agent may use the browser: off in a project that
  /// says so in Settings. Set once settings and sessions are ready.
  bool Function(String? session) browserAllowed = (_) => true;

  /// Whether agents may use the Device panel's devices, as Settings says.
  bool Function() devicesAllowed = () => true;

  /// Shows a session's Device panel; true when it could.
  final bool Function(String? session)? _showDevice;

  HttpServer? _server;
  final _secret = List.generate(24, (_) => Random.secure().nextInt(16).toRadixString(16)).join();

  /// The server's address, started on first ask; null when it cannot start.
  Future<String?> get url => _url ??= _start();
  Future<String?>? _url;

  /// The address for one session's runs: its tools then know which session
  /// asks, for the page in that session's Preview panel.
  Future<String?> urlFor(String? session) async {
    final base = await url;
    if (base == null || session == null) return base;
    return '$base?session=${Uri.encodeQueryComponent(session)}';
  }

  /// The tool names as each connection sees them, to allow without asking:
  /// watching only looks, the device tools act only on a simulator or
  /// emulator, and the Mac tools allowed are the ones easily undone.
  static final claudeTools = [
    'mcp__helmy__watch_video',
    for (final t in deviceTools) 'mcp__helmy__$t',
    for (final t in BrowserTools.names) 'mcp__helmy__$t',
    for (final t in AgentTools.names) 'mcp__helmy__$t',
    for (final t in ChatAppTools.names) 'mcp__helmy__$t',
    for (final t in VaultTools.names) 'mcp__helmy__$t',
    for (final t in MacTools.free) 'mcp__helmy__$t',
    for (final t in MacTools.use) 'mcp__helmy__$t',
  ];

  static const deviceTools = [
    'device_list',
    'device_read',
    'device_act',
    'device_logs',
    'device_set',
    'device_screen',
    'device_tap',
    'device_swipe',
    'device_type',
    'device_home',
    'device_install',
    'device_launch',
  ];

  Future<String?> _start() async {
    try {
      final server = _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) => unawaited(_handle(r)));
      return 'http://127.0.0.1:${server.port}/mcp/$_secret';
    } on Object {
      return null;
    }
  }

  Future<void> close() async => _server?.close(force: true);

  Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    try {
      if (r.uri.path != '/mcp/$_secret') {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      if (r.method != 'POST') {
        res.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final message = jsonDecode(await utf8.decodeStream(r)) as Map<String, Object?>;
      final id = message['id'];
      // A notification asks nothing back.
      if (id == null) {
        res.statusCode = HttpStatus.accepted;
        return;
      }
      final reply = await answer(
        '${message['method']}',
        (message['params'] as Map?) ?? const {},
        session: r.uri.queryParameters['session'],
      );
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode({'jsonrpc': '2.0', 'id': id, ...reply}));
    } on Object catch (e) {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({'error': '$e'}));
    } finally {
      await res.close();
    }
  }

  /// The answer to one request: `{result: ...}` or `{error: ...}`.
  Future<Map<String, Object?>> answer(String method, Map params, {String? session}) async =>
      switch (method) {
        'initialize' => {
          'result': {
            'protocolVersion': params['protocolVersion'] ?? '2025-06-18',
            'capabilities': {'tools': <String, Object?>{}},
            'serverInfo': {'name': 'helmy', 'version': '1'},
          },
        },
        'ping' => {'result': <String, Object?>{}},
        // Two tools and no more: what it reads at every step is kept small.
        'tools/list' when session == handsSession => {
          'result': {'tools': HandsTools.list},
        },
        'tools/list' => {
          'result': {
            'tools': [
              {
                'name': 'watch_video',
                'description':
                    'Watch a video on this computer: see frames spread across it, with when each '
                    'is, and hear what is said in it, as text with where each part starts. Use it '
                    'whenever you are asked to watch, look at, describe or check a video, or what '
                    'happens or is said in it. Give the full path.',
                'inputSchema': {
                  'type': 'object',
                  'properties': {
                    'path': {'type': 'string', 'description': 'The video file, as a full path.'},
                  },
                  'required': ['path'],
                },
                'annotations': {'readOnlyHint': true, 'title': 'Watch a video'},
              },
              if (_devices != null && devicesAllowed()) ..._deviceToolList,
              if (_browser != null && browserAllowed(session)) ...BrowserTools.list,
              if (agents != null) ...AgentTools.list,
              if (apps != null) ...ChatAppTools.list,
              if (vault != null) ...VaultTools.list,
              if (mac != null) ...MacTools.list,
              if (mac?.control != null) ...MacTools.useList,
            ],
          },
        },
        'tools/call' => {'result': await _call(params, session)},
        _ => {
          'error': {'code': -32601, 'message': 'No such method: $method'},
        },
      };

  Future<Map<String, Object?>> _call(Map params, [String? session]) async {
    Map<String, Object?> says(String text, {bool error = false}) => {
      'content': [
        {'type': 'text', 'text': text},
      ],
      'isError': error,
    };
    final name = '${params['name']}';
    if (session == handsSession || HandsTools.names.contains(name)) {
      final does = hands;
      if (session != handsSession || does == null || !HandsTools.names.contains(name)) {
        return says('No such tool.', error: true);
      }
      return does(name, (params['arguments'] as Map?) ?? const {});
    }
    if (BrowserTools.names.contains(name) && _browser != null) {
      if (!browserAllowed(session)) {
        return says(
          'The browser is turned off for this project, in Settings > Projects. '
          'Ask the user to turn it on if a page is needed.',
          error: true,
        );
      }
      return _browser.call(name, (params['arguments'] as Map?) ?? const {}, session);
    }
    if (AgentTools.names.contains(name) && agents != null) {
      return agents!.call(name, (params['arguments'] as Map?) ?? const {}, session);
    }
    if (ChatAppTools.names.contains(name) && apps != null) {
      return apps!.call(name, (params['arguments'] as Map?) ?? const {}, session);
    }
    if (VaultTools.names.contains(name) && vault != null) {
      return vault!.call(name, (params['arguments'] as Map?) ?? const {}, session);
    }
    if (MacTools.names.contains(name) && mac != null) {
      return mac!.call(name, (params['arguments'] as Map?) ?? const {}, session);
    }
    if (deviceTools.contains(name) && _devices != null) {
      if (!devicesAllowed()) {
        return says(
          'Using devices is turned off in Settings > General. Ask the user to turn it on if '
          'the app needs trying on a device.',
          error: true,
        );
      }
      return _device(name, (params['arguments'] as Map?) ?? const {}, says, session);
    }
    if (name != 'watch_video') return says('No such tool.', error: true);
    var path = '${(params['arguments'] as Map?)?['path'] ?? ''}'.trim();
    if (path.startsWith('~')) path = '$homeDir${path.substring(1)}';
    if (path.isEmpty || !File(path).existsSync()) return says('No file at $path.', error: true);
    if (await _watch.unavailableReason() case final why?) return says(why, error: true);
    final seen = await _watch.watch(path);
    if (seen == null) return says("$path isn't a video that can be read.", error: true);
    String time(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    final about = [
      'Watched ${path.split(Platform.pathSeparator).last}: ${time(seen.length)} long, '
          '${seen.width}x${seen.height}, ${seen.frames.length} frames below, each with when it is.',
      if (!seen.hasSound)
        'It has no sound.'
      else if (seen.transcript != null)
        'What is said:\n${seen.transcript}'
      else if ('${seen.heard}'.contains('not allowed'))
        'It has sound, but Helmy is not allowed to recognize speech on this computer, so '
            'what is said is unknown. Tell the user, and give them this link, which opens '
            'the setting: [Allow speech recognition](helmy://fix/allow-speech). Do not guess '
            'what is said.'
      else
        'It has sound, but the words could not be made out here: ${seen.heard}. Say so; '
            'do not guess what is said.',
    ].join('\n\n');
    return {
      'content': [
        {'type': 'text', 'text': about},
        for (final f in seen.frames) ...[
          {'type': 'text', 'text': 'At ${time(f.at)}:'},
          {
            'type': 'image',
            'mimeType': 'image/jpeg',
            'data': base64Encode(File(f.path).readAsBytesSync()),
          },
        ],
      ],
      'isError': false,
    };
  }

  static Map<String, Object?> _tool(
    String name,
    String title,
    String description, {
    Map<String, Object?> properties = const {},
    List<String> required = const [],
    bool readOnly = false,
  }) => {
    'name': name,
    'description': description,
    'inputSchema': {
      'type': 'object',
      'properties': {
        'device': {
          'type': 'string',
          'description': 'The device id from device_list; the running one when left out.',
        },
        ...properties,
      },
      'required': required,
    },
    'annotations': {'readOnlyHint': readOnly, 'title': title},
  };

  static final _deviceToolList = [
    _tool(
      'device_list',
      'List devices',
      'The iOS simulators and Android emulators on this computer, the phones it reaches, '
          'which are running, and their ids. Use the device tools to try an app you built on a '
          'phone: see its screen, tap, swipe, type and go home. A real iPhone takes only '
          'device_install, device_launch and device_logs: Apple lets only simulators be '
          'watched and tapped.',
      readOnly: true,
    ),
    _tool(
      'device_read',
      "Read a device's screen",
      "What is on the device's screen, as text: each button, field and label with a ref "
          'like [d4] to act on with device_act. Faster and far cheaper than a picture: read '
          'rather than look, unless how it looks matters. Starts the device if it is not running.',
      readOnly: true,
    ),
    _tool(
      'device_act',
      'Use a device',
      'Does several steps in order, then answers with the screen read again. Put every step '
          'you already know in one call. Steps: {"do":"tap","ref":"d4"} or {"do":"tap","x":..,'
          '"y":..}, {"do":"type","text":"…"} (into what has focus; tap the field first), '
          '{"do":"press","key":"Enter"} (Enter, Backspace, Home), {"do":"swipe","dir":"up"} '
          '(up, down, left, right: a screen\'s worth), {"do":"wait","ms":800}. Refs come from '
          'the last device_read or device_act.',
      properties: {
        'steps': {
          'type': 'array',
          'items': {'type': 'object'},
          'description': 'The steps, in order.',
        },
      },
      required: ['steps'],
    ),
    _tool(
      'device_logs',
      "A device's logs",
      'Recent log lines from the device, newest last: what an app printed and the errors it '
          "hit. Without app, every installed app's (iOS) or warnings and errors (Android); "
          'with app (its process or package name), only its own; with find, only lines '
          'holding those words. Check here when something in the app does not work.',
      properties: {
        'app': {'type': 'string', 'description': 'The process (iOS) or package (Android) name.'},
        'find': {'type': 'string', 'description': 'Words the lines must hold.'},
        'minutes': {'type': 'number', 'description': 'How far back; 2 to start with.'},
      },
      readOnly: true,
    ),
    _tool(
      'device_set',
      "Change a device's settings",
      'What an app is checked against. One of: {"do":"text_size","size":"small|normal|large|'
          'larger|accessibility"}, {"do":"appearance","dark":true}, {"do":"location","lat":..,'
          '"lon":..} (no lat and lon: its own place again; iOS simulators and Android emulators), '
          '{"do":"open_url","url":"https://… or myapp://…"}, and on iOS simulators '
          '{"do":"status_bar","clean":true} (9:41, full battery, for screenshots), '
          '{"do":"reset_permissions"} (every app asks again), {"do":"push","bundle":"com.example.app",'
          '"payload":{APNs JSON}}.',
      properties: {
        'do': {'type': 'string'},
      },
      required: ['do'],
    ),
    _tool(
      'device_screen',
      "See a device's screen",
      "A picture of the device's screen now, with its size in the units device_tap takes. "
          'Starts the device if it is not running.',
      readOnly: true,
    ),
    _tool(
      'device_tap',
      'Tap a device',
      'Taps the device at x, y: points on iOS, pixels on Android, as device_screen gives.',
      properties: {
        'x': {'type': 'number'},
        'y': {'type': 'number'},
      },
      required: ['x', 'y'],
    ),
    _tool(
      'device_swipe',
      'Swipe on a device',
      'Swipes from x1, y1 to x2, y2, in the units device_tap takes.',
      properties: {
        for (final k in ['x1', 'y1', 'x2', 'y2']) k: {'type': 'number'},
      },
      required: ['x1', 'y1', 'x2', 'y2'],
    ),
    _tool(
      'device_type',
      'Type on a device',
      'Types text into whatever has focus on the device.',
      properties: {
        'text': {'type': 'string'},
      },
      required: ['text'],
    ),
    _tool('device_home', 'Press home', "Presses the device's home button."),
    _tool(
      'device_install',
      'Install an app on a device',
      'Installs a built app: a .app (built for a simulator, or for a device to go on a real '
          'iPhone), an .ipa, or an .apk. Then device_launch opens it.',
      properties: {
        'path': {'type': 'string', 'description': 'The built .app, .ipa or .apk.'},
      },
      required: ['path'],
    ),
    _tool(
      'device_launch',
      'Open an app on a device',
      'Opens an installed app, closing it first if it is open. On a real iPhone, what it '
          'prints from then on is what device_logs gives.',
      properties: {
        'app': {'type': 'string', 'description': 'Its bundle id (iOS) or package (Android).'},
      },
      required: ['app'],
    ),
  ];

  /// Each device's elements by ref, from its last reading.
  final _refs = <String, Map<String, ScreenElement>>{};

  /// [d]'s screen read as text, its refs kept for device_act.
  Future<Map<String, Object?>> _read(
    DeviceService devices,
    Device d,
    Map<String, Object?> Function(String, {bool error}) says,
    bool shown,
  ) async {
    final raw = await devices.describe(d);
    if (raw == null) {
      return says(
        "${d.name}'s screen can't be read as text now. device_screen shows it.",
        error: true,
      );
    }
    final elements = d.ios ? iosElements(raw) : androidElements(raw);
    _refs[d.id] = {for (final e in elements) e.ref: e};
    return says(
      '${outline(d.name, elements)}'
      '${shown ? '\n\nThe user sees it live in the Device panel.' : ''}',
    );
  }

  /// One step of device_act; null when it went, else what went wrong.
  Future<String?> _step(
    DeviceService devices,
    Device d,
    Map step,
    Map<String, ScreenElement> refs,
  ) async {
    double? n(String k) => (step[k] as num?)?.toDouble();
    switch ('${step['do']}') {
      case 'tap':
        final ref = step['ref'] as String?;
        final (double, double)? at = ref != null
            ? (refs[ref] == null ? null : centerOf(refs[ref]!))
            : (n('x') != null && n('y') != null ? (n('x')!, n('y')!) : null);
        if (at == null) {
          return ref == null ? 'give a ref, or x and y' : 'no $ref on the screen read last';
        }
        return await devices.tap(d, at.$1, at.$2) ? null : 'the tap did not reach the device';
      case 'type':
        return await devices.type(d, '${step['text'] ?? ''}')
            ? null
            : 'the typing did not reach it';
      case 'press':
        final key = '${step['key'] ?? 'Enter'}';
        if (key == 'Home') return await devices.home(d) ? null : 'home did not reach it';
        return await devices.keyPress(d, key) ? null : 'only Enter, Backspace and Home are pressed';
      case 'swipe':
        // A screen's worth, from the middle, measured on the screen read last.
        final all = refs.values;
        final w = all.isEmpty
            ? (d.ios ? 400.0 : 1080.0)
            : all.map((e) => e.x + e.width).reduce((a, b) => a > b ? a : b);
        final h = all.isEmpty
            ? (d.ios ? 870.0 : 2400.0)
            : all.map((e) => e.y + e.height).reduce((a, b) => a > b ? a : b);
        final (cx, cy) = (w / 2, h / 2);
        final to = switch ('${step['dir'] ?? 'up'}') {
          'down' => (cx, cy + h * .35),
          'left' => (cx - w * .35, cy),
          'right' => (cx + w * .35, cy),
          _ => (cx, cy - h * .35),
        };
        return await devices.swipe(d, (cx, cy), to) ? null : 'the swipe did not reach it';
      case 'wait':
        await Future<void>.delayed(
          Duration(milliseconds: (n('ms') ?? 500).clamp(0, 10000).toInt()),
        );
        return null;
    }
    return 'unknown step "${step['do']}"';
  }

  Future<Map<String, Object?>> _device(
    String name,
    Map args,
    Map<String, Object?> Function(String, {bool error}) says, [
    String? session,
  ]) async {
    final devices = _devices!;
    final all = await devices.list();
    if (name == 'device_list') {
      if (all.isEmpty) {
        return says(
          'There is no simulator or emulator here. Xcode brings iOS simulators; '
          'Android Studio, Android emulators.',
        );
      }
      return says(
        [
          for (final d in all)
            '${d.id}: ${d.name}${d.runtime.isEmpty ? '' : ' (${d.runtime})'}'
                '${d.realIphone
                    ? ', a real iPhone: install, launch and logs only'
                    : d.booted
                    ? ', running'
                    : ''}',
        ].join('\n'),
      );
    }
    final wanted = args['device'] as String?;
    // Left out, the device is one whose screen can be used: not a real iPhone.
    final usable = all.where((x) => !x.realIphone);
    var d = wanted == null
        ? (usable.where((x) => x.booted).firstOrNull ?? usable.firstOrNull)
        : all.where((x) => x.id == wanted).firstOrNull;
    if (d == null) return says('No such device. device_list gives the ids.', error: true);
    const onPhones = {'device_install', 'device_launch', 'device_logs'};
    if (d.realIphone && !onPhones.contains(name)) {
      return says(
        "${d.name} is a real iPhone: its screen can't be read, seen or used from here, since "
        'Apple lets only simulators be. Use a simulator for that; on this iPhone, '
        'device_install, device_launch and then device_logs work.',
        error: true,
      );
    }
    if (!d.booted) {
      if (!await devices.boot(d)) return says("${d.name} didn't start.", error: true);
      d = d.started;
    }
    // The user sees what the agent does: the device in the session's panel.
    final shown = _showDevice?.call(session) ?? false;
    if (d.ios &&
        !d.realIphone &&
        !onPhones.contains(name) &&
        name != 'device_screen' &&
        !await devices.iosInput()) {
      return says(
        'Taps and typing on iOS simulators need AXe, which is not installed. Tell the user, '
        'and give them this link, which installs it: '
        '[Install AXe](helmy://fix/install-device-input). Seeing the screen works without it.',
        error: true,
      );
    }
    double n(String k) => (args[k] as num?)?.toDouble() ?? 0;
    final bool ok;
    switch (name) {
      case 'device_screen':
        final bytes = await devices.screen(d);
        if (bytes == null) return says("${d.name}'s screen can't be read.", error: true);
        final size = imageSize(bytes);
        final scale = d.ios && size != null ? (size.$1 >= 1000 ? 3 : 2) : 1;
        final png = bytes.length > 3 && bytes[1] == 0x50;
        return {
          'content': [
            {
              'type': 'text',
              'text':
                  (size == null
                      ? '${d.name} now.'
                      : '${d.name} now: ${size.$1 ~/ scale} by ${size.$2 ~/ scale} '
                            '${d.ios ? 'points' : 'pixels'}, the units device_tap takes.') +
                  (shown
                      ? ' It shows live in the Device panel beside the conversation.'
                      : ' The Device panel is not on screen, so the user does not see it; '
                            'show them this picture if it matters.'),
            },
            {
              'type': 'image',
              'mimeType': png ? 'image/png' : 'image/jpeg',
              'data': base64Encode(bytes),
            },
          ],
          'isError': false,
        };
      case 'device_set':
        double? num_(String k) => (args[k] as num?)?.toDouble();
        final what = '${args['do'] ?? ''}';
        final took = switch (what) {
          'text_size' => await devices.textSize(
            d,
            DeviceText.values.asNameMap()['${args['size']}'] ?? DeviceText.normal,
          ),
          'appearance' => await devices.appearance(d, dark: args['dark'] == true),
          'location' => await devices.location(d, lat: num_('lat'), lon: num_('lon')),
          'open_url' => await devices.openUrl(d, '${args['url'] ?? ''}'),
          'status_bar' => await devices.cleanStatusBar(d, args['clean'] != false),
          'reset_permissions' => await devices.resetPermissions(d),
          'push' => await devices.push(
            d,
            '${args['bundle'] ?? ''}',
            args['payload'] is String ? args['payload'] as String : jsonEncode(args['payload']),
          ),
          _ => null,
        };
        if (took == null) {
          return says('No setting "$what". The tool\'s description lists them.', error: true);
        }
        return took
            ? says(
                'Done on ${d.name}.${shown ? ' The user sees it live in the Device panel.' : ''}',
              )
            : says(
                "${d.name} didn't take it${d.ios ? '' : ' (some settings are for iOS simulators, or Android emulators, only)'}.",
                error: true,
              );
      case 'device_install':
        final path = '${args['path'] ?? ''}'.trim();
        if (path.isEmpty) return says('Give the path of the built app.', error: true);
        final why = await devices.install(d, path);
        return why == null
            ? says('Installed on ${d.name}. device_launch opens it.')
            : says(why, error: true);
      case 'device_launch':
        final app = '${args['app'] ?? ''}'.trim();
        if (app.isEmpty) return says('Give its bundle id or package.', error: true);
        final why = await devices.launch(d, app);
        if (why != null) return says(why, error: true);
        return says(
          'Opened $app on ${d.name}.'
          '${d.realIphone ? ' What it prints from now on is what device_logs gives.' : ''}',
        );
      case 'device_logs':
        if (d.realIphone) {
          final lines = await devices.logs(d, find: args['find'] as String?) ?? const [];
          return says(
            lines.isEmpty
                ? 'Nothing printed yet. On a real iPhone, the logs are what an app opened with '
                      'device_launch prints.'
                : lines.join('\n'),
          );
        }
        final minutes = ((args['minutes'] as num?) ?? 2).clamp(1, 30).toInt();
        final find = args['find'] as String?;
        final lines = await devices.logs(
          d,
          app: args['app'] as String?,
          find: find,
          minutes: minutes,
        );
        if (lines == null) return says("${d.name}'s logs can't be read now.", error: true);
        if (lines.isEmpty) {
          final holding = find == null ? '' : ' holding "$find"';
          return says('Nothing in the last $minutes minutes$holding.');
        }
        return says(lines.join('\n'));
      case 'device_read':
        return _read(devices, d, says, shown);
      case 'device_act':
        final steps = (args['steps'] as List?)?.whereType<Map>().toList() ?? const [];
        if (steps.isEmpty) return says('Give the steps to do.', error: true);
        final refs = _refs[d.id] ?? const {};
        for (final (i, step) in steps.indexed) {
          final wrong = await _step(devices, d, step, refs);
          if (wrong != null) {
            final now = await _read(devices, d, says, shown);
            final text = ((now['content']! as List).first as Map)['text'];
            return says(
              'Step ${i + 1} (${step['do']}) did not go: $wrong'
              '${i > 0 ? ' The steps before it were done.' : ''}\n\n$text',
              error: true,
            );
          }
        }
        // A moment for the screen to settle before it is read.
        await Future<void>.delayed(const Duration(milliseconds: 400));
        return _read(devices, d, says, shown);
      case 'device_tap':
        ok = await devices.tap(d, n('x'), n('y'));
      case 'device_swipe':
        ok = await devices.swipe(d, (n('x1'), n('y1')), (n('x2'), n('y2')));
      case 'device_type':
        ok = await devices.type(d, '${args['text'] ?? ''}');
      default:
        ok = await devices.home(d);
    }
    return ok
        ? says(
            'Done. device_screen shows what it did.'
            '${shown ? ' The user sees it live in the Device panel.' : ''}',
          )
        : says("It didn't work.", error: true);
  }
}
