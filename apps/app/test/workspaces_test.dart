import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/git_identity.dart';
import 'package:helmy/data/services/storage_service.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/domain/models/settings.dart';
import 'package:helmy/domain/models/workspaces.dart';
import 'package:helmy/utils/result.dart';

import 'support/echo_engine.dart';
import 'support/storage.dart';

/// One person, many kinds of work, each with its own accounts (the owner,
/// 2026-12-16, board design/board/accounts).
void main() {
  const mittolabs = Workspace(
    id: 'm',
    name: 'Mittolabs',
    main: 'tito@mittolabs.example',
    accounts: ['codex'],
    emailDomains: ['mittolabs.example'],
    owners: ['mittolabs'],
  );
  const client = Workspace(
    id: 'c',
    name: 'Client company',
    main: 'tito@work.example.com',
    accounts: ['claude', 'claude-2'],
    folders: ['/Users/me/Clients'],
    borrow: ['m'],
  );
  const personal = Workspace(id: 'p', name: 'Personal', main: 'you@example.com');
  final all = [mittolabs, client, personal];

  group('what a workspace knows its projects by', () {
    test('a git email, a repository owner, or a folder', () {
      expect(mittolabs.knows(folder: '/x', email: 'Tito@MittoLabs.example'), isTrue);
      expect(mittolabs.knows(folder: '/x', owner: 'Mittolabs'), isTrue);
      expect(client.knows(folder: '/Users/me/Clients/portal'), isTrue);
      expect(client.knows(folder: '/Users/me/Clientside'), isFalse, reason: 'not inside it');
      expect(mittolabs.knows(folder: '/x', email: 'tito@notmittolabs.example.org'), isFalse);
    });

    test('the chat\'s choice, then the project\'s, then the rules, then the default', () {
      Workspace? of({String? chat, String? project, String? email}) => workspaceOf(
        workspaces: all,
        defaultId: 'p',
        chosenForChat: chat,
        chosenForProject: project,
        folder: '/Users/me/Code/helmy',
        email: email,
      );
      expect(of(email: 'tito@mittolabs.example')?.id, 'm');
      expect(of(email: 'tito@mittolabs.example', project: 'c')?.id, 'c');
      expect(of(email: 'tito@mittolabs.example', project: 'c', chat: 'p')?.id, 'p');
      expect(of()?.id, 'p', reason: 'known by nothing: the default');
      expect(workspaceOf(workspaces: const [], folder: '/x'), isNull);
    });

    test('the owner in a remote\'s address', () {
      expect(GitIdentity.ownerOf('git@github.com:mittolabs/helmy.git'), 'mittolabs');
      expect(GitIdentity.ownerOf('https://github.com/mittolabs/helmy'), 'mittolabs');
      expect(GitIdentity.ownerOf(null), isNull);
    });
  });

  group('which accounts a message may go to', () {
    final set = ['claude', 'claude-2', 'codex'];
    test('its own with room, in the person\'s order', () {
      expect(accountsFor(client, all, set, (_) => true), ['claude', 'claude-2']);
      expect(accountsFor(client, all, set, (id) => id != 'claude'), ['claude-2']);
    });

    test('borrowed only when none of its own has room; none allowed, none', () {
      expect(accountsFor(client, all, set, (id) => id == 'codex'), ['codex']);
      expect(accountsFor(mittolabs, all, set, (id) => id != 'codex'), isEmpty);
    });

    test('a workspace with no accounts listed uses any', () {
      expect(accountsFor(personal, all, set, (_) => true), set);
    });
  });

  test('what every agent is told: who, the main here, and where never to write', () {
    const you = You(
      name: 'Tito',
      addresses: [
        'you@example.com',
        'tito@mittolabs.example',
        'tito@work.example.com',
        'alex@work.example.com',
      ],
    );
    final told = aboutYou(you, all, client);
    expect(told, contains('The person you work for is Tito.'));
    expect(
      told,
      contains('This is Client company work: their email here is tito@work.example.com.'),
    );
    expect(told, contains('tito@mittolabs.example (Mittolabs)'));
    expect(told, contains('Never send anything to alex@work.example.com'));
    expect(told, isNot(contains('Never send anything to you@example.com')));
    expect(aboutYou(const You(), const [], null), isEmpty);
  });

  test('settings keep the person and the workspaces', () {
    final s = AppSettings(
      you: const You(name: 'Tito', addresses: ['you@example.com']),
      workspaces: all,
      defaultWorkspace: 'p',
      projects: const {'/r': ProjectSettings(workspace: 'm')},
    );
    final back = AppSettings.fromJson(s.toJson());
    expect(back.you.name, 'Tito');
    expect(back.workspaces.map((w) => w.id), ['m', 'c', 'p']);
    expect(back.workspaces[1].borrow, ['m']);
    expect(back.defaultWorkspace, 'p');
    expect(back.project('/r').workspace, 'm');
  });

  group('a chat goes to its workspace\'s accounts', () {
    late Directory root;
    late StorageService storage;
    late SessionRepositoryLocal sessions;
    late ConversationRepositoryEngines repo;
    late EchoEngine claude, codex;
    late UsageMeter meter;
    var setup = <Workspace>[];

    setUp(() async {
      root = await Directory.systemTemp.createTemp('workspaces');
      storage = storageAt(root);
      sessions = SessionRepositoryLocal(storage);
      claude = EchoEngine(['From Claude.', 'Again.']);
      codex = EchoEngine(['From Codex.', 'Again.'], id: 'codex');
      meter = UsageMeter();
      repo = ConversationRepositoryEngines(
        engines: EngineRegistry([claude, codex]),
        router: HeadroomRouter(meter),
        meter: meter,
        storage: storage,
        sessions: sessions,
        workspaces: () => (
          you: const You(name: 'Tito', addresses: ['you@example.com', 'alex@work.example.com']),
          all: setup,
          defaultId: 'only',
          project: (_) => null,
        ),
      );
    });
    tearDown(() async {
      repo.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await storage.flush();
      await deleteFolder(root);
    });

    Future<Session> ask() async {
      final s = (await sessions.create(cwd: root.path, title: 'Work') as Ok).value as Session;
      await repo.send(s, 'Do the thing');
      for (var i = 0; i < 1000 && repo.of(s.id).busy; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      return sessions.byId(s.id)!;
    }

    test('only its accounts answer, and the agent is told about the person', () async {
      setup = [
        const Workspace(
          id: 'only',
          name: 'Mittolabs',
          main: 'you@example.com',
          accounts: ['codex'],
        ),
      ];
      final s = await ask();
      expect(s.lastEngineId, 'codex');
      expect(claude.launches, isEmpty);
      expect(codex.launches.single.lessons, contains('The person you work for is Tito.'));
      expect(
        codex.launches.single.lessons,
        contains('Never send anything to alex@work.example.com'),
      );
    });

    test('in the person\'s order: the first with room', () async {
      setup = [
        const Workspace(id: 'only', name: 'Client', accounts: ['codex', 'claude']),
      ];
      expect((await ask()).lastEngineId, 'codex');
      meter.markDown('codex', until: DateTime.now().add(const Duration(hours: 2)));
      expect((await ask()).lastEngineId, 'claude', reason: 'the next in order while it is out');
    });

    test('with no workspaces, as before', () async {
      setup = [];
      final s = await ask();
      expect(s.lastEngineId, isNotNull);
    });
  });
}
