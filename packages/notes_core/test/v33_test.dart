import 'dart:convert';
import 'dart:io';

import 'package:notes_core/notes_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late LocalStore store;
  late NotesRepository repo;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('nn_v33_');
    store = LocalStore.open(p.join(dir.path, 'notes.db'));
    store.historyInterval = Duration.zero;
    repo = NotesRepository(store: store, filesDir: p.join(dir.path, 'files'));
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  group('Rappels', () {
    test('rappel enregistré à la minute, champs inconnus de la tâche conservés', () {
      final t = Block(type: BlockType.todo, text: 'Réviser')
        ..extra['task'] = {'status': 'todo', 'futur': 1};
      final n = repo.createNote(blocks: [t]);
      repo.updateTask(n.id, t.id, priority: 2);
      final b = repo.note(n.id)!.blocks.single;
      b.task = b.task!..remind = DateTime(2026, 12, 20, 18, 30, 45);
      repo.saveNote(repo.note(n.id)!..blocks = [b]);
      final raw = (store.get(EntityType.notes, n.id)!.data['content'] as Map)['blocks'][0]['task'] as Map;
      expect(raw['remind'], '2026-12-20T18:30');
      expect(raw['futur'], 1);
      expect(repo.note(n.id)!.blocks.single.task!.remind, DateTime(2026, 12, 20, 18, 30));
    });
  });

  group('Croquis et notes audio', () {
    test('traits, rapport et fond conservés ; types inconnus des anciennes versions préservés', () {
      final s = Block(type: BlockType.sketch)
        ..strokes = [
          {'c': 'ink', 'w': 3, 'p': [0.1, 0.2, 0.3, 0.4]}
        ]
        ..ratio = 0.75
        ..sketchBackground = 'att1';
      final a = Block(type: BlockType.audio, attachmentId: 'att2')..duration = const Duration(seconds: 12);
      final n = repo.createNote(blocks: [s, a]);
      final back = repo.note(n.id)!.blocks;
      expect(back[0].strokes.single['p'], [0.1, 0.2, 0.3, 0.4]);
      expect(back[0].ratio, 0.75);
      expect(back[0].sketchBackground, 'att1');
      expect(back[1].attachmentId, 'att2');
      expect(back[1].duration, const Duration(seconds: 12));
    });
  });

  group('Pages verrouillées', () {
    test('rien en clair dans la base, ni dans l\'historique ni dans la recherche', () async {
      final n = repo.createNote(title: 'Codes alarme', blocks: [Block(text: 'portail 4521')]);
      final m = repo.note(n.id)!..blocks = [Block(text: 'portail 4521 et garage 9876')];
      repo.saveNote(m);
      expect(store.history(n.id), isNotEmpty);
      await repo.openVault('1234');
      repo.lockPage(n.id);

      final raw = jsonEncode(store.get(EntityType.notes, n.id)!.data);
      expect(raw, isNot(contains('4521')));
      expect(raw, isNot(contains('Codes alarme')));
      expect(store.history(n.id), isEmpty, reason: 'les anciennes versions en clair sont effacées');
      expect(repo.search('portail'), isEmpty);
      // Ouvert : lisible normalement.
      expect(repo.note(n.id)!.title, 'Codes alarme');
      expect(repo.note(n.id)!.unlocked, isTrue);

      repo.closeVault();
      final sealed = repo.note(n.id)!;
      expect(sealed.sealed, isTrue);
      expect(sealed.title, isEmpty);
      expect(sealed.blocks, isEmpty);
    });

    test('modifier une page ouverte la rechiffre ; changer un réglage d\'une page fermée ne touche pas au contenu', () async {
      final n = repo.createNote(title: 'Secret', blocks: [Block(text: 'a')]);
      await repo.openVault('1234');
      repo.lockPage(n.id);
      final open = repo.note(n.id)!..blocks = [Block(text: 'b')];
      repo.saveNote(open);
      expect(jsonEncode(store.get(EntityType.notes, n.id)!.data), isNot(contains('"b"')));
      repo.closeVault();
      final env = store.get(EntityType.notes, n.id)!.data['locked'];
      repo.setFavorite(n.id, true);
      expect(store.get(EntityType.notes, n.id)!.data['locked'], env);
      await repo.openVault('1234');
      expect(repo.note(n.id)!.blocks.single.text, 'b');
      expect(repo.note(n.id)!.favorite, isTrue);
    });

    test('mauvais code refusé ; un autre appareil avec le même code ouvre la page', () async {
      final n = repo.createNote(title: 'Secret', blocks: [Block(text: 'x')]);
      await repo.openVault('1234');
      repo.lockPage(n.id);
      repo.closeVault();
      await expectLater(repo.openVault('0000'), throwsA(isA<LockError>()));
      expect(repo.vault.isOpen, isFalse);

      // Autre appareil : autre sel local, même code.
      final other = NotesRepository(store: store, filesDir: p.join(dir.path, 'files'));
      store.setMeta('lock_salt', base64Encode(randomBytes(16)));
      await other.openVault('1234');
      expect(other.note(n.id)!.blocks.single.text, 'x');
    });

    test('texte écrit en clair par un appareil pas à jour : conservé et ajouté à la fin', () async {
      final n = repo.createNote(title: 'Secret', blocks: [Block(text: 'chiffré')]);
      await repo.openVault('1234');
      repo.lockPage(n.id);
      final row = Map<String, dynamic>.from(store.get(EntityType.notes, n.id)!.data)
        ..['content'] = {
          'blocks': [
            {'id': 'old', 'type': 'p', 'text': 'ajouté sur la 3.2'}
          ]
        };
      store.saveLocal(EntityType.notes, row);
      final open = repo.note(n.id)!;
      expect(open.blocks.map((b) => b.text), ['chiffré', '', 'ajouté sur la 3.2']);
      repo.saveNote(open);
      expect(jsonEncode(store.get(EntityType.notes, n.id)!.data), isNot(contains('ajouté')));
    });

    test('retirer le verrou, dupliquer, changer le code', () async {
      final a = repo.createNote(title: 'A', blocks: [Block(text: 'aa')]);
      await repo.openVault('1234');
      repo.lockPage(a.id);
      final copy = repo.duplicateNote(a.id);
      expect(repo.note(copy.id)!.isLocked, isTrue, reason: 'la copie reste verrouillée');
      expect(jsonEncode(store.get(EntityType.notes, copy.id)!.data), isNot(contains('aa')));

      expect(await repo.changeLockCode('1234', '98765'), 2);
      repo.closeVault();
      await expectLater(repo.openVault('1234'), throwsA(isA<LockError>()));
      await repo.openVault('98765');
      expect(repo.note(a.id)!.title, 'A');

      repo.unlockPage(a.id);
      repo.closeVault();
      expect(repo.note(a.id)!.isLocked, isFalse);
      expect(repo.note(a.id)!.blocks.single.text, 'aa');
      expect(store.get(EntityType.notes, a.id)!.data.containsKey('locked'), isFalse);
    });

    test('fusion : verrouillée des deux côtés différemment → conflit, rien n\'est écrasé', () {
      final base = {'id': 'n', 'title': '', 'content': {'blocks': []}, 'locked': {'ct': 'a'}};
      final l = {...base, 'locked': {'ct': 'b'}};
      final r = {...base, 'locked': {'ct': 'c'}};
      expect(mergeRows(EntityType.notes, base, l, r).hardConflicts, isNotEmpty);
    });

    test('PBKDF2-HMAC-SHA256 conforme (RFC 7914, vecteur de test)', () {
      final out = pbkdf2Sha256(utf8.encode('passwd'), utf8.encode('salt'), 1);
      expect(out.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
          '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc');
    });
  });
}
