import 'dart:async';

/// A test node.
class Item {
  const Item(this.id, this.name, {this.childCount = 0});

  final int id;
  final String name;
  final int childCount;

  Item rename(String name) => Item(id, name, childCount: childCount);

  @override
  String toString() => 'Item($id, $name)';
}

/// In-memory tree with controllable responses.
///
/// 1, 2, 3 are roots. 1 has 11, 12. 11 has 111. 2 has no children.
/// 3 claims children but the backend returns none.
class FakeTree {
  final Map<int?, List<Item>> data = {
    null: const [
      Item(1, 'One', childCount: 2),
      Item(2, 'Two'),
      Item(3, 'Three', childCount: 1),
    ],
    1: const [Item(11, 'One.One', childCount: 1), Item(12, 'One.Two')],
    11: const [Item(111, 'One.One.One')],
    3: const [],
  };

  final calls = <int?>[];
  final failNext = <int?>{};

  /// When true, requests wait until [release] is called.
  bool hold = false;
  final _held = <(int?, Completer<List<Item>>)>[];

  int get heldCount => _held.length;

  Future<List<Item>> roots() => _fetch(null);
  Future<List<Item>> children(Item parent) => _fetch(parent.id);

  Future<List<Item>> _fetch(int? id) async {
    calls.add(id);
    if (hold) {
      final c = Completer<List<Item>>();
      _held.add((id, c));
      return c.future;
    }
    await Future<void>.delayed(Duration.zero);
    return _answer(id);
  }

  List<Item> _answer(int? id) {
    if (failNext.remove(id)) throw StateError('boom $id');
    return List.of(data[id] ?? const []);
  }

  /// Completes the held request at [index] (oldest first).
  void release([int index = 0, List<Item>? override]) {
    final (id, c) = _held.removeAt(index);
    try {
      c.complete(override ?? _answer(id));
    } catch (e) {
      c.completeError(e);
    }
  }
}
