## 0.1.1

* Docs: link to the sibling package paged_admin_table and its article.

## 0.1.0

* First release.
* `TreeTableController`: headless `ChangeNotifier` with lazy loading per
  branch, per-node loading and error state, retry, refresh that restores
  expanded branches, `reloadChildren`, `reveal` by path, multiple and
  single selection with tri-state cascade, optimistic `updateItem`,
  `insert`, `remove` and `reorder` with rollback, and protection against
  stale responses.
* `TreeTable`: virtualized multi-column rows, pinned header, flex columns,
  horizontal scrolling, loading/error/empty placeholder rows, drag-and-drop
  reorder among siblings, guide lines and RTL support.
* `TreeTableTheme` `ThemeExtension`.
* Built-in English, Persian and Arabic strings.
