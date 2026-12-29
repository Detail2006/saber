import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/study_notes.dart';

void main() {
  group('StudyNotes.combine', () {
    const pages = {0: '## Convolution\n\n\$y = x * h\$', 2: '## Examples'};

    test('keeps pages word for word and labels additions', () {
      final notes = StudyNotes.combine(
        title: 'Lecture 5',
        pages: pages,
        aiReply:
            '===SUMMARY===\nLong summary\n===PAGE 1===\n- Flip, then shift\n'
            '===PAGE 3===\nNone',
      );
      expect(notes, startsWith('# Lecture 5\n\n## Summary\n\nLong summary\n'));
      expect(notes, contains(pages[0]!));
      expect(notes, contains('> **From the recording'));
      expect(notes, contains('> - Flip, then shift'));
      expect('From the recording'.allMatches(notes), hasLength(1));
      expect(notes, contains('*Page 3*\n\n## Examples'));
    });

    test('keeps everything if the format is wrong', () {
      expect(
        StudyNotes.combine(title: 'A', pages: pages, aiReply: 'Just text'),
        contains('Just text'),
      );
      expect(
        StudyNotes.combine(
          title: 'A',
          pages: pages,
          aiReply: '===PAGE 9===\nOrphan',
        ),
        contains('Orphan'),
      );
    });
  });

  test('StudyNotes.splitBlocks keeps math, quotes and headings together', () {
    expect(
      StudyNotes.splitBlocks(
        '# Title\n\n## Summary\n\nText\n\n\$\$\na\n\nb\n\$\$\n\n'
        '- one\n  - nested\n- two\n\n> quote\n>\n> more\n\n---\n\n'
        '*Page 1*\n\n## Topic\n\nEnd',
      ),
      [
        '# Title\n\n## Summary\n\nText',
        '\$\$\na\n\nb\n\$\$',
        '- one\n  - nested',
        '- two',
        '> quote\n>\n> more',
        '---\n\n*Page 1*\n\n## Topic\n\nEnd',
      ],
    );
  });
}
