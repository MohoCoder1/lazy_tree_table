import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../controller/tree_table_controller.dart';
import '../models/tree_row.dart';
import '../models/tree_table_column.dart';
import '../models/tree_table_strings.dart';
import '../theme/tree_table_theme.dart';

/// Saves a drag-and-drop move on the backend. Throw to undo the move.
///
/// [parent] is null for roots. [newIndex] is the final position among the
/// siblings.
typedef TreeReorderCallback<T> = Future<void> Function(
  T item,
  T? parent,
  int newIndex,
);

/// A multi-column tree table whose children load lazily, one branch at a
/// time.
///
/// Give it a [TreeTableController] and a list of [columns]. Only the rows on
/// screen are built, so trees with thousands of loaded nodes stay smooth.
/// The table needs a bounded height, for example inside an [Expanded].
///
/// ```dart
/// TreeTable<Category, int>(
///   controller: controller,
///   columns: [
///     TreeTableColumn.text(
///       id: 'name',
///       title: 'Name',
///       valueOf: (c) => c.name,
///       isTree: true,
///       flex: 2,
///     ),
///     TreeTableColumn.text(id: 'slug', title: 'Slug', valueOf: (c) => c.slug),
///   ],
/// )
/// ```
class TreeTable<T, K> extends StatefulWidget {
  /// Creates a tree table.
  const TreeTable({
    super.key,
    required this.controller,
    required this.columns,
    this.header,
    this.onRowTap,
    this.toggleOnTap = true,
    this.reorderable = false,
    this.onReorder,
    this.strings,
    this.emptyBuilder,
    this.errorBuilder,
    this.autoLoad = true,
    this.scrollController,
  });

  /// Owns the data. The table does not dispose it.
  final TreeTableController<T, K> controller;

  /// Columns, in display order. Columns with `visible: false` are skipped.
  final List<TreeTableColumn<T, K>> columns;

  /// Shown above the column headers, for example a title and buttons.
  final Widget? header;

  /// Called when a data row is tapped.
  final void Function(T item, TreeRow<T, K> row)? onRowTap;

  /// Whether tapping a row expands or collapses it when there is no
  /// selection. The expand button always works.
  final bool toggleOnTap;

  /// Whether rows show a drag handle to reorder them among their siblings.
  /// A node can be dragged while it is collapsed.
  final bool reorderable;

  /// Persists a drag-and-drop move. The move shows at once and is undone if
  /// this throws.
  final TreeReorderCallback<T>? onReorder;

  /// Texts. Defaults to [TreeTableStrings.of].
  final TreeTableStrings? strings;

  /// Replaces the view shown when there are no roots.
  final WidgetBuilder? emptyBuilder;

  /// Replaces the view shown when the roots failed to load.
  final Widget Function(BuildContext context, Object error, VoidCallback retry)?
      errorBuilder;

  /// Whether the table calls [TreeTableController.load] if nothing was
  /// loaded yet.
  final bool autoLoad;

  /// Controls the vertical scroll position.
  final ScrollController? scrollController;

  @override
  State<TreeTable<T, K>> createState() => _TreeTableState<T, K>();
}

class _TreeTableState<T, K> extends State<TreeTable<T, K>> {
  ScrollController? _ownScroll;
  int _handledReveal = 0;

  ScrollController get _scroll =>
      widget.scrollController ?? (_ownScroll ??= ScrollController());

  @override
  void initState() {
    super.initState();
    _handledReveal = widget.controller.revealRequest;
    widget.controller.addListener(_onControllerChanged);
    _maybeLoad();
  }

  @override
  void didUpdateWidget(covariant TreeTable<T, K> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _handledReveal = widget.controller.revealRequest;
      _maybeLoad();
    }
  }

  void _maybeLoad() {
    if (widget.autoLoad && widget.controller.status == TreeLoadStatus.idle) {
      final controller = widget.controller;
      // Not during build: load() notifies listeners synchronously.
      scheduleMicrotask(() {
        if (mounted && controller.status == TreeLoadStatus.idle) {
          controller.load();
        }
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _ownScroll?.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final controller = widget.controller;
    if (controller.revealRequest != _handledReveal) {
      _handledReveal = controller.revealRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToHighlight());
    }
  }

  void _scrollToHighlight({bool retried = false}) {
    if (!mounted) return;
    final key = widget.controller.highlightedKey;
    if (key == null) return;
    final index = widget.controller.indexOfRow(key);
    if (index < 0 || !_scroll.hasClients) return;
    final rowHeight = TreeTableTheme.of(context).rowHeight!;
    final position = _scroll.position;
    final viewport = position.viewportDimension;
    final top = index * rowHeight;
    if (top >= position.pixels &&
        top + rowHeight <= position.pixels + viewport) {
      return;
    }
    final contentMax =
        math.max(0.0, widget.controller.rows.length * rowHeight - viewport);
    final target = (top - (viewport - rowHeight) / 2).clamp(0.0, contentMax);
    if (target > position.maxScrollExtent + 0.5 && !retried) {
      // The viewport has not measured the newly expanded rows yet. Moving to
      // the current end makes it lay them out; then scroll for real.
      _scroll.jumpTo(position.maxScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToHighlight(retried: true),
      );
      WidgetsBinding.instance.scheduleFrame();
      return;
    }
    _scroll.animateTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = TreeTableTheme.of(context);
    final strings = widget.strings ?? TreeTableStrings.of(context);
    final radius = BorderRadius.circular(theme.borderRadius!);

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.borderColor!),
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) => LayoutBuilder(
            builder: (context, constraints) =>
                _buildTable(context, constraints, theme, strings),
          ),
        ),
      ),
    );
  }

  Widget _buildTable(
    BuildContext context,
    BoxConstraints constraints,
    TreeTableTheme theme,
    TreeTableStrings strings,
  ) {
    final controller = widget.controller;
    final columns = [
      for (final c in widget.columns)
        if (c.visible) c,
    ];
    var treeIndex = columns.indexWhere((c) => c.isTree);
    if (treeIndex == -1) treeIndex = 0;

    final layout = _Layout(
      handleWidth: widget.reorderable ? 40 : 0,
      selectWidth: controller.selectionMode == TreeSelectionMode.none ? 0 : 48,
      widths: resolveTreeColumnWidths(
        [for (final c in columns) (width: c.width, flex: c.flex)],
        constraints.maxWidth -
            (widget.reorderable ? 40 : 0) -
            (controller.selectionMode == TreeSelectionMode.none ? 0 : 48),
      ),
      treeIndex: treeIndex,
    );
    final totalWidth = layout.total;
    final scrollsHorizontally = totalWidth > constraints.maxWidth + 0.5;

    Widget table = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HeaderRow<T, K>(columns: columns, layout: layout, theme: theme),
        if (controller.status == TreeLoadStatus.loading &&
            controller.roots != null)
          const LinearProgressIndicator(minHeight: 2)
        else
          const SizedBox(height: 2),
        Expanded(child: _buildBody(context, columns, layout, theme, strings)),
      ],
    );

    if (scrollsHorizontally) {
      table = Scrollbar(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: totalWidth, child: table),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.header != null) widget.header!,
        Expanded(child: table),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<TreeTableColumn<T, K>> columns,
    _Layout layout,
    TreeTableTheme theme,
    TreeTableStrings strings,
  ) {
    final controller = widget.controller;
    switch (controller.status) {
      case TreeLoadStatus.idle:
      case TreeLoadStatus.loading when controller.roots == null:
        return const Center(child: CircularProgressIndicator());
      case TreeLoadStatus.error:
        if (widget.errorBuilder != null) {
          return widget.errorBuilder!(
            context,
            controller.error!,
            controller.load,
          );
        }
        return _MessageView(
          icon: Icons.error_outline,
          message: strings.loadFailed,
          action: TextButton.icon(
            onPressed: controller.load,
            icon: const Icon(Icons.refresh),
            label: Text(strings.retry),
          ),
        );
      case TreeLoadStatus.loading:
      case TreeLoadStatus.ready:
        break;
    }
    final rows = controller.rows;
    if (rows.isEmpty) {
      return widget.emptyBuilder?.call(context) ??
          _MessageView(icon: Icons.inbox_outlined, message: strings.noData);
    }

    Widget itemBuilder(BuildContext context, int index) {
      final row = rows[index];
      return _TreeRowView<T, K>(
        key: ValueKey(row.id),
        index: index,
        row: row,
        columns: columns,
        layout: layout,
        theme: theme,
        strings: strings,
        controller: controller,
        reorderable: widget.reorderable,
        onTap: row.kind == TreeRowKind.node ? () => _onTap(row) : null,
      );
    }

    if (widget.reorderable) {
      return ReorderableListView.builder(
        scrollController: _scroll,
        buildDefaultDragHandles: false,
        itemExtent: theme.rowHeight,
        itemCount: rows.length,
        onReorder: _onReorder,
        itemBuilder: itemBuilder,
      );
    }
    return ListView.builder(
      controller: _scroll,
      itemExtent: theme.rowHeight,
      itemCount: rows.length,
      itemBuilder: itemBuilder,
    );
  }

  void _onTap(TreeRow<T, K> row) {
    final controller = widget.controller;
    if (controller.selectionMode != TreeSelectionMode.none) {
      controller.toggleSelection(row.key);
    } else if (widget.toggleOnTap && row.hasChildren) {
      controller.toggle(row.key);
    }
    widget.onRowTap?.call(row.item as T, row);
  }

  void _onReorder(int oldIndex, int newIndex) {
    final controller = widget.controller;
    final target = controller.siblingIndexForDrop(oldIndex, newIndex);
    if (target == null) return;
    final row = controller.rows[oldIndex];
    final parentKey = row.parentKey;
    final parent = parentKey == null ? null : controller.itemOf(parentKey);
    final persist = widget.onReorder;
    controller.reorder(
      row.key,
      target,
      persist:
          persist == null ? null : () => persist(row.item as T, parent, target),
    );
  }
}

class _Layout {
  _Layout({
    required this.handleWidth,
    required this.selectWidth,
    required this.widths,
    required this.treeIndex,
  });

  final double handleWidth;
  final double selectWidth;
  final List<double> widths;
  final int treeIndex;

  double get leading => handleWidth + selectWidth;
  double get total => widths.fold(leading, (sum, w) => sum + w);

  /// Distance from the start edge to the tree column.
  double get treeOffset {
    var offset = leading;
    for (var i = 0; i < treeIndex && i < widths.length; i++) {
      offset += widths[i];
    }
    return offset;
  }
}

class _HeaderRow<T, K> extends StatelessWidget {
  const _HeaderRow({
    required this.columns,
    required this.layout,
    required this.theme,
  });

  final List<TreeTableColumn<T, K>> columns;
  final _Layout layout;
  final TreeTableTheme theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: theme.headerHeight,
      decoration: BoxDecoration(
        color: theme.headerBackgroundColor,
        border: Border(bottom: BorderSide(color: theme.borderColor!)),
      ),
      child: DefaultTextStyle.merge(
        style: theme.headerTextStyle,
        child: Row(
          children: [
            SizedBox(width: layout.leading),
            for (var i = 0; i < columns.length; i++)
              SizedBox(
                width: layout.widths[i],
                child: Padding(
                  padding: theme.cellPadding!,
                  child: Align(
                    alignment: columns[i].alignment,
                    child: columns[i].headerBuilder?.call(context) ??
                        Text(
                          columns[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TreeRowView<T, K> extends StatelessWidget {
  const _TreeRowView({
    super.key,
    required this.index,
    required this.row,
    required this.columns,
    required this.layout,
    required this.theme,
    required this.strings,
    required this.controller,
    required this.reorderable,
    required this.onTap,
  });

  final int index;
  final TreeRow<T, K> row;
  final List<TreeTableColumn<T, K>> columns;
  final _Layout layout;
  final TreeTableTheme theme;
  final TreeTableStrings strings;
  final TreeTableController<T, K> controller;
  final bool reorderable;
  final VoidCallback? onTap;

  Color? _background() {
    if (row.kind == TreeRowKind.node) {
      if (controller.highlightedKey == row.key) return theme.highlightColor;
      if (row.selected != false) return theme.selectedRowColor;
    }
    final tint = theme.levelTint;
    if (tint == null || row.depth == 0) return null;
    return tint.withValues(alpha: math.min(1, tint.a * row.depth));
  }

  @override
  Widget build(BuildContext context) {
    final content = row.kind == TreeRowKind.node
        ? _buildNode(context)
        : _buildPlaceholder(context);
    return Material(
      color: _background() ?? Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: theme.hoverColor,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.borderColor!.withValues(alpha: 0.6),
                width: 0.5,
              ),
            ),
          ),
          child: DefaultTextStyle.merge(
              style: theme.cellTextStyle, child: content),
        ),
      ),
    );
  }

  Widget _buildNode(BuildContext context) {
    final item = row.item as T;
    final canDrag = reorderable && !row.isExpanded && row.siblingCount > 1;
    return Row(
      children: [
        if (layout.handleWidth > 0)
          SizedBox(
            width: layout.handleWidth,
            child: canDrag
                ? ReorderableDragStartListener(
                    index: index,
                    child: Tooltip(
                      message: strings.reorder,
                      child: const MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: Icon(Icons.drag_indicator, size: 20),
                      ),
                    ),
                  )
                : null,
          ),
        if (layout.selectWidth > 0)
          SizedBox(
            width: layout.selectWidth,
            child: Checkbox(
              tristate: true,
              value: row.selected,
              shape: controller.selectionMode == TreeSelectionMode.single
                  ? const CircleBorder()
                  : null,
              semanticLabel: strings.select,
              onChanged: (_) => controller.toggleSelection(row.key),
            ),
          ),
        for (var i = 0; i < columns.length; i++)
          SizedBox(
            width: layout.widths[i],
            child: Padding(
              padding: theme.cellPadding!,
              child: i == layout.treeIndex
                  ? _TreeCell(
                      row: row,
                      theme: theme,
                      strings: strings,
                      onToggle: () => controller.toggle(row.key),
                      child: Align(
                        alignment: columns[i].alignment,
                        child: columns[i].cellBuilder(context, item, row),
                      ),
                    )
                  : Align(
                      alignment: columns[i].alignment,
                      child: columns[i].cellBuilder(context, item, row),
                    ),
            ),
          ),
      ],
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    final start = layout.treeOffset +
        theme.cellPadding!.horizontal / 2 +
        row.depth * theme.indentWidth! +
        _TreeCell.toggleWidth;
    final style = theme.placeholderTextStyle;
    final Widget content = switch (row.kind) {
      TreeRowKind.loading => const SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      TreeRowKind.error => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline,
                size: 16, color: Theme.of(context).colorScheme.error),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                strings.loadChildrenFailed,
                style: style,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              onPressed: () => controller.retry(row.key),
              child: Text(strings.retry),
            ),
          ],
        ),
      _ => Text(strings.noChildren, style: style),
    };
    return Stack(
      children: [
        Positioned.fill(
          child: _Guides(
            depth: row.depth,
            offset: layout.treeOffset + theme.cellPadding!.horizontal / 2,
            indent: theme.indentWidth!,
            color: theme.guideColor,
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: start),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: content,
          ),
        ),
      ],
    );
  }
}

class _TreeCell<T, K> extends StatelessWidget {
  const _TreeCell({
    required this.row,
    required this.theme,
    required this.strings,
    required this.onToggle,
    required this.child,
  });

  static const toggleWidth = 32.0;

  final TreeRow<T, K> row;
  final TreeTableTheme theme;
  final TreeTableStrings strings;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Widget toggle;
    if (row.isLoading) {
      toggle = const Center(
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    } else if (row.hasChildren) {
      toggle = IconButton(
        padding: EdgeInsets.zero,
        iconSize: 20,
        visualDensity: VisualDensity.compact,
        tooltip: row.isExpanded ? strings.collapse : strings.expand,
        onPressed: onToggle,
        icon: AnimatedRotation(
          // Points down when expanded, toward the reading direction otherwise.
          turns: row.isExpanded ? 0 : (rtl ? 0.25 : -0.25),
          duration: const Duration(milliseconds: 180),
          child: const Icon(Icons.keyboard_arrow_down),
        ),
      );
    } else {
      toggle = const SizedBox.shrink();
    }
    final indent = row.depth * theme.indentWidth!;
    return Row(
      children: [
        SizedBox(
          width: indent,
          height: double.infinity,
          child: _Guides(
            depth: row.depth,
            offset: 0,
            indent: theme.indentWidth!,
            color: theme.guideColor,
          ),
        ),
        SizedBox(width: toggleWidth, child: toggle),
        Expanded(child: child),
      ],
    );
  }
}

/// Vertical lines, one per ancestor level.
class _Guides extends StatelessWidget {
  const _Guides({
    required this.depth,
    required this.offset,
    required this.indent,
    required this.color,
  });

  final int depth;
  final double offset;
  final double indent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (color == null || depth == 0) return const SizedBox.shrink();
    return CustomPaint(
      painter: _GuidePainter(
        depth: depth,
        offset: offset,
        indent: indent,
        color: color!,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
    );
  }
}

class _GuidePainter extends CustomPainter {
  _GuidePainter({
    required this.depth,
    required this.offset,
    required this.indent,
    required this.color,
    required this.rtl,
  });

  final int depth;
  final double offset;
  final double indent;
  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var level = 0; level < depth; level++) {
      // Centered under the parent's expand button.
      final fromStart = offset + level * indent + _TreeCell.toggleWidth / 2;
      final x = rtl ? size.width - fromStart : fromStart;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.depth != depth ||
      old.offset != offset ||
      old.indent != indent ||
      old.color != color ||
      old.rtl != rtl;
}

class _MessageView extends StatelessWidget {
  const _MessageView({required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 8), action!],
          ],
        ),
      ),
    );
  }
}
