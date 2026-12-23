import 'dart:typed_data';

/// A binary heap of (cost, slot): the next street to walk in a Dijkstra.
class MinHeap {
  Float64List _keys = Float64List(256);
  Int32List _values = Int32List(256);
  int _length = 0;

  /// Whether something is left.
  bool get isNotEmpty => _length > 0;

  /// Adds [value] at the cost [key].
  void push(double key, int value) {
    if (_length == _keys.length) {
      _keys = Float64List(_length * 2)..setAll(0, _keys);
      _values = Int32List(_length * 2)..setAll(0, _values);
    }
    var i = _length++;
    while (i > 0) {
      final up = (i - 1) >> 1;
      if (_keys[up] <= key) break;
      _keys[i] = _keys[up];
      _values[i] = _values[up];
      i = up;
    }
    _keys[i] = key;
    _values[i] = value;
  }

  /// Takes the cheapest out.
  (double, int) pop() {
    final top = (_keys[0], _values[0]);
    final key = _keys[--_length];
    final value = _values[_length];
    var i = 0;
    while (true) {
      var down = 2 * i + 1;
      if (down >= _length) break;
      if (down + 1 < _length && _keys[down + 1] < _keys[down]) down++;
      if (_keys[down] >= key) break;
      _keys[i] = _keys[down];
      _values[i] = _values[down];
      i = down;
    }
    _keys[i] = key;
    _values[i] = value;
    return top;
  }
}
