import 'package:flutter/widgets.dart';

/// User-facing texts of [TreeTable].
///
/// English, Persian and Arabic are built in. Pass your own instance, or use
/// [TreeTableStrings.of] to pick one from the ambient [Locale].
@immutable
class TreeTableStrings {
  /// Creates a set of strings.
  const TreeTableStrings({
    required this.noData,
    required this.noChildren,
    required this.loadFailed,
    required this.loadChildrenFailed,
    required this.retry,
    required this.expand,
    required this.collapse,
    required this.reorder,
    required this.select,
  });

  /// English.
  static const en = TreeTableStrings(
    noData: 'No data to display',
    noChildren: 'No items',
    loadFailed: 'Could not load data',
    loadChildrenFailed: 'Could not load items',
    retry: 'Retry',
    expand: 'Expand',
    collapse: 'Collapse',
    reorder: 'Drag to reorder',
    select: 'Select',
  );

  /// Persian.
  static const fa = TreeTableStrings(
    noData: 'داده‌ای برای نمایش وجود ندارد',
    noChildren: 'زیرمجموعه‌ای وجود ندارد',
    loadFailed: 'بارگذاری اطلاعات انجام نشد',
    loadChildrenFailed: 'بارگذاری زیرمجموعه‌ها انجام نشد',
    retry: 'تلاش دوباره',
    expand: 'باز کردن',
    collapse: 'بستن',
    reorder: 'برای جابه‌جایی بکشید',
    select: 'انتخاب',
  );

  /// Arabic.
  static const ar = TreeTableStrings(
    noData: 'لا توجد بيانات لعرضها',
    noChildren: 'لا توجد عناصر',
    loadFailed: 'تعذر تحميل البيانات',
    loadChildrenFailed: 'تعذر تحميل العناصر',
    retry: 'إعادة المحاولة',
    expand: 'توسيع',
    collapse: 'طي',
    reorder: 'اسحب لإعادة الترتيب',
    select: 'تحديد',
  );

  /// Picks built-in strings for the ambient locale, falling back to English.
  static TreeTableStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    return switch (locale?.languageCode) {
      'fa' => fa,
      'ar' => ar,
      _ => en,
    };
  }

  /// Shown when there are no roots.
  final String noData;

  /// Shown under an expanded node that has no children.
  final String noChildren;

  /// Shown when the roots failed to load.
  final String loadFailed;

  /// Shown under a node whose children failed to load.
  final String loadChildrenFailed;

  /// Retry button.
  final String retry;

  /// Expand button tooltip.
  final String expand;

  /// Collapse button tooltip.
  final String collapse;

  /// Drag handle tooltip.
  final String reorder;

  /// Selection checkbox label.
  final String select;
}
