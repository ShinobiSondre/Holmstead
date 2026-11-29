import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/protocol.dart';
import 'package:hexlands/ui/photos.dart';

void main() {
  test('a new house style rides along with the picture', () {
    final castle = restyledPhoto('*sparkle;AAAA', 'castle', plus: true);
    expect(castle, '*sparkle~castle;AAAA');
    // Switching again replaces the old style, not adds to it.
    expect(restyledPhoto(castle, 'japan', plus: true), '*sparkle~japan;AAAA');
    // Back to the farmstead: no style.
    expect(restyledPhoto(castle, null, plus: true), '*sparkle;AAAA');
    // No picture: the mark alone carries the style.
    expect(restyledPhoto(null, 'future', plus: true), '*orbit~future;');
    // Without Plus nothing changes.
    expect(restyledPhoto('AAAA', 'castle', plus: false), 'AAAA');
    final book = PhotoBook();
    book.put('Sondre', castle);
    expect(book.styleOf('Sondre'), 'castle');
    book.put('Sondre', restyledPhoto(castle, 'japan', plus: true));
    expect(book.styleOf('Sondre'), 'japan');
  });

  test('the new picture message', () {
    final m = Message.decode(const NewPhoto('*orbit~castle;').encode());
    expect(m, isA<NewPhoto>());
    expect((m as NewPhoto).photo, '*orbit~castle;');
  });
}
