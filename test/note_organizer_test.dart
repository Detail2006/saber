import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/note_organizer.dart';

void main() {
  test('parseClasses reads names, descriptions and skips repeats', () {
    final classes = NoteOrganizer.parseClasses(
      'ECEN 314: Signals: and Systems\n\n  MATH 311  \necen 314\n../A/B',
    );
    expect(classes.map((c) => c.folder), ['ECEN 314', 'MATH 311', 'A B']);
    expect(classes.first.description, 'Signals: and Systems');
  });

  test('only loose notes are sorted', () {
    expect(NoteOrganizer.isLoose('/Note', 'Spring 2027'), true);
    expect(NoteOrganizer.isLoose('/Spring 2027/Note', 'Spring 2027'), true);
    expect(
      NoteOrganizer.isLoose('/Spring 2027/ECEN/Note', 'Spring 2027'),
      false,
    );
    expect(NoteOrganizer.isLoose('/Recipes/Note', 'Spring 2027'), false);
    expect(NoteOrganizer.isLoose('/Recipes/Note', ''), false);
  });

  test('parseClassChoice only accepts a sure, valid answer', () {
    int? parse(String reply) => AiClient.parseClassChoice(reply, 3);
    expect(parse('{"class": 2, "sure": true}'), 1);
    expect(parse('It is {"class": 3, "sure": true}.'), 2);
    expect(parse('{"class": 2, "sure": false}'), isNull);
    expect(parse('{"class": 0, "sure": true}'), isNull);
    expect(parse('{"class": 9, "sure": true}'), isNull);
    expect(parse('{class: 2}'), isNull);
    expect(parse('ECEN 314'), isNull);
  });
}
