import 'package:devinorium_frontend/utils/reasoning_heading.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('returns null on empty or body-only text', () {
    expect(reasoningHeading(''), isNull);
    expect(reasoningHeading('just thinking about the repo'), isNull);
  });

  test('picks a standalone bold line', () {
    expect(
      reasoningHeading('**Planning the edit**\nI will change the parser.'),
      'Planning the edit',
    );
  });

  test('picks the latest heading by position', () {
    expect(
      reasoningHeading(
        '**First look**\nnotes\n# Digging in\nmore\n**Final plan**\n',
      ),
      'Final plan',
    );
  });

  test('ignores an unclosed bold line at the tail', () {
    expect(
      reasoningHeading('**Known layout**\n**Planning the'),
      'Known layout',
    );
  });

  test('reads ATX and HTML headings', () {
    expect(reasoningHeading('# Auth flow\nbody'), 'Auth flow');
    expect(
      reasoningHeading('<h3>Retry budget</h3>\nthen more'),
      'Retry budget',
    );
  });

  test('reads a setext heading as fallback', () {
    expect(reasoningHeading('Scope\n=====\nbody'), 'Scope');
  });
}
