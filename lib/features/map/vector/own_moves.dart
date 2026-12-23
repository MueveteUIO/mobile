/// Camera moves the app makes while the map follows the rider.
///
/// MapLibre stops following on any of them, and tells of it as if a finger
/// had moved the map. Those made through [run] can be told apart
/// ([underWay]), and following is put back once the last one ends.
class OwnMoves {
  int _count = 0;

  bool get underWay => _count > 0;

  Future<void> run(
    Future<void> Function() move, {
    required Future<void> Function() follow,
  }) async {
    _count++;
    try {
      await move();
    } finally {
      _count--;
    }
    if (_count == 0) await follow();
  }
}
