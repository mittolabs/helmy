import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/utils/result.dart';

import 'support/echo_engine.dart';
import 'support/storage.dart';

/// `/clear` starts a fresh session in the same chat, as in Claude Code.
void main() {
  test('after /clear the next message starts fresh, handed nothing from before', () async {
    final root = await Directory.systemTemp.createTemp('clear');
    final storage = storageAt(root);
    final sessions = SessionRepositoryLocal(storage);
    final meter = UsageMeter();
    final engine = EchoEngine(['Done.']);
    final repo = ConversationRepositoryEngines(
      engines: EngineRegistry([engine]),
      router: HeadroomRouter(meter),
      meter: meter,
      storage: storage,
      sessions: sessions,
    );
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 1000 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(done(), isTrue);
    }

    final s = (await sessions.create(cwd: root.path) as Ok).value as Session;
    await repo.send(s, 'The secret word is pelican');
    await until(() => !repo.of(s.id).busy && engine.sent.length == 1);

    await repo.clear(s.id);
    expect(repo.of(s.id).items.last, isA<Notice>());
    expect(repo.of(s.id).items.whereType<UserMessage>(), hasLength(1), reason: 'still on screen');

    await repo.send(sessions.byId(s.id)!, 'What is the word?');
    await until(() => !repo.of(s.id).busy && engine.sent.length == 2);
    expect(engine.launches.last.resumeId, isNull, reason: 'a new session');
    expect(engine.sent.last, 'What is the word?', reason: 'nothing handed over');

    final listed = await repo.commands(s);
    expect(listed.where((c) => c.name == 'clear'), hasLength(1));

    repo.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await storage.flush();
    await deleteFolder(root);
  });
}
