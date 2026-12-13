# lazy_tree_table

A multi-column tree table for Flutter that loads children lazily, one
branch at a time, from your backend.

Most tree packages are single-column tree views, and most data grids treat
hierarchy as an afterthought. Admin panels usually need both: a category or
menu tree with several columns (status, actions, counts), where each level
comes from the server only when the user opens it. `lazy_tree_table` does
that part: you give it two fetch functions, and it handles loading, errors,
caching, selection and reordering for each branch. It is also RTL-first,
with built-in Persian and Arabic strings.

[![pub package](https://img.shields.io/pub/v/lazy_tree_table.svg)](https://pub.dev/packages/lazy_tree_table)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![lazy_tree_table demo](https://raw.githubusercontent.com/MohoCoder1/lazy_tree_table/main/doc/demo.gif)

**[Live demo](https://mohocoder1.github.io/lazy_tree_table/)**

For flat, paginated lists, see the sibling package
[paged_admin_table](https://pub.dev/packages/paged_admin_table) and
[the article about it](https://medium.com/@mohocoder/admin-tables-in-flutter-that-dont-load-your-whole-database-c53f6ff58bd4).

## Features

- **Lazy loading per branch.** `rootsFetcher` and `childrenFetcher`. A
  node's children are fetched the first time it opens and kept after it
  closes.
- **Per-node loading, error and retry.** One failing branch shows its own
  error row with a retry button. The rest of the tree keeps working.
- **Headless controller.** `TreeTableController` is a plain
  `ChangeNotifier` with no dependency on bloc, riverpod or provider.
- **Virtualized rows.** The visible tree is flattened into a list and only
  the rows on screen are built, so thousands of loaded nodes stay smooth.
- **Multi-column**, with a pinned header, flex columns that fill the width,
  and horizontal scrolling on narrow screens.
- **Refresh that keeps your place.** `refresh()` reloads the roots and then
  every branch that was open. `reloadChildren(key)` reloads one branch and
  keeps the state of grandchildren that still exist.
- **Reveal.** `reveal([rootId, childId, targetId])` opens each level in
  turn, highlights the target and scrolls to it. Pair it with a search
  endpoint that returns a path.
- **Drag-and-drop reorder** among siblings, with a persist callback.
  Drops outside the parent are ignored.
- **Selection**: none, single, or multiple with tri-state checkboxes.
  Selecting a parent selects its loaded children, children loaded later
  inherit it, and a parent becomes selected when all its children are.
- **Optimistic changes.** `updateItem`, `insert`, `remove` and `reorder`
  show at once. If the persist callback throws, the change is rolled back
  in place, including removed subtrees and their selection.
- **Race-safe.** A slow response for an old request never overwrites a newer
  one, for the roots and for each branch. Responses after `dispose` are
  ignored.
- **RTL and localization.** Indentation, guide lines and the expand arrow
  follow `Directionality`. English, Persian and Arabic strings are built in.
- **Themeable** through a `ThemeExtension`: row height, indentation, level
  tint, guide lines, selection and highlight colors.

## Getting started

```yaml
dependencies:
  lazy_tree_table: ^0.1.0
```

```dart
import 'package:lazy_tree_table/lazy_tree_table.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  late final controller = TreeTableController<Category, int>(
    rootsFetcher: () => api.categories(parentId: null),
    childrenFetcher: (parent) => api.categories(parentId: parent.id),
    keyOf: (c) => c.id,
    hasChildren: (c) => c.childCount > 0,
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TreeTable<Category, int>(
      controller: controller,
      columns: [
        TreeTableColumn.text(
          id: 'name',
          title: 'Name',
          valueOf: (c) => c.name,
          isTree: true,
          width: 260,
          flex: 2,
        ),
        TreeTableColumn(
          id: 'status',
          title: 'Status',
          width: 120,
          cellBuilder: (context, c, row) => Text(c.published ? 'On' : 'Off'),
        ),
      ],
    );
  }
}
```

The table needs a bounded height, for example inside an `Expanded`.

## Changes with rollback

```dart
await controller.updateItem(
  category.copyWith(published: true),
  persist: () => api.save(category.id, published: true),
);

await controller.remove(id, persist: () => api.delete(id));
```

Each call returns `true` if the change was kept. Pass `onMutationError` to
the controller to show a message when one is rolled back.

## Reordering

```dart
TreeTable<Category, int>(
  controller: controller,
  columns: columns,
  reorderable: true,
  onReorder: (item, parent, newIndex) =>
      api.move(item.id, parentId: parent?.id, index: newIndex),
)
```

A node can be dragged while it is collapsed. It moves only among its
siblings.

## Reveal a search result

```dart
final path = await api.searchPath('Laptops'); // e.g. [1, 14, 203]
await controller.reveal(path);
```

## Selection

```dart
TreeTableController<Category, int>(
  // ...
  selectionMode: TreeSelectionMode.multiple,
);

controller.selectedKeys;   // every selected key
controller.selectedItems;  // selected nodes that are loaded
controller.selectionOf(id); // true, false, or null (partly selected)
```

## Theming

```dart
ThemeData(
  extensions: [
    TreeTableTheme(
      rowHeight: 44,
      indentWidth: 20,
      levelTint: Colors.teal.withValues(alpha: 0.03),
      guideColor: Colors.black12,
    ),
  ],
)
```

## Example

`example/` has a categories tree with a fake backend: latency, a switch
for random failures, search and reveal, selection modes, inline edit and
delete with rollback, drag-and-drop, and a Persian / English / Arabic
switch.

## License

MIT
