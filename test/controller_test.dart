import 'package:flutter_test/flutter_test.dart';
import 'package:lazy_tree_table/lazy_tree_table.dart';

import 'fake_tree.dart';

typedef C = TreeTableController<Item, int>;

C make(
  FakeTree tree, {
  TreeSelectionMode selection = TreeSelectionMode.none,
  bool useHasChildren = true,
  MutationErrorCallback? onError,
}) {
  return C(
    rootsFetcher: tree.roots,
    childrenFetcher: tree.children,
    keyOf: (i) => i.id,
    hasChildren: useHasChildren ? (i) => i.childCount > 0 : null,
    selectionMode: selection,
    onMutationError: onError,
  );
}

List<String> describe(C c) => [
      for (final r in c.rows)
        '${'  ' * r.depth}${r.kind == TreeRowKind.node ? r.key : r.kind.name}',
    ];

void main() {
  late FakeTree tree;
  late C c;

  setUp(() {
    tree = FakeTree();
    c = make(tree);
  });

  tearDown(() => c.dispose());

  group('loading', () {
    test('starts idle and loads roots', () async {
      expect(c.status, TreeLoadStatus.idle);
      final f = c.load();
      expect(c.status, TreeLoadStatus.loading);
      await f;
      expect(c.status, TreeLoadStatus.ready);
      expect(describe(c), ['1', '2', '3']);
      expect(c.rows.first.hasChildren, isTrue);
      expect(c.rows[1].hasChildren, isFalse);
    });

    test('roots error and retry', () async {
      tree.failNext.add(null);
      await c.load();
      expect(c.status, TreeLoadStatus.error);
      expect(c.error, isA<StateError>());
      await c.retry();
      expect(c.status, TreeLoadStatus.ready);
    });

    test('expand fetches once and caches after collapse', () async {
      await c.load();
      final f = c.expand(1);
      expect(describe(c), ['1', '  loading', '2', '3']);
      expect(c.rows.first.isLoading, isTrue);
      await f;
      expect(describe(c), ['1', '  11', '  12', '2', '3']);
      c.collapse(1);
      expect(describe(c), ['1', '2', '3']);
      await c.expand(1);
      expect(tree.calls.where((id) => id == 1), hasLength(1));
    });

    test('expanding twice while loading sends one request', () async {
      await c.load();
      tree.hold = true;
      final a = c.expand(1);
      final b = c.expand(1);
      expect(tree.heldCount, 1);
      tree.release();
      await Future.wait([a, b]);
      expect(describe(c), ['1', '  11', '  12', '2', '3']);
    });

    test('a failed branch shows an error row and can be retried', () async {
      await c.load();
      tree.failNext.add(1);
      await c.expand(1);
      expect(describe(c), ['1', '  error', '2', '3']);
      expect(c.rows.first.error, isA<StateError>());
      await c.retry(1);
      expect(describe(c), ['1', '  11', '  12', '2', '3']);
      expect(c.rows.first.error, isNull);
    });

    test('a node without children cannot expand', () async {
      await c.load();
      await c.expand(2);
      expect(c.isExpanded(2), isFalse);
      expect(tree.calls, isNot(contains(2)));
    });

    test('an empty result shows a placeholder', () async {
      await c.load();
      await c.expand(3);
      expect(describe(c), ['1', '2', '3', '  empty']);
      expect(c.rows[2].hasChildren, isTrue, reason: 'so it can collapse');
      c.collapse(3);
      expect(c.rows[2].hasChildren, isFalse);
    });

    test('without hasChildren every node is expandable', () async {
      c.dispose();
      c = make(tree, useHasChildren: false);
      await c.load();
      expect(c.rows.every((r) => r.hasChildren), isTrue);
      await c.expand(2);
      expect(describe(c), ['1', '2', '  empty', '3']);
    });
  });

  group('race safety', () {
    test('an old roots response is ignored', () async {
      tree.hold = true;
      final first = c.load();
      final second = c.load();
      tree.release(1, const [Item(9, 'New')]);
      await second;
      tree.release(0, const [Item(8, 'Old')]);
      await first;
      expect(describe(c), ['9']);
    });

    test('an old children response is ignored', () async {
      await c.load();
      tree.hold = true;
      final first = c.expand(1);
      final second = c.reloadChildren(1);
      tree.release(1, const [Item(13, 'fresh')]);
      await second;
      tree.release(0, const [Item(14, 'stale')]);
      await first;
      expect(describe(c), ['1', '  13', '2', '3']);
      expect(c.rows.first.isLoading, isFalse);
    });

    test('children arriving after load() replaced the tree are ignored',
        () async {
      await c.load();
      tree.hold = true;
      final expand = c.expand(1);
      final reload = c.load();
      tree.release(1);
      await reload;
      tree.release(0);
      await expand;
      expect(describe(c), ['1', '2', '3']);
      expect(c.isExpanded(1), isFalse);
    });

    test('responses after dispose do not throw', () async {
      tree.hold = true;
      final f = c.load();
      c.dispose();
      tree.release();
      await f;
      c = make(tree);
    });
  });

  group('refresh and reveal', () {
    test('refresh keeps expanded branches', () async {
      await c.load();
      await c.expand(1);
      await c.expand(11);
      tree.data[1] = const [
        Item(11, 'One.One', childCount: 1),
        Item(12, 'One.Two'),
        Item(13, 'One.Three'),
      ];
      await c.refresh();
      expect(describe(c), ['1', '  11', '    111', '  12', '  13', '2', '3']);
    });

    test('reloadChildren keeps state of grandchildren', () async {
      await c.load();
      await c.expand(1);
      await c.expand(11);
      await c.reloadChildren(1);
      expect(describe(c), ['1', '  11', '    111', '  12', '2', '3']);
    });

    test('reveal expands the path and highlights the target', () async {
      await c.load();
      final before = c.revealRequest;
      final ok = await c.reveal([1, 11, 111]);
      expect(ok, isTrue);
      expect(c.highlightedKey, 111);
      expect(c.revealRequest, before + 1);
      expect(c.indexOfRow(111), 2);
      expect(c.ancestorsOf(111), [1, 11]);
    });

    test('reveal waits for roots and fails on unknown keys', () async {
      final load = c.load();
      expect(await c.reveal([1, 99]), isFalse);
      await load;
      expect(c.highlightedKey, isNull);
    });
  });

  group('optimistic changes', () {
    test('updateItem rolls back when persist throws', () async {
      Object? reported;
      c.dispose();
      c = make(tree, onError: (e, _) => reported = e);
      await c.load();
      final ok = await c.updateItem(
        const Item(2, 'Renamed'),
        persist: () async => throw StateError('nope'),
      );
      expect(ok, isFalse);
      expect(c.itemOf(2)!.name, 'Two');
      expect(reported, isA<StateError>());
    });

    test('updateItem keeps the change when persist succeeds', () async {
      await c.load();
      final ok = await c.updateItem(
        const Item(2, 'Renamed'),
        persist: () async {},
      );
      expect(ok, isTrue);
      expect(c.itemOf(2)!.name, 'Renamed');
    });

    test('remove takes the subtree and restores it in place on failure',
        () async {
      await c.load();
      await c.expand(1);
      await c.expand(11);
      final f = c.remove(11, persist: () async => throw StateError('x'));
      expect(describe(c), ['1', '  12', '2', '3']);
      expect(c.itemOf(111), isNull);
      expect(await f, isFalse);
      expect(describe(c), ['1', '  11', '    111', '  12', '2', '3']);
    });

    test('insert adds to a loaded parent only', () async {
      await c.load();
      await c.insert(const Item(4, 'Four'));
      expect(describe(c), ['1', '2', '3', '4']);
      await c.insert(const Item(15, 'x'), parentKey: 1);
      expect(c.itemOf(15), isNull, reason: 'children of 1 not loaded yet');
      await c.expand(1);
      await c.insert(const Item(10, 'first'), parentKey: 1, index: 0);
      expect(describe(c), ['1', '  10', '  11', '  12', '2', '3', '4']);
    });

    test('reorder moves among siblings and undoes on failure', () async {
      await c.load();
      await c.reorder(1, 2);
      expect(describe(c), ['2', '3', '1']);
      final ok = await c.reorder(3, 0, persist: () async => throw 'x');
      expect(ok, isFalse);
      expect(describe(c), ['2', '3', '1']);
    });
  });

  group('drop mapping', () {
    setUp(() async {
      await c.load();
      await c.expand(1);
    });
    // rows: 0:1  1:11  2:12  3:2  4:3

    test('roots move between roots', () {
      // Drag "3" (index 4) to the top.
      expect(c.siblingIndexForDrop(4, 0), 0);
      // Drag "1" (index 0) below "2" (newIndex counts 1 in place).
      expect(c.siblingIndexForDrop(0, 4), 1);
      // Drag "2" above "1"'s children end, i.e. after 12: lands after 1.
      expect(c.siblingIndexForDrop(3, 3), 1);
    });

    test('children stay under their parent', () {
      // Drag 12 above 11.
      expect(c.siblingIndexForDrop(2, 1), 0);
      // Drag 11 below 12.
      expect(c.siblingIndexForDrop(1, 3), 1);
    });

    test('a drop outside the parent is rejected', () {
      // Drag 11 to the very top, above its parent.
      expect(c.siblingIndexForDrop(1, 0), isNull);
      // Drag 12 to the end, below root 3.
      expect(c.siblingIndexForDrop(2, 5), isNull);
    });

    test('a drop after a deep descendant lands after that sibling', () async {
      await c.expand(11);
      // rows: 0:1 1:11 2:111 3:12 4:2 5:3
      // Drag 3 to right after 111: below the subtree of 1? It lands after 1.
      expect(c.siblingIndexForDrop(5, 3), 1);
      // Drag 12 to right after 111: lands after 11, i.e. unchanged index 1.
      expect(c.siblingIndexForDrop(3, 3), 1);
    });

    test('placeholder rows are not draggable', () async {
      await c.expand(3);
      expect(c.rows.last.kind, TreeRowKind.empty);
      expect(c.siblingIndexForDrop(c.rows.length - 1, 0), isNull);
    });
  });

  group('selection', () {
    setUp(() async {
      c.dispose();
      c = make(tree, selection: TreeSelectionMode.multiple);
      await c.load();
      await c.expand(1);
    });

    test('selecting a parent selects loaded children', () {
      c.toggleSelection(1);
      expect(c.selectedKeys, {1, 11, 12});
      expect(c.rows.take(3).map((r) => r.selected), [true, true, true]);
    });

    test('deselecting one child makes the parent partial', () {
      c.toggleSelection(1);
      c.toggleSelection(12);
      expect(c.selectionOf(1), isNull);
      expect(c.selectedKeys, {11});
    });

    test('selecting every child selects the parent', () {
      c.toggleSelection(11);
      expect(c.selectionOf(1), isNull);
      c.toggleSelection(12);
      expect(c.selectionOf(1), isTrue);
    });

    test('children loaded later inherit a selected parent', () async {
      c.toggleSelection(1);
      await c.expand(11);
      expect(c.selectionOf(111), isTrue);
      expect(c.selectedItems.map((i) => i.id), containsAll([1, 11, 111]));
    });

    test('a partial parent becomes fully selected on toggle', () {
      c.toggleSelection(11);
      c.toggleSelection(1);
      expect(c.selectedKeys, {1, 11, 12});
    });

    test('removing a node clears its selection', () async {
      c.toggleSelection(11);
      await c.remove(12);
      expect(c.selectedKeys, {1, 11}, reason: '11 is now the only child');
    });

    test('single mode keeps one key', () {
      c.selectionMode = TreeSelectionMode.single;
      c.toggleSelection(1);
      c.toggleSelection(2);
      expect(c.selectedKeys, {2});
      c.toggleSelection(2);
      expect(c.selectedKeys, isEmpty);
    });

    test('mode none clears and ignores', () {
      c.toggleSelection(2);
      c.selectionMode = TreeSelectionMode.none;
      expect(c.selectedKeys, isEmpty);
      c.toggleSelection(2);
      expect(c.selectedKeys, isEmpty);
    });
  });

  test('resolveTreeColumnWidths shares extra space by flex', () {
    final widths = resolveTreeColumnWidths(
      [(width: 100, flex: 1), (width: 100, flex: null), (width: 100, flex: 3)],
      700,
    );
    expect(widths, [200, 100, 400]);
    expect(
      resolveTreeColumnWidths([(width: 300, flex: 1)], 200),
      [300],
    );
  });
}
