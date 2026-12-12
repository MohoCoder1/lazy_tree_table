import 'package:flutter/foundation.dart';

/// What a line of the flattened tree shows.
enum TreeRowKind {
  /// A data row for one node.
  node,

  /// Placeholder under an expanded node whose children are loading.
  loading,

  /// Placeholder under an expanded node whose children failed to load.
  error,

  /// Placeholder under an expanded node that turned out to have no children.
  empty,
}

/// One visible line of the tree, as the table renders it.
///
/// The controller flattens the expanded part of the tree into a list of
/// [TreeRow]s, so the table can build only the lines on screen.
@immutable
class TreeRow<T, K> {
  /// Creates a row. Usually only the controller does this.
  const TreeRow({
    required this.kind,
    required this.key,
    required this.depth,
    required this.parentKey,
    this.item,
    this.isExpanded = false,
    this.hasChildren = false,
    this.isLoading = false,
    this.error,
    this.selected = false,
    this.indexInParent = 0,
    this.siblingCount = 1,
  });

  /// What this line shows.
  final TreeRowKind kind;

  /// Key of the node. For a placeholder, the key of the node it belongs to.
  final K key;

  /// Nesting level, 0 for roots. A placeholder is one level deeper than its
  /// node.
  final int depth;

  /// Key of the parent node, or null for roots and root placeholders.
  final K? parentKey;

  /// The node's data. Null only for placeholders.
  final T? item;

  /// Whether the node's children are shown.
  final bool isExpanded;

  /// Whether the node can be expanded.
  final bool hasChildren;

  /// Whether the node's children are being fetched.
  final bool isLoading;

  /// The last error from fetching the node's children, if any.
  final Object? error;

  /// Selection state: true, false, or null when only some of the loaded
  /// descendants are selected.
  final bool? selected;

  /// Position of the node among its siblings.
  final int indexInParent;

  /// Number of siblings including this node.
  final int siblingCount;

  /// Whether this is the last child of its parent.
  bool get isLastSibling => indexInParent == siblingCount - 1;

  /// A stable id for this line, unique within the flattened list.
  String get id => '${kind.name}:$key';

  @override
  String toString() => 'TreeRow(${kind.name}, $key, depth $depth)';
}
