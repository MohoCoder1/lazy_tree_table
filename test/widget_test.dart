import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lazy_tree_table/lazy_tree_table.dart';

import 'fake_tree.dart';

final columns = [
  TreeTableColumn<Item, int>.text(
    id: 'name',
    title: 'Name',
    valueOf: (i) => i.name,
    isTree: true,
    width: 240,
    flex: 2,
  ),
  TreeTableColumn<Item, int>.text(
    id: 'id',
    title: 'ID',
    valueOf: (i) => '#${i.id}',
    width: 100,
  ),
];

Widget app(
  TreeTableController<Item, int> controller, {
  TextDirection direction = TextDirection.ltr,
  bool reorderable = false,
  TreeReorderCallback<Item>? onReorder,
  TreeTableStrings? strings,
  Size size = const Size(800, 600),
}) {
  return MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Scaffold(
        body: Center(
          child: SizedBox.fromSize(
            size: size,
            child: TreeTable<Item, int>(
              controller: controller,
              columns: columns,
              reorderable: reorderable,
              onReorder: onReorder,
              strings: strings,
            ),
          ),
        ),
      ),
    ),
  );
}

TreeTableController<Item, int> make(
  FakeTree tree, {
  TreeSelectionMode selection = TreeSelectionMode.none,
}) {
  return TreeTableController<Item, int>(
    rootsFetcher: tree.roots,
    childrenFetcher: tree.children,
    keyOf: (i) => i.id,
    hasChildren: (i) => i.childCount > 0,
    selectionMode: selection,
  );
}

void main() {
  late FakeTree tree;
  late TreeTableController<Item, int> controller;

  setUp(() => tree = FakeTree());
  tearDown(() => controller.dispose());

  testWidgets('loads roots automatically and shows headers', (tester) async {
    controller = make(tree);
    await tester.pumpWidget(app(controller));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('ID'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    expect(find.text('#3'), findsOneWidget);
    expect(find.byTooltip('Expand'), findsNWidgets(2), reason: '2 is a leaf');
  });

  testWidgets('expand button shows a loading row, then children',
      (tester) async {
    controller = make(tree);
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    tree.hold = true;
    await tester.tap(find.byTooltip('Expand').first);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNWidgets(2),
        reason: 'one in the toggle, one in the loading row');
    tree.release();
    await tester.pumpAndSettle();
    expect(find.text('One.One'), findsOneWidget);
    expect(find.byTooltip('Collapse'), findsOneWidget);
  });

  testWidgets('tapping a row toggles it', (tester) async {
    controller = make(tree);
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(find.text('One.Two'), findsOneWidget);
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(find.text('One.Two'), findsNothing);
  });

  testWidgets('a failed branch shows retry', (tester) async {
    controller = make(tree);
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    tree.failNext.add(1);
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load items'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('One.One'), findsOneWidget);
    expect(find.text('Could not load items'), findsNothing);
  });

  testWidgets('roots error view retries', (tester) async {
    controller = make(tree);
    tree.failNext.add(null);
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    expect(find.text('Could not load data'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
  });

  testWidgets('empty roots and Persian strings', (tester) async {
    controller = make(tree);
    tree.data[null] = const [];
    await tester.pumpWidget(app(controller, strings: TreeTableStrings.fa));
    await tester.pumpAndSettle();
    expect(find.text('داده‌ای برای نمایش وجود ندارد'), findsOneWidget);
  });

  testWidgets('children indent toward the start edge in RTL', (tester) async {
    controller = make(tree);
    await tester.pumpWidget(app(controller, direction: TextDirection.rtl));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    final parent = tester.getTopRight(find.text('One'));
    final child = tester.getTopRight(find.text('One.One'));
    expect(child.dx, lessThan(parent.dx - 20));
  });

  testWidgets('tri-state checkboxes in multiple selection', (tester) async {
    controller = make(tree, selection: TreeSelectionMode.multiple);
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Expand').first);
    await tester.pumpAndSettle();
    // Rows: One, One.One, One.Two, Two, Three.
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    final values = tester
        .widgetList<Checkbox>(find.byType(Checkbox))
        .map((c) => c.value)
        .toList();
    expect(values, [null, true, false, false, false]);
  });

  testWidgets('only visible rows are built', (tester) async {
    controller = make(tree);
    tree.data[null] = [for (var i = 0; i < 2000; i++) Item(1000 + i, 'R$i')];
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    expect(find.text('R0'), findsOneWidget);
    expect(find.text('R1999'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('reveal scrolls the target into view', (tester) async {
    controller = make(tree);
    tree.data[null] = [
      for (var i = 0; i < 200; i++) Item(1000 + i, 'R$i'),
      const Item(1, 'One', childCount: 2),
    ];
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    expect(find.text('One.Two'), findsNothing);
    var revealed = false;
    unawaited(controller.reveal([1, 12]).then((ok) => revealed = ok));
    await tester.pumpAndSettle();
    expect(revealed, isTrue);
    expect(find.text('One.Two'), findsOneWidget);
  });

  testWidgets('narrow screens scroll horizontally', (tester) async {
    controller = make(tree);
    await tester.pumpWidget(app(controller, size: const Size(250, 400)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byWidgetPredicate((w) =>
          w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
      findsOneWidget,
    );
  });

  testWidgets('drag handle reorders siblings and persists', (tester) async {
    controller = make(tree);
    final saved = <(int, int?, int)>[];
    await tester.pumpWidget(app(
      controller,
      reorderable: true,
      onReorder: (item, parent, index) async =>
          saved.add((item.id, parent?.id, index)),
    ));
    await tester.pumpAndSettle();
    // Drag "Three" above "One".
    final handle = find.byIcon(Icons.drag_indicator).last;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.roots!.map((i) => i.id), [3, 1, 2]);
    expect(saved, [(3, null, 0)]);
  });
}
