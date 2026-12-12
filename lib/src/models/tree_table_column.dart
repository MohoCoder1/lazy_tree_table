import 'package:flutter/widgets.dart';

import 'tree_row.dart';

/// Builds the content of one cell.
typedef TreeCellBuilder<T, K> = Widget Function(
  BuildContext context,
  T item,
  TreeRow<T, K> row,
);

/// A column of a [TreeTable].
@immutable
class TreeTableColumn<T, K> {
  /// Creates a column.
  ///
  /// [width] is the minimum width. Columns with a [flex] share the space left
  /// over when the table is wider than the sum of the widths.
  ///
  /// The first column with [isTree] set (or the first column, if none is)
  /// gets the indentation and the expand button.
  const TreeTableColumn({
    required this.id,
    required this.title,
    required this.cellBuilder,
    this.headerBuilder,
    this.width = 160,
    this.flex,
    this.alignment = AlignmentDirectional.centerStart,
    this.isTree = false,
    this.visible = true,
  })  : assert(width > 0),
        assert(flex == null || flex > 0);

  /// A text column that reads its value with [valueOf].
  factory TreeTableColumn.text({
    required String id,
    required String title,
    required String Function(T item) valueOf,
    double width = 160,
    int? flex,
    AlignmentGeometry alignment = AlignmentDirectional.centerStart,
    bool isTree = false,
    bool visible = true,
  }) {
    return TreeTableColumn<T, K>(
      id: id,
      title: title,
      width: width,
      flex: flex,
      alignment: alignment,
      isTree: isTree,
      visible: visible,
      cellBuilder: (context, item, row) => Text(
        valueOf(item),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  /// Stable identifier.
  final String id;

  /// Header text.
  final String title;

  /// Builds each cell.
  final TreeCellBuilder<T, K> cellBuilder;

  /// Replaces the default header text.
  final WidgetBuilder? headerBuilder;

  /// Minimum width in logical pixels. For the tree column this includes the
  /// indentation of the deepest visible level you expect.
  final double width;

  /// Share of the extra horizontal space, or null for a fixed width.
  final int? flex;

  /// Alignment of header and cells. Directional, so it flips in RTL.
  final AlignmentGeometry alignment;

  /// Whether this column shows the indentation and expand button.
  final bool isTree;

  /// Whether the column is shown.
  final bool visible;
}

/// Resolves column widths for [available] horizontal space.
///
/// Every column gets at least its minimum width. Space left over is shared
/// between flex columns in proportion to their flex. When there is not
/// enough space, the table scrolls horizontally.
List<double> resolveTreeColumnWidths(
  List<({double width, int? flex})> columns,
  double available,
) {
  final minTotal = columns.fold<double>(0, (sum, c) => sum + c.width);
  final totalFlex = columns.fold<int>(0, (sum, c) => sum + (c.flex ?? 0));
  final extra = available.isFinite ? available - minTotal : 0.0;
  if (extra <= 0 || totalFlex == 0) {
    return [for (final c in columns) c.width];
  }
  return [
    for (final c in columns)
      c.width + (c.flex == null ? 0 : extra * c.flex! / totalFlex),
  ];
}
