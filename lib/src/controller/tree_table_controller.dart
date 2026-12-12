import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/tree_row.dart';

/// Loads the top-level nodes.
typedef RootsFetcher<T> = Future<List<T>> Function();

/// Loads the children of [parent].
typedef ChildrenFetcher<T> = Future<List<T>> Function(T parent);

/// Saves a change on the backend. Throw to make the controller roll the
/// change back.
typedef PersistCallback = Future<void> Function();

/// Called when a [PersistCallback] throws and a change was rolled back.
typedef MutationErrorCallback = void Function(
  Object error,
  StackTrace stackTrace,
);

/// Load state of the top-level nodes.
enum TreeLoadStatus {
  /// [TreeTableController.load] has not been called yet.
  idle,

  /// Roots are being fetched.
  loading,

  /// Roots are loaded.
  ready,

  /// Fetching the roots failed. See [TreeTableController.error].
  error,
}

/// How rows can be selected.
enum TreeSelectionMode {
  /// No selection.
  none,

  /// At most one row.
  single,

  /// Any number of rows, with checkboxes.
  multiple,
}

class _Node<T, K> {
  _Node(this.item, this.parent);

  T item;
  K? parent;

  /// Loaded children, or null when they have not been fetched yet.
  List<K>? children;
  bool expanded = false;
  bool loading = false;
  Object? error;
  int request = 0;
  Future<void>? pending;
}

/// Headless controller for a lazily loaded tree table.
///
/// It fetches the roots with [RootsFetcher] and the children of a node with
/// [ChildrenFetcher] the first time the node is expanded. Each node has its
/// own loading and error state, so one failing branch does not affect the
/// rest of the tree. The visible part of the tree is exposed as a flat list
/// of [rows], which a virtualized list can render.
///
/// The controller is a plain [ChangeNotifier] with no dependency on any
/// state-management package.
///
/// ```dart
/// final controller = TreeTableController<Category, int>(
///   rootsFetcher: () => api.categories(parentId: null),
///   childrenFetcher: (parent) => api.categories(parentId: parent.id),
///   keyOf: (category) => category.id,
///   hasChildren: (category) => category.childCount > 0,
/// );
/// ```
class TreeTableController<T, K> extends ChangeNotifier {
  /// Creates a controller.
  ///
  /// [keyOf] must return a key that is unique across the whole tree.
  /// [hasChildren] decides whether a node shows an expand button before its
  /// children are fetched. When it is omitted every node is expandable, and a
  /// node that turns out to be empty shows a "no items" placeholder.
  ///
  /// With [cascadeSelection], selecting a node in
  /// [TreeSelectionMode.multiple] also selects its loaded descendants, and a
  /// node becomes selected when all its loaded children are.
  TreeTableController({
    required RootsFetcher<T> rootsFetcher,
    required ChildrenFetcher<T> childrenFetcher,
    required this.keyOf,
    bool Function(T item)? hasChildren,
    TreeSelectionMode selectionMode = TreeSelectionMode.none,
    this.cascadeSelection = true,
    this.showEmptyPlaceholder = true,
    this.onMutationError,
  })  : _rootsFetcher = rootsFetcher,
        _childrenFetcher = childrenFetcher,
        _hasChildren = hasChildren,
        _selectionMode = selectionMode;

  RootsFetcher<T> _rootsFetcher;
  ChildrenFetcher<T> _childrenFetcher;
  final bool Function(T item)? _hasChildren;

  /// Returns the unique key of a node.
  final K Function(T item) keyOf;

  /// Whether multiple selection cascades to descendants and ancestors.
  final bool cascadeSelection;

  /// Whether an expanded node with no children shows a placeholder row.
  final bool showEmptyPlaceholder;

  /// Called when a change made with a persist callback is rolled back.
  final MutationErrorCallback? onMutationError;

  final Map<K, _Node<T, K>> _nodes = {};
  List<K>? _roots;
  TreeLoadStatus _status = TreeLoadStatus.idle;
  Object? _error;
  int _rootsRequest = 0;
  Future<void>? _rootsPending;
  TreeSelectionMode _selectionMode;
  final Set<K> _selected = {};
  K? _highlighted;
  int _revealRequest = 0;
  List<TreeRow<T, K>>? _rows;
  bool _disposed = false;

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  /// Load state of the roots.
  TreeLoadStatus get status => _status;

  /// The error from the last failed roots fetch.
  Object? get error => _error;

  /// Whether the roots are loaded and there are none.
  bool get isEmpty => _status == TreeLoadStatus.ready && _roots!.isEmpty;

  /// The visible part of the tree, flattened in display order.
  List<TreeRow<T, K>> get rows => _rows ??= List.unmodifiable(_buildRows());

  /// The current selection mode.
  TreeSelectionMode get selectionMode => _selectionMode;

  set selectionMode(TreeSelectionMode mode) {
    if (mode == _selectionMode) return;
    _selectionMode = mode;
    if (mode == TreeSelectionMode.none) {
      _selected.clear();
    } else if (mode == TreeSelectionMode.single && _selected.length > 1) {
      final first = _selected.first;
      _selected
        ..clear()
        ..add(first);
    }
    _changed();
  }

  /// Keys of the selected nodes, including nodes that were selected and are
  /// no longer loaded.
  Set<K> get selectedKeys => Set.unmodifiable(_selected);

  /// Selected nodes that are currently loaded.
  List<T> get selectedItems => [
        for (final key in _selected)
          if (_nodes[key] case final node?) node.item,
      ];

  /// The node last passed to [reveal], shown highlighted by the table.
  K? get highlightedKey => _highlighted;

  /// Increases each time [reveal] succeeds. The table uses it to scroll the
  /// revealed row into view once.
  int get revealRequest => _revealRequest;

  /// The loaded node for [key], or null.
  T? itemOf(K key) => _nodes[key]?.item;

  /// The parent key of a loaded node, or null for roots and unknown keys.
  K? parentOf(K key) => _nodes[key]?.parent;

  /// Loaded children of [key], or null when they have not been fetched.
  List<T>? childrenOf(K key) =>
      _nodes[key]?.children?.map((k) => _nodes[k]!.item).toList();

  /// Loaded roots, or null before the first successful [load].
  List<T>? get roots => _roots?.map((k) => _nodes[k]!.item).toList();

  /// Keys from the root down to the parent of [key], for a loaded node.
  List<K> ancestorsOf(K key) {
    final out = <K>[];
    var parent = _nodes[key]?.parent;
    while (parent != null) {
      out.add(parent);
      parent = _nodes[parent]?.parent;
    }
    return out.reversed.toList();
  }

  /// Whether [key] is expanded.
  bool isExpanded(K key) => _nodes[key]?.expanded ?? false;

  /// Index of [key] in [rows], or -1 when it is not visible.
  int indexOfRow(K key) =>
      rows.indexWhere((r) => r.kind == TreeRowKind.node && r.key == key);

  /// Replaces the fetchers, for example when they depend on a language or
  /// filter chosen elsewhere. Call [refresh] or [load] afterwards.
  void setFetchers({
    RootsFetcher<T>? rootsFetcher,
    ChildrenFetcher<T>? childrenFetcher,
  }) {
    if (rootsFetcher != null) _rootsFetcher = rootsFetcher;
    if (childrenFetcher != null) _childrenFetcher = childrenFetcher;
  }

  // ---------------------------------------------------------------------------
  // Loading
  // ---------------------------------------------------------------------------

  /// Fetches the roots and drops everything loaded before.
  ///
  /// A response that arrives after a newer [load] or [refresh] started is
  /// ignored.
  Future<void> load() => _rootsPending = _loadRoots(keepExpanded: false);

  /// Fetches the roots again and reloads every branch that was expanded and
  /// still exists, so the user keeps their place in the tree.
  Future<void> refresh() => _rootsPending = _loadRoots(keepExpanded: true);

  /// Completes when the roots request in flight, if any, finishes.
  Future<void> get ready => _rootsPending ?? Future.value();

  Future<void> _loadRoots({required bool keepExpanded}) async {
    final id = ++_rootsRequest;
    final wasExpanded = keepExpanded
        ? {
            for (final e in _nodes.entries)
              if (e.value.expanded) e.key,
          }
        : const <Never>{};
    _status = TreeLoadStatus.loading;
    _error = null;
    _changed();
    try {
      final items = await _rootsFetcher();
      if (id != _rootsRequest || _disposed) return;
      _nodes.clear();
      _roots = _adopt(items, null);
      _status = TreeLoadStatus.ready;
      _changed();
    } catch (e) {
      if (id != _rootsRequest || _disposed) return;
      _status = TreeLoadStatus.error;
      _error = e;
      _changed();
      return;
    }
    if (wasExpanded.isNotEmpty) {
      await _restoreExpanded(_roots!, wasExpanded, id);
    }
  }

  Future<void> _restoreExpanded(List<K> keys, Set<K> wanted, int id) async {
    await Future.wait([
      for (final key in keys)
        if (wanted.contains(key) && _nodes.containsKey(key))
          () async {
            await expand(key);
            if (id != _rootsRequest || _disposed) return;
            final children = _nodes[key]?.children;
            if (children != null) {
              await _restoreExpanded(children, wanted, id);
            }
          }(),
    ]);
  }

  /// Shows the children of [key], fetching them the first time.
  ///
  /// Completes when the children are shown or the fetch failed.
  Future<void> expand(K key) {
    final node = _nodes[key];
    if (node == null || !_expandable(node)) return Future.value();
    if (!node.expanded) {
      node.expanded = true;
      _changed();
    }
    if (node.children == null && node.pending == null) {
      return _fetchChildren(key, node);
    }
    return node.pending ?? Future.value();
  }

  /// Hides the children of [key]. Loaded children are kept, so expanding
  /// again is instant.
  void collapse(K key) {
    final node = _nodes[key];
    if (node == null || !node.expanded) return;
    node.expanded = false;
    _changed();
  }

  /// Expands or collapses [key].
  Future<void> toggle(K key) {
    if (isExpanded(key)) {
      collapse(key);
      return Future.value();
    }
    return expand(key);
  }

  /// Collapses every node.
  void collapseAll() {
    for (final node in _nodes.values) {
      node.expanded = false;
    }
    _changed();
  }

  /// Fetches the children of [key] again, for example after the user added a
  /// child elsewhere. Grandchildren that still exist keep their state.
  Future<void> reloadChildren(K key) {
    final node = _nodes[key];
    if (node == null) return Future.value();
    return _fetchChildren(key, node);
  }

  /// Retries the failed children fetch of [key], or the roots when [key] is
  /// null.
  Future<void> retry([K? key]) {
    if (key == null) return load();
    return reloadChildren(key);
  }

  /// Expands each key of [path] in order, then highlights the last one and
  /// asks the table to scroll to it.
  ///
  /// Pass the full path from a root to the node you want to show, usually
  /// returned by a search endpoint. Returns false when a key is not found in
  /// the loaded tree or a fetch on the way fails.
  Future<bool> reveal(List<K> path) async {
    if (path.isEmpty) return false;
    if (_status != TreeLoadStatus.ready) await ready;
    for (var i = 0; i < path.length - 1; i++) {
      final node = _nodes[path[i]];
      if (node == null) return false;
      await expand(path[i]);
      if (_disposed || node.error != null) return false;
    }
    if (!_nodes.containsKey(path.last)) return false;
    _highlighted = path.last;
    _revealRequest++;
    _changed();
    return true;
  }

  /// Removes the highlight set by [reveal].
  void clearHighlight() {
    if (_highlighted == null) return;
    _highlighted = null;
    _changed();
  }

  bool _expandable(_Node<T, K> node) {
    final children = node.children;
    if (children != null) return children.isNotEmpty || node.expanded;
    return _hasChildren?.call(node.item) ?? true;
  }

  Future<void> _fetchChildren(K key, _Node<T, K> node) {
    final id = ++node.request;
    node.loading = true;
    node.error = null;
    _changed();
    bool current() =>
        !_disposed && identical(_nodes[key], node) && node.request == id;
    final future = () async {
      try {
        final items = await _childrenFetcher(node.item);
        if (!current()) return;
        _setChildren(key, node, items);
      } catch (e) {
        if (!current()) return;
        node.error = e;
      }
      node.loading = false;
      node.pending = null;
      _changed();
    }();
    node.pending = future;
    return future;
  }

  void _setChildren(K key, _Node<T, K> node, List<T> items) {
    final old = node.children ?? const [];
    final next = _adopt(items, key);
    final keep = next.toSet();
    for (final k in old) {
      if (!keep.contains(k)) _dropSubtree(k);
    }
    node.children = next;
    if (cascadeSelection &&
        _selectionMode == TreeSelectionMode.multiple &&
        _selected.contains(key)) {
      _selected.addAll(next);
    }
  }

  /// Registers [items] as children of [parent] and returns their keys.
  /// A node that already exists under the same parent keeps its state.
  List<K> _adopt(List<T> items, K? parent) {
    final keys = <K>[];
    for (final item in items) {
      final key = keyOf(item);
      final existing = _nodes[key];
      if (existing != null && existing.parent == parent) {
        existing.item = item;
      } else {
        if (existing != null) _detach(key);
        _nodes[key] = _Node(item, parent);
      }
      keys.add(key);
    }
    return keys;
  }

  void _detach(K key) {
    final parent = _nodes[key]?.parent;
    if (parent == null) {
      _roots?.remove(key);
    } else {
      _nodes[parent]?.children?.remove(key);
    }
    _dropSubtree(key);
  }

  void _dropSubtree(K key) {
    final node = _nodes.remove(key);
    for (final child in node?.children ?? const []) {
      _dropSubtree(child);
    }
  }

  // ---------------------------------------------------------------------------
  // Local and optimistic changes
  // ---------------------------------------------------------------------------

  Future<bool> _persist(
      PersistCallback? persist, void Function() rollback) async {
    if (persist == null) return true;
    try {
      await persist();
      return true;
    } catch (e, st) {
      if (_disposed) return false;
      rollback();
      _changed();
      onMutationError?.call(e, st);
      return false;
    }
  }

  /// Replaces a loaded node with [item], matched by [keyOf].
  ///
  /// With [persist], the change shows at once and is rolled back if
  /// [persist] throws. Returns whether the change was kept.
  Future<bool> updateItem(T item, {PersistCallback? persist}) {
    final key = keyOf(item);
    final node = _nodes[key];
    if (node == null) return Future.value(false);
    final old = node.item;
    node.item = item;
    _changed();
    return _persist(persist, () {
      if (identical(_nodes[key], node)) node.item = old;
    });
  }

  /// Inserts [item] under [parentKey] (or as a root) at [index], or at the
  /// end.
  ///
  /// When the parent's children have not been fetched yet nothing is added
  /// locally, because the next fetch will include it. Returns whether the
  /// change was kept.
  Future<bool> insert(
    T item, {
    K? parentKey,
    int? index,
    PersistCallback? persist,
  }) {
    final key = keyOf(item);
    final siblings = parentKey == null ? _roots : _nodes[parentKey]?.children;
    if (siblings == null || _nodes.containsKey(key)) {
      return _persist(persist, () {});
    }
    _nodes[key] = _Node(item, parentKey);
    siblings.insert((index ?? siblings.length).clamp(0, siblings.length), key);
    _changed();
    return _persist(persist, () {
      if (_nodes.containsKey(key)) _detach(key);
    });
  }

  /// Removes [key] and its loaded descendants.
  ///
  /// With [persist], the node disappears at once and comes back in place if
  /// [persist] throws. Returns whether the change was kept.
  Future<bool> remove(K key, {PersistCallback? persist}) {
    final node = _nodes[key];
    if (node == null) return Future.value(false);
    final parent = node.parent;
    final siblings = parent == null ? _roots : _nodes[parent]?.children;
    final index = siblings?.indexOf(key) ?? -1;
    final snapshot = <K, _Node<T, K>>{};
    void collect(K k) {
      final n = _nodes[k];
      if (n == null) return;
      snapshot[k] = n;
      n.children?.forEach(collect);
    }

    collect(key);
    final wasSelected = _selected.intersection(snapshot.keys.toSet());
    final wasHighlighted = _highlighted;
    _detach(key);
    _selected.removeAll(snapshot.keys);
    if (snapshot.containsKey(_highlighted)) _highlighted = null;
    _normalizeAncestors(parent);
    _changed();
    return _persist(persist, () {
      final list = parent == null ? _roots : _nodes[parent]?.children;
      if (list == null || _nodes.containsKey(key)) return;
      _nodes.addAll(snapshot);
      list.insert(index.clamp(0, list.length), key);
      _selected.addAll(wasSelected);
      _highlighted ??= wasHighlighted;
      _normalizeAncestors(parent);
    });
  }

  /// Moves [key] to [newIndex] among its siblings.
  ///
  /// [newIndex] is the final position, counted after the node is taken out.
  /// With [persist], the move shows at once and is undone if [persist]
  /// throws. Returns whether the change was kept.
  Future<bool> reorder(K key, int newIndex, {PersistCallback? persist}) {
    final node = _nodes[key];
    if (node == null) return Future.value(false);
    final siblings =
        node.parent == null ? _roots : _nodes[node.parent]?.children;
    if (siblings == null) return Future.value(false);
    final oldIndex = siblings.indexOf(key);
    final target = newIndex.clamp(0, siblings.length - 1);
    if (oldIndex == target) return Future.value(true);
    siblings
      ..removeAt(oldIndex)
      ..insert(target, key);
    _changed();
    return _persist(persist, () {
      final i = siblings.indexOf(key);
      if (i == -1) return;
      siblings
        ..removeAt(i)
        ..insert(oldIndex.clamp(0, siblings.length), key);
    });
  }

  /// Where a row dragged from [oldIndex] to [newIndex] of [rows] lands
  /// among its siblings, or null when the drop point is outside its parent.
  ///
  /// The indexes follow [ReorderableListView.onReorder]: [newIndex] counts
  /// the dragged row as still in place. The result is the final index among
  /// the siblings, suitable for [reorder].
  int? siblingIndexForDrop(int oldIndex, int newIndex) {
    final list = rows;
    if (oldIndex < 0 || oldIndex >= list.length) return null;
    final moving = list[oldIndex];
    if (moving.kind != TreeRowKind.node) return null;
    final parent = moving.parentKey;
    final siblings =
        (parent == null ? _roots : _nodes[parent]?.children)?.toList();
    if (siblings == null) return null;
    siblings.remove(moving.key);

    final rest = [...list]..removeAt(oldIndex);
    var p = newIndex > oldIndex ? newIndex - 1 : newIndex;
    p = p.clamp(0, rest.length);
    final after = p < rest.length ? rest[p] : null;
    if (after != null &&
        after.kind == TreeRowKind.node &&
        after.parentKey == parent) {
      return siblings.indexOf(after.key);
    }
    if (p == 0) return parent == null ? 0 : null;
    final before = rest[p - 1];
    // Placeholders carry the key of the node they belong to.
    K? k = before.key;
    // Dropped right under the parent row (or its error placeholder).
    if (parent != null && k == parent) return 0;
    while (k != null) {
      final n = _nodes[k];
      if (n == null) return null;
      if (n.parent == parent) {
        final i = siblings.indexOf(k);
        return i == -1 ? null : i + 1;
      }
      k = n.parent;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  /// Selection state of [key]: true, false, or null when only some of its
  /// loaded descendants are selected.
  bool? selectionOf(K key) {
    if (_selected.contains(key)) return true;
    if (_selectionMode == TreeSelectionMode.multiple && cascadeSelection) {
      if (_partialKeys().contains(key)) return null;
    }
    return false;
  }

  /// Selects or deselects [key], following [selectionMode].
  void setSelected(K key, bool selected) {
    switch (_selectionMode) {
      case TreeSelectionMode.none:
        return;
      case TreeSelectionMode.single:
        _selected.clear();
        if (selected) _selected.add(key);
      case TreeSelectionMode.multiple:
        if (cascadeSelection) {
          void apply(K k) {
            selected ? _selected.add(k) : _selected.remove(k);
            _nodes[k]?.children?.forEach(apply);
          }

          apply(key);
          _normalizeAncestors(_nodes[key]?.parent);
        } else {
          selected ? _selected.add(key) : _selected.remove(key);
        }
    }
    _changed();
  }

  /// Flips the selection of [key]. A partly selected node becomes selected.
  void toggleSelection(K key) => setSelected(key, selectionOf(key) != true);

  /// Deselects everything.
  void clearSelection() {
    if (_selected.isEmpty) return;
    _selected.clear();
    _changed();
  }

  void _normalizeAncestors(K? start) {
    if (!cascadeSelection || _selectionMode != TreeSelectionMode.multiple) {
      return;
    }
    var k = start;
    while (k != null) {
      final node = _nodes[k];
      if (node == null) return;
      final children = node.children;
      if (children != null && children.isNotEmpty) {
        if (children.every(_selected.contains)) {
          _selected.add(k);
        } else {
          _selected.remove(k);
        }
      }
      k = node.parent;
    }
  }

  Set<K>? _partial;

  Set<K> _partialKeys() {
    return _partial ??= {
      for (final key in _selected) ...ancestorsOf(key),
    }..removeAll(_selected);
  }

  // ---------------------------------------------------------------------------
  // Rows
  // ---------------------------------------------------------------------------

  List<TreeRow<T, K>> _buildRows() {
    final out = <TreeRow<T, K>>[];
    final roots = _roots;
    if (roots == null) return out;
    final showSelection = _selectionMode != TreeSelectionMode.none;

    void walk(List<K> keys, K? parent, int depth) {
      for (var i = 0; i < keys.length; i++) {
        final key = keys[i];
        final node = _nodes[key]!;
        out.add(TreeRow<T, K>(
          kind: TreeRowKind.node,
          key: key,
          depth: depth,
          parentKey: parent,
          item: node.item,
          isExpanded: node.expanded,
          hasChildren: _expandable(node),
          isLoading: node.loading,
          error: node.error,
          selected: showSelection ? selectionOf(key) : false,
          indexInParent: i,
          siblingCount: keys.length,
        ));
        if (!node.expanded) continue;
        final children = node.children;
        TreeRow<T, K> placeholder(TreeRowKind kind) => TreeRow<T, K>(
              kind: kind,
              key: key,
              depth: depth + 1,
              parentKey: key,
              error: node.error,
            );
        if (children == null) {
          if (node.loading) {
            out.add(placeholder(TreeRowKind.loading));
          } else if (node.error != null) {
            out.add(placeholder(TreeRowKind.error));
          }
        } else if (children.isEmpty) {
          if (showEmptyPlaceholder) out.add(placeholder(TreeRowKind.empty));
        } else {
          if (node.error != null) out.add(placeholder(TreeRowKind.error));
          walk(children, key, depth + 1);
        }
      }
    }

    walk(roots, null, 0);
    return out;
  }

  void _changed() {
    _rows = null;
    _partial = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
