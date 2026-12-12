import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Visual settings for [TreeTable], registered as a [ThemeExtension].
///
/// ```dart
/// MaterialApp(
///   theme: ThemeData(
///     extensions: const [TreeTableTheme(rowHeight: 44, indentWidth: 20)],
///   ),
/// );
/// ```
///
/// Every null field falls back to a value derived from the ambient
/// [ColorScheme] and [TextTheme].
@immutable
class TreeTableTheme extends ThemeExtension<TreeTableTheme> {
  /// Creates a tree table theme.
  const TreeTableTheme({
    this.borderColor,
    this.borderRadius,
    this.headerBackgroundColor,
    this.headerTextStyle,
    this.cellTextStyle,
    this.placeholderTextStyle,
    this.headerHeight,
    this.rowHeight,
    this.cellPadding,
    this.indentWidth,
    this.hoverColor,
    this.selectedRowColor,
    this.highlightColor,
    this.levelTint,
    this.guideColor,
  });

  /// Outer border and row divider color.
  final Color? borderColor;

  /// Outer corner radius.
  final double? borderRadius;

  /// Header row background.
  final Color? headerBackgroundColor;

  /// Header cell text.
  final TextStyle? headerTextStyle;

  /// Default text style for cells.
  final TextStyle? cellTextStyle;

  /// Text of loading, error and empty placeholder rows.
  final TextStyle? placeholderTextStyle;

  /// Height of the header row.
  final double? headerHeight;

  /// Height of every row. Rows have a fixed height so the list can jump to
  /// any row without building the ones before it.
  final double? rowHeight;

  /// Padding inside each cell.
  final EdgeInsetsGeometry? cellPadding;

  /// Indentation per level in the tree column.
  final double? indentWidth;

  /// Row color under the pointer, when rows are tappable.
  final Color? hoverColor;

  /// Background of selected rows.
  final Color? selectedRowColor;

  /// Background of the row highlighted by `TreeTableController.reveal`.
  final Color? highlightColor;

  /// Background added once per level, so deeper rows look nested.
  /// Null disables it.
  final Color? levelTint;

  /// Color of the vertical guide lines that connect a node to its children.
  /// Null disables them.
  final Color? guideColor;

  /// The theme registered on [context], with every null field resolved.
  static TreeTableTheme of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final defaults = TreeTableTheme(
      borderColor: scheme.outlineVariant,
      borderRadius: 12,
      headerBackgroundColor: scheme.surfaceContainerLow,
      headerTextStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      cellTextStyle: text.bodyMedium,
      placeholderTextStyle:
          text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      headerHeight: 48,
      rowHeight: 48,
      cellPadding: const EdgeInsets.symmetric(horizontal: 12),
      indentWidth: 24,
      hoverColor: scheme.primary.withValues(alpha: 0.04),
      selectedRowColor: scheme.primary.withValues(alpha: 0.08),
      highlightColor: scheme.tertiaryContainer.withValues(alpha: 0.6),
      guideColor: scheme.outlineVariant,
    );
    final custom = theme.extension<TreeTableTheme>();
    return custom == null ? defaults : defaults._merge(custom);
  }

  TreeTableTheme _merge(TreeTableTheme o) => TreeTableTheme(
        borderColor: o.borderColor ?? borderColor,
        borderRadius: o.borderRadius ?? borderRadius,
        headerBackgroundColor: o.headerBackgroundColor ?? headerBackgroundColor,
        headerTextStyle:
            headerTextStyle?.merge(o.headerTextStyle) ?? o.headerTextStyle,
        cellTextStyle: cellTextStyle?.merge(o.cellTextStyle) ?? o.cellTextStyle,
        placeholderTextStyle:
            placeholderTextStyle?.merge(o.placeholderTextStyle) ??
                o.placeholderTextStyle,
        headerHeight: o.headerHeight ?? headerHeight,
        rowHeight: o.rowHeight ?? rowHeight,
        cellPadding: o.cellPadding ?? cellPadding,
        indentWidth: o.indentWidth ?? indentWidth,
        hoverColor: o.hoverColor ?? hoverColor,
        selectedRowColor: o.selectedRowColor ?? selectedRowColor,
        highlightColor: o.highlightColor ?? highlightColor,
        levelTint: o.levelTint ?? levelTint,
        guideColor: o.guideColor ?? guideColor,
      );

  @override
  TreeTableTheme copyWith({
    Color? borderColor,
    double? borderRadius,
    Color? headerBackgroundColor,
    TextStyle? headerTextStyle,
    TextStyle? cellTextStyle,
    TextStyle? placeholderTextStyle,
    double? headerHeight,
    double? rowHeight,
    EdgeInsetsGeometry? cellPadding,
    double? indentWidth,
    Color? hoverColor,
    Color? selectedRowColor,
    Color? highlightColor,
    Color? levelTint,
    Color? guideColor,
  }) {
    return TreeTableTheme(
      borderColor: borderColor ?? this.borderColor,
      borderRadius: borderRadius ?? this.borderRadius,
      headerBackgroundColor:
          headerBackgroundColor ?? this.headerBackgroundColor,
      headerTextStyle: headerTextStyle ?? this.headerTextStyle,
      cellTextStyle: cellTextStyle ?? this.cellTextStyle,
      placeholderTextStyle: placeholderTextStyle ?? this.placeholderTextStyle,
      headerHeight: headerHeight ?? this.headerHeight,
      rowHeight: rowHeight ?? this.rowHeight,
      cellPadding: cellPadding ?? this.cellPadding,
      indentWidth: indentWidth ?? this.indentWidth,
      hoverColor: hoverColor ?? this.hoverColor,
      selectedRowColor: selectedRowColor ?? this.selectedRowColor,
      highlightColor: highlightColor ?? this.highlightColor,
      levelTint: levelTint ?? this.levelTint,
      guideColor: guideColor ?? this.guideColor,
    );
  }

  @override
  TreeTableTheme lerp(TreeTableTheme? other, double t) {
    if (other == null) return this;
    return TreeTableTheme(
      borderColor: Color.lerp(borderColor, other.borderColor, t),
      borderRadius: lerpDouble(borderRadius, other.borderRadius, t),
      headerBackgroundColor:
          Color.lerp(headerBackgroundColor, other.headerBackgroundColor, t),
      headerTextStyle:
          TextStyle.lerp(headerTextStyle, other.headerTextStyle, t),
      cellTextStyle: TextStyle.lerp(cellTextStyle, other.cellTextStyle, t),
      placeholderTextStyle:
          TextStyle.lerp(placeholderTextStyle, other.placeholderTextStyle, t),
      headerHeight: lerpDouble(headerHeight, other.headerHeight, t),
      rowHeight: lerpDouble(rowHeight, other.rowHeight, t),
      cellPadding: EdgeInsetsGeometry.lerp(cellPadding, other.cellPadding, t),
      indentWidth: lerpDouble(indentWidth, other.indentWidth, t),
      hoverColor: Color.lerp(hoverColor, other.hoverColor, t),
      selectedRowColor: Color.lerp(selectedRowColor, other.selectedRowColor, t),
      highlightColor: Color.lerp(highlightColor, other.highlightColor, t),
      levelTint: Color.lerp(levelTint, other.levelTint, t),
      guideColor: Color.lerp(guideColor, other.guideColor, t),
    );
  }
}
