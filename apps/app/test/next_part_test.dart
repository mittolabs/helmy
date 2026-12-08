import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/services/approvals.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/storage_service.dart';
import 'package:helmy/domain/identity.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/domain/next_part.dart';
import 'package:helmy/domain/problem.dart';
import 'package:helmy/utils/result.dart';

import 'support/echo_engine.dart';
import 'support/storage.dart';

void main() {
  group('the note', () {
    test('is what follows the last marker, and leaves the answer', () {
      const text =
          'Built the backend.\n\nHELMY_NEXT: Backend done in apps/backend.\nNext: screens.';
      expect(nextPartIn(text), 'Backend done in apps/backend.\nNext: screens.');
      expect(withoutNextPart(text), 'Built the backend.');
      expect(nextPartIn('All done.'), isNull);
      expect(nextPartIn('Done.\nHELMY_NEXT:   '), isNull, reason: 'an empty note starts nothing');
    });

    test('never flashes while it arrives', () {
      expect(withoutNextPart('Built it.\nHELMY_N', streaming: true), 'Built it.');
      expect(withoutNextPart('Built it.\nHELMY_N'), 'Built it.\nHELMY_N');
    });

    test('the agent is told how to end a part, and to read narrowly', () {
      expect(helmyIdentity, contains('HELMY_NEXT:'));
      expect(helmyIdentity, contains('Search first'));
    });

    test("a next part's message is not the person asking", () {
      expect(Approvals.byThePerson(UserMessage('Build Spotly')), isTrue);
      expect(Approvals.byThePerson(UserMessage('push to main')..from = nextPartFrom), isFalse);
    });
  });

  group('parts', () {
    late Directory root;
    late SessionRepositoryLocal sessions;
    late ConversationRepositoryEngines repo;
    final stores = <StorageService>[];

    ConversationRepositoryEngines make(EchoEngine engine) {
      final storage = storageAt(root);
      stores.add(storage);
      final meter = UsageMeter();
      return ConversationRepositoryEngines(
        engines: EngineRegistry([engine]),
        router: HeadroomRouter(meter),
        meter: meter,
        storage: storage,
        sessions: sessions,
      );
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('parts');
      final storage = storageAt(root);
      stores.add(storage);
      sessions = SessionRepositoryLocal(storage);
    });
    tearDown(() async {
      repo.dispose();
      // What is still being saved lands before its folder goes.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      for (final s in stores) {
        await s.flush();
      }
      stores.clear();
      await root.delete(recursive: true);
    });

    Future<Session> chat() async =>
        (await sessions.create(cwd: root.path, title: 'Build it') as Ok).value as Session;

    /// A chat whose person is away: unattended work goes on by itself.
    Future<Session> away() async {
      final s = await chat();
      await sessions.save(s.copyWith(away: true));
      return sessions.byId(s.id)!;
    }

    Future<void> until(bool Function() done, {int tries = 1000}) async {
      for (var i = 0; i < tries && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(done(), isTrue);
    }

    test('away, a part ends with a note, and the next starts from it in a fresh context', () async {
      final engine = EchoEngine([
        'Backend built and tested.\n\nHELMY_NEXT: The backend is in apps/backend and its tests '
            'pass. Next: the explore screen, checked in the browser.',
        'Explore screen built. All done.',
      ]);
      repo = make(engine);
      final s = await away();
      await repo.send(s, 'Build Spotly on our stack');
      await until(() => engine.sent.length == 2 && !repo.of(s.id).busy);

      // The second part started a new thread, not the first one's.
      expect(engine.launches.map((l) => l.resumeId), [null, null]);
      expect(engine.sent.last, contains('The backend is in apps/backend'));
      // It was not handed the conversation again: only the note.
      expect(engine.sent.last, isNot(contains('Build Spotly on our stack')));

      final items = repo.of(s.id).items;
      // The note left the answer, and the person sees where the part ended.
      expect(items.whereType<AssistantText>().first.text, 'Backend built and tested.');
      expect(items.whereType<Notice>().single.text, startsWith('Part done.'));
      expect(items.whereType<UserMessage>().last.from, nextPartFrom);
      // The finished part ends there: no third.
      expect(engine.sent, hasLength(2));
    });

    test('a failed part, or a message from the person, stops it going on by itself', () async {
      final engine = EchoEngine(['Half built.\nHELMY_NEXT: Next: the rest.'])..failNext = true;
      repo = make(engine);
      final s = await away();
      await repo.send(s, 'Build it');
      await until(() => !repo.of(s.id).busy && engine.sent.length == 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(engine.sent, hasLength(1), reason: 'a failed part does not start another');
    });

    test('after many parts in a row, it waits for the person', () async {
      final engine = EchoEngine(['A part.\nHELMY_NEXT: Next: another part.']);
      repo = make(engine);
      final s = await away();
      await repo.send(s, 'Build it');
      await until(
        () => repo.of(s.id).items.whereType<Notice>().any((n) => n.text.contains('in a row')),
        // Twenty-one parts, each saved to disk: slow on a busy machine.
        tries: 6000,
      );
      expect(engine.sent, hasLength(ConversationRepositoryEngines.partsInARow + 1));
    });

    test('a large conversation gone cold is compacted before the message goes', () async {
      final engine = EchoEngine(['Done.']);
      repo = make(engine);
      final s = await chat();
      // Last worked in two hours ago, 160K tokens: its cache has gone cold.
      await sessions.save(
        sessions
            .byId(s.id)!
            .copyWith(
              size: 160000,
              lastEngineId: 'claude',
              updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
            ),
      );
      await repo.send(sessions.byId(s.id)!, 'Carry on');
      await until(() => !repo.of(s.id).busy && engine.sent.length == 1);
      expect(engine.compacted, 1, reason: 'compacted first');
      expect(engine.sent, ['Carry on'], reason: 'then the message, after it');
    });

    test('a large conversation still in cache, or a small one, is left as it is', () async {
      final engine = EchoEngine(['Done.']);
      repo = make(engine);
      final warm = await chat();
      await sessions.save(
        sessions
            .byId(warm.id)!
            .copyWith(
              size: 160000,
              lastEngineId: 'claude',
              updatedAt: DateTime.now().subtract(const Duration(minutes: 20)),
            ),
      );
      await repo.send(sessions.byId(warm.id)!, 'Carry on');
      final small = await chat();
      await sessions.save(
        sessions
            .byId(small.id)!
            .copyWith(
              size: 20000,
              lastEngineId: 'claude',
              updatedAt: DateTime.now().subtract(const Duration(hours: 5)),
            ),
      );
      await repo.send(sessions.byId(small.id)!, 'And this');
      await until(
        () => !repo.of(warm.id).busy && !repo.of(small.id).busy && engine.sent.length == 2,
      );
      expect(engine.compacted, 0);
    });

    test('with the person here, the next part is offered, and starts when taken', () async {
      final engine = EchoEngine([
        'Backend built.\n\nHELMY_NEXT: The backend is in apps/backend. Next: the screens.',
        'Screens built. All done.',
      ]);
      repo = make(engine);
      final s = await chat();
      await repo.send(s, 'Build Spotly');
      await until(() => !repo.of(s.id).busy && engine.sent.length == 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(engine.sent, ['Build Spotly'], reason: 'nothing sent by itself (0017)');
      final offer = repo.of(s.id).items.whereType<Notice>().single;
      expect(offer.fix, Fix.nextPart.link);
      expect(offer.details, contains('apps/backend'));
      expect(repo.of(s.id).items.whereType<AssistantText>().first.text, 'Backend built.');

      await repo.startNextPart(s.id);
      await until(() => !repo.of(s.id).busy && engine.sent.length == 2);
      expect(engine.sent.last, contains('The backend is in apps/backend'));
      expect(engine.launches.last.resumeId, isNull, reason: 'a fresh context');
      expect(repo.of(s.id).items.whereType<Notice>().first.fix, isNull, reason: 'taken');
    });

    test('a turn grown long is offered compacting, once, and nothing is sent into it', () async {
      final engine = EchoEngine(['Done.'])
        ..steerable = true
        ..contextUsed = ConversationRepositoryEngines.wrapUpAt + 5000;
      repo = make(engine);
      final s = await chat();
      await repo.send(s, 'Build the whole app');
      await until(() => !repo.of(s.id).busy && engine.sent.length == 1);
      expect(engine.steered, isEmpty);
      expect(repo.of(s.id).items.whereType<Notice>().single.fix, Fix.compact.link);
      expect(repo.of(s.id).items.whereType<UserMessage>(), hasLength(1));
    });
  });
}
