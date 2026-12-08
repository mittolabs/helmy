import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'remote_link.dart';

/// The most one answer carries between computers: a page and its pieces, not
/// a download.
const forwardLimit = 20 * 1024 * 1024;

/// A port on the paired computer's own loopback, asked for over the sealed
/// link: what a dev server there answers [method] [path] with. Run on the
/// computer that has the port; only ever 127.0.0.1, so nothing else on its
/// network is reachable this way.
Future<Map<String, Object?>> answerForward(Map<String, Object?> m) async {
  final ask = m['ask'];
  final port = (m['port'] as num?)?.toInt() ?? 0;
  Map<String, Object?> no(String why) => {'type': 'forward', 'ask': ask, 'trouble': why};
  if (port < 1 || port > 65535) return no('No such port.');
  final path = '${m['path'] ?? '/'}';
  if (!path.startsWith('/')) return no('Not a path.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final req = await client.openUrl(
      '${m['method'] ?? 'GET'}',
      Uri.parse('http://127.0.0.1:$port$path'),
    );
    req.followRedirects = false;
    for (final e in ((m['headers'] as Map?) ?? const {}).entries) {
      final k = '${e.key}'.toLowerCase();
      if (k == 'host' || k == 'connection' || k == 'content-length') continue;
      req.headers.set(k, '${e.value}');
    }
    final body = m['body'];
    if (body is String && body.isNotEmpty) req.add(base64.decode(body));
    final res = await req.close().timeout(const Duration(seconds: 30));
    final bytes = <int>[];
    await for (final chunk in res) {
      bytes.addAll(chunk);
      if (bytes.length > forwardLimit) return no('Its answer is over 20 MB.');
    }
    final headers = <String, String>{};
    res.headers.forEach((k, v) {
      if (k == 'transfer-encoding' || k == 'connection' || k == 'content-length') return;
      headers[k] = v.join(', ');
    });
    return {
      'type': 'forward',
      'ask': ask,
      'status': res.statusCode,
      'headers': headers,
      'body': base64.encode(bytes),
    };
  } on SocketException {
    return no('Nothing is listening on port $port there.');
  } on Object catch (e) {
    return no('$e');
  } finally {
    client.close(force: true);
  }
}

/// A port on this computer that stands for [remotePort] on the computer at
/// the other end of [link]: each request is sent across and its answer
/// played back. Plain requests only; a live reload socket does not cross.
class PortForward {
  PortForward._(this._server, this.remotePort);

  final HttpServer _server;
  final int remotePort;

  /// Where to open it here.
  Uri get url => Uri.parse('http://localhost:${_server.port}/');

  static Future<PortForward> start(RemoteLink link, int remotePort) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final f = PortForward._(server, remotePort);
    server.listen((req) => unawaited(f._relay(link, req)));
    return f;
  }

  Future<void> _relay(RemoteLink link, HttpRequest req) async {
    final res = req.response;
    try {
      final body = await req.fold<List<int>>([], (a, b) => a..addAll(b));
      final headers = <String, String>{};
      req.headers.forEach((k, v) => headers[k] = v.join(', '));
      final got = await link.forward(
        port: remotePort,
        method: req.method,
        path: req.uri.toString(),
        headers: headers,
        body: body,
      );
      if (got == null) {
        res.statusCode = HttpStatus.gatewayTimeout;
        res.write('The other computer did not answer.');
      } else if (got['trouble'] case final String why) {
        res.statusCode = HttpStatus.badGateway;
        res.write(why);
      } else {
        res.statusCode = (got['status'] as num?)?.toInt() ?? 502;
        for (final e in ((got['headers'] as Map?) ?? const {}).entries) {
          res.headers.set('${e.key}', '${e.value}');
        }
        res.add(base64.decode('${got['body'] ?? ''}'));
      }
    } on Object catch (e) {
      res.statusCode = HttpStatus.badGateway;
      res.write('$e');
    }
    await res.close();
  }

  Future<void> stop() => _server.close(force: true);
}
