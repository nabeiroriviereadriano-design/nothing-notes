import 'package:flutter_test/flutter_test.dart';
import 'package:notes_core/notes_core.dart';
import 'package:nothing_notes/editor/inline_controller.dart';

void main() {
  String? at(String text, int off) => InlineController(text: text).linkAt(off);

  test('lien [texte](adresse) et lien vers une page', () {
    expect(at('voir [le site](https://exemple.fr) ici', 7), 'https://exemple.fr');
    expect(at('voir ${pageLink('Cible', 'abc-123')}', 8), 'nn:page:abc-123');
    expect(at('voir [le site](https://exemple.fr) ici', 1), isNull);
  });

  test('adresse écrite telle quelle', () {
    const t = 'Doc : https://exemple.fr/page?x=1. Merci';
    expect(at(t, 10), 'https://exemple.fr/page?x=1', reason: 'le point final ne fait pas partie de l\'adresse');
    expect(at(t, t.length - 2), isNull);
    expect(at('site www.nothing.tech', 8), 'https://www.nothing.tech');
    expect(at('(voir https://fr.wikipedia.org/wiki/Moteur_(physique))', 10), 'https://fr.wikipedia.org/wiki/Moteur_(physique)');
    expect(at('(https://exemple.fr)', 5), 'https://exemple.fr');
  });

  test('pas de lien dans le code en ligne', () {
    expect(at('`https://exemple.fr`', 6), isNull);
  });

  test('adresses détectées', () {
    expect(bareUrls('a https://x.fr b www.y.com.').map((e) => e.$3), ['https://x.fr', 'https://www.y.com']);
    expect(bareUrls('https://'), isEmpty);
  });
}
