import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/utils/result.dart';

import 'support/echo_engine.dart';
import 'support/storage.dart';

/// A chat whose work spans other repositories: its agents get them too.
void main() {
  test("the chat's other folders reach the connection, and are kept", () async {
    final root = await Directory.systemTemp.createTemp('folders');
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
    final s = (await sessions.create(cwd: root.path) as Ok).value as Session;
    await sessions.save(s.copyWith(moreFolders: ['/code/api', '/code/web']));
    expect(Session.fromJson(sessions.byId(s.id)!.toJson()).moreFolders, ['/code/api', '/code/web']);

    await repo.send(sessions.byId(s.id)!, 'Rename the user field in both');
    for (var i = 0; i < 1000 && (engine.sent.isEmpty || repo.of(s.id).busy); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(engine.launches.single.moreFolders, ['/code/api', '/code/web']);

    repo.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await deleteFolder(root);
  });
}
