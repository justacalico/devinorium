import 'package:devinorium_frontend/utils/plan_markup_stream.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('passes ordinary text through by identity', () {
    final stripper = PlanMarkupStreamStripper();
    const text = 'hello world';
    expect(identical(stripper.update(text), text), isTrue);
  });

  test('removes a complete proposed plan block', () {
    final stripper = PlanMarkupStreamStripper();
    final text =
        'before<proposed_plan explanation="x"><step>a</step></proposed_plan>after';
    expect(stripper.update(text), 'beforeafter');
  });

  test('removes a complete update plan block', () {
    final stripper = PlanMarkupStreamStripper();
    final text =
        'before<update_plan><step status="pending">a</step></update_plan>after';
    expect(stripper.update(text), 'beforeafter');
  });

  test('handles tags split across streamed chunks', () {
    final stripper = PlanMarkupStreamStripper();
    var text = 'before<pro';
    expect(stripper.update(text), 'before');

    text = 'before<proposed_plan explanation="x"><step>a</step>';
    expect(stripper.update(text), 'before');

    text =
        'before<proposed_plan explanation="x"><step>a</step></proposed_plan>after';
    expect(stripper.update(text), 'beforeafter');
  });

  test('hides an unterminated plan tail', () {
    final stripper = PlanMarkupStreamStripper();
    final text = 'before<update_plan explanation="x"><step>unfinished';
    expect(stripper.update(text), 'before');
  });

  test('does not remove similar non-plan markup', () {
    final stripper = PlanMarkupStreamStripper();
    const text = 'a <update_plans>tag</update_plans> b';
    expect(stripper.update(text), text);
  });

  test('supports multiple plan blocks in one stream', () {
    final stripper = PlanMarkupStreamStripper();
    final text =
        'a<update_plan>x</update_plan>b<proposed_plan>y</proposed_plan>c';
    expect(stripper.update(text), 'abc');
  });

  test('a replacement resets the stripping state', () {
    final stripper = PlanMarkupStreamStripper();
    stripper.update('before<update_plan>unfinished');
    expect(stripper.update('clean'), 'clean');
  });

  test('ordinary angle brackets survive chunking', () {
    final stripper = PlanMarkupStreamStripper();
    var text = 'use a<b';
    expect(stripper.update(text), text);
    text = 'use a<b and c>d';
    expect(stripper.update(text), text);
  });
}
