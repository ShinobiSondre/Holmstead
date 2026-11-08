import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/ui/photos.dart';
import 'package:hexlands/ui/plus_effects.dart';

void main() {
  test('the chosen effect travels with the picture', () {
    expect(splitPlus(sharedPhoto('QUJD', plus: true, effect: 'crown')!), ('crown', 'QUJD'));
    expect(splitPlus(sharedPhoto(null, plus: true, effect: 'halo')!), ('halo', ''));
    expect(splitPlus('*QUJD'), ('orbit', 'QUJD'), reason: 'older builds mean the default');
    expect(splitPlus('QUJD'), (null, 'QUJD'));
    final book = PhotoBook();
    book.put('Ada', sharedPhoto(null, plus: true, effect: 'waves'));
    expect(book.effectOf('Ada'), 'waves');
    book.put('Ada', null);
    expect(book.effectOf('Ada'), isNull);
  });

  testWidgets('every effect draws without errors', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Wrap(children: [
        for (final e in PlusEffect.all)
          Padding(
            padding: const EdgeInsets.all(30),
            child: PlusAura(size: 60, effect: e.id, child: const SizedBox(width: 60, height: 60)),
          ),
      ]),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 170));
    }
    expect(tester.takeException(), isNull);
    expect(PlusEffect.all.first.id, 'orbit');
  });
}
