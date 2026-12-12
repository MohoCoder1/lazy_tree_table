import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:lazy_tree_table/lazy_tree_table.dart';

void main() => runApp(const DemoApp());

/// A category in the demo backend.
class Category {
  const Category({
    required this.id,
    required this.name,
    required this.parentId,
    required this.childCount,
    required this.published,
  });

  final int id;
  final String name;
  final int? parentId;
  final int childCount;
  final bool published;

  Category copyWith({String? name, bool? published}) => Category(
        id: id,
        name: name ?? this.name,
        parentId: parentId,
        childCount: childCount,
        published: published ?? this.published,
      );
}

/// A fake backend with latency and optional random failures.
class FakeCategoryApi {
  FakeCategoryApi({this.latency = const Duration(milliseconds: 600)}) {
    var id = 1;
    void grow(int? parent, int depth, int count) {
      for (var i = 0; i < count; i++) {
        final myId = id++;
        final kids = depth < 3 ? _random.nextInt(5) : 0;
        _children.putIfAbsent(parent, () => []).add(myId);
        _byId[myId] = Category(
          id: myId,
          name: parent == null
              ? 'Category $myId'
              : '${_byId[parent]!.name.split(' ').last}.${i + 1}',
          parentId: parent,
          childCount: kids,
          published: _random.nextBool(),
        );
        grow(myId, depth + 1, kids);
      }
    }

    grow(null, 0, 40);
  }

  final Duration latency;
  final _random = Random(7);
  final _byId = <int, Category>{};
  final _children = <int?, List<int>>{};

  /// Probability that a request fails, to try the retry rows.
  double failureRate = 0;

  Future<void> _wait() async {
    await Future<void>.delayed(latency);
    if (_random.nextDouble() < failureRate) {
      throw Exception('Network error');
    }
  }

  Future<List<Category>> children(int? parentId) async {
    await _wait();
    return [for (final id in _children[parentId] ?? <int>[]) _byId[id]!];
  }

  Future<void> save(Category category) async {
    await _wait();
    _byId[category.id] = category;
  }

  Future<void> delete(int id) async {
    await _wait();
    final parent = _byId[id]!.parentId;
    _children[parent]!.remove(id);
  }

  Future<void> move(int id, int newIndex) async {
    await _wait();
    final siblings = _children[_byId[id]!.parentId]!;
    siblings
      ..remove(id)
      ..insert(newIndex, id);
  }

  /// Path from a root to the first category whose name contains [query].
  Future<List<int>?> searchPath(String query) async {
    await Future<void>.delayed(latency ~/ 2);
    final q = query.toLowerCase();
    for (final c in _byId.values) {
      if (c.name.toLowerCase().contains(q)) {
        final path = <int>[c.id];
        var parent = c.parentId;
        while (parent != null) {
          path.insert(0, parent);
          parent = _byId[parent]!.parentId;
        }
        return path;
      }
    }
    return null;
  }
}

class DemoApp extends StatefulWidget {
  const DemoApp({super.key, this.api});

  /// Injected by tests.
  final FakeCategoryApi? api;

  @override
  State<DemoApp> createState() => _DemoAppState();
}

class _DemoAppState extends State<DemoApp> {
  Locale _locale = const Locale('fa');

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: _locale,
      supportedLocales: const [Locale('en'), Locale('fa'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        extensions: [
          TreeTableTheme(levelTint: Colors.teal.withValues(alpha: 0.03)),
        ],
      ),
      home: CategoriesPage(
        api: widget.api ?? FakeCategoryApi(),
        locale: _locale,
        onLocaleChanged: (l) => setState(() => _locale = l),
      ),
    );
  }
}

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({
    super.key,
    required this.api,
    required this.locale,
    required this.onLocaleChanged,
  });

  final FakeCategoryApi api;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  late final TreeTableController<Category, int> controller =
      TreeTableController(
    rootsFetcher: () => widget.api.children(null),
    childrenFetcher: (parent) => widget.api.children(parent.id),
    keyOf: (c) => c.id,
    hasChildren: (c) => c.childCount > 0,
    onMutationError: (error, _) => _snack('Change undone: $error'),
  );

  final _search = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    _search.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _reveal() async {
    final query = _search.text.trim();
    if (query.isEmpty) return;
    final path = await widget.api.searchPath(query);
    if (path == null || !await controller.reveal(path)) {
      _snack('Not found: $query');
    }
  }

  Future<void> _rename(Category c) async {
    final field = TextEditingController(text: c.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        content: TextField(controller: field, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    field.dispose();
    if (name == null || name.trim().isEmpty) return;
    final updated = c.copyWith(name: name.trim());
    await controller.updateItem(
      updated,
      persist: () => widget.api.save(updated),
    );
  }

  @override
  Widget build(BuildContext context) {
    final columns = <TreeTableColumn<Category, int>>[
      TreeTableColumn.text(
        id: 'name',
        title: widget.locale.languageCode == 'fa' ? 'نام' : 'Name',
        valueOf: (c) => c.name,
        isTree: true,
        width: 280,
        flex: 3,
      ),
      TreeTableColumn(
        id: 'status',
        title: widget.locale.languageCode == 'fa' ? 'وضعیت' : 'Status',
        width: 120,
        cellBuilder: (context, c, row) => Switch(
          value: c.published,
          onChanged: (v) {
            final updated = c.copyWith(published: v);
            controller.updateItem(
              updated,
              persist: () => widget.api.save(updated),
            );
          },
        ),
      ),
      TreeTableColumn(
        id: 'actions',
        title: '',
        width: 128,
        alignment: AlignmentDirectional.centerEnd,
        cellBuilder: (context, c, row) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _rename(c),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () => controller.remove(
                c.id,
                persist: () => widget.api.delete(c.id),
              ),
            ),
          ],
        ),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('lazy_tree_table'),
        actions: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'fa', label: Text('فا')),
              ButtonSegment(value: 'en', label: Text('EN')),
              ButtonSegment(value: 'ar', label: Text('ع')),
            ],
            selected: {widget.locale.languageCode},
            onSelectionChanged: (s) => widget.onLocaleChanged(Locale(s.first)),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: TreeTable<Category, int>(
          controller: controller,
          columns: columns,
          reorderable: true,
          onReorder: (item, parent, index) => widget.api.move(item.id, index),
          header: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search),
                      hintText: 'e.g. 3.2.1',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _reveal(),
                  ),
                ),
                SegmentedButton<TreeSelectionMode>(
                  segments: const [
                    ButtonSegment(
                      value: TreeSelectionMode.none,
                      icon: Icon(Icons.block),
                    ),
                    ButtonSegment(
                      value: TreeSelectionMode.single,
                      icon: Icon(Icons.radio_button_checked),
                    ),
                    ButtonSegment(
                      value: TreeSelectionMode.multiple,
                      icon: Icon(Icons.checklist),
                    ),
                  ],
                  selected: {controller.selectionMode},
                  onSelectionChanged: (s) =>
                      setState(() => controller.selectionMode = s.first),
                ),
                FilterChip(
                  label: const Text('30% failures'),
                  selected: widget.api.failureRate > 0,
                  onSelected: (v) =>
                      setState(() => widget.api.failureRate = v ? 0.3 : 0),
                ),
                IconButton(
                  tooltip: 'Collapse all',
                  icon: const Icon(Icons.unfold_less),
                  onPressed: controller.collapseAll,
                ),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh),
                  onPressed: controller.refresh,
                ),
                ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => Text(
                    '${controller.selectedKeys.length} selected',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
