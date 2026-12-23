import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/map/vector/own_moves.dart';

void main() {
  test('following comes back once, after the last move', () async {
    final moves = OwnMoves();
    final flight = Completer<void>(), sheet = Completer<void>();
    var follows = 0;
    Future<void> follow() async => follows++;

    final a = moves.run(() => flight.future, follow: follow);
    final b = moves.run(() => sheet.future, follow: follow);
    expect(moves.underWay, isTrue);

    flight.complete();
    await a;
    expect((moves.underWay, follows), (true, 0));

    sheet.complete();
    await b;
    expect((moves.underWay, follows), (false, 1));
  });

  test('a move that fails does not leave the map deaf to the finger', () async {
    final moves = OwnMoves();
    await expectLater(
      moves.run(() async => throw StateError('map gone'), follow: () async {}),
      throwsStateError,
    );
    expect(moves.underWay, isFalse);
  });
}
