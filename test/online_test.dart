import 'package:flutter_test/flutter_test.dart';
import 'package:hexlands/net/online_transport.dart';

void main() {
  test('online codes ignore case, spaces and dashes', () {
    expect(Online.cleanCode('k7p2q'), 'K7P2Q');
    expect(Online.cleanCode(' K7-P2 Q '), 'K7P2Q');
    expect(Online.cleanCode('K7P2'), isNull);
    expect(Online.cleanCode('K7P2QX'), isNull);
    expect(Online.cleanCode('O0I1L'), isNull, reason: 'look-alike characters are never in codes');
    expect(Online.available, isTrue);
  });
}
