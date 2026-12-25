import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../tokens/tokens.dart';
import 'skeleton.dart';

/// Which column a [ResponsiveDataTable] is sorted by, and in which direction.
///
/// The table never sorts rows itself. It shows this state in the header and
/// reports the state the user asked for through
/// [ResponsiveDataTable.onSortChanged]; the caller sorts (or re-queries) and
/// passes the new rows and the new state back in.
@immutable
class TableSortState {
  /// The [ResponsiveDataColumn.id] of the sorted column.
  final String columnId;

  /// Whether the sort is ascending.
  final bool ascending;

  /// Creates a sort state.
  const TableSortState(this.columnId, {this.ascending = true});

  @override
  bool operator ==(Object other) =>
      other is TableSortState &&
      other.columnId == columnId &&
      other.ascending == ascending;

  @override
  int get hashCode => Object.hash(columnId, ascending);

  @override
  String toString() =>
      'TableSortState($columnId, ${ascending ? 'ascending' : 'descending'})';
}

/// One column of a [ResponsiveDataTable].
@immutable
class ResponsiveDataColumn<T> {
  /// Stable identifier, reported back in [TableSortState.columnId].
  final String id;

  /// Header text. Also labels the value in the compact (stacked) layout and
  /// in screen-reader announcements.
  final String label;

  /// Builds the cell for [row].
  final Widget Function(T row) cell;

  /// Whether the header offers sorting. Requires
  /// [ResponsiveDataTable.onSortChanged].
  final bool sortable;

  /// Right-aligns the header and cell, for numbers.
  final bool numeric;

  /// Relative width in the wide layout.
  final int flex;

  /// Creates a column definition.
  const ResponsiveDataColumn({
    required this.id,
    required this.label,
    required this.cell,
    this.sortable = false,
    this.numeric = false,
    this.flex = 1,
  }) : assert(flex > 0, 'ResponsiveDataColumn.flex must be positive.');
}

/// The built-in text of a [ResponsiveDataTable]. Override it to localize.
@immutable
class ResponsiveDataTableLabels {
  /// Announced while the first rows load.
  final String loading;

  /// Shown when there are no rows and no `empty` widget.
  final String noResults;

  /// Labels the select-all checkbox.
  final String selectAllRows;

  /// Labels a row checkbox, given the row's description.
  final String Function(String row) selectRow;

  /// Describes a row without a `rowLabel`, given its position from 1.
  final String Function(int number) rowNumber;

  /// Tooltip of the sort menu in the compact layout.
  final String sort;

  /// Announced after a sortable header that is not the current sort.
  final String notSorted;

  /// Announced after the header sorted ascending.
  final String sortedAscending;

  /// Announced after the header sorted descending.
  final String sortedDescending;

  /// Suffix of the ascending column in the compact sort menu.
  final String ascending;

  /// Suffix of the descending column in the compact sort menu.
  final String descending;

  /// Creates a set of labels. Unset ones are in English.
  const ResponsiveDataTableLabels({
    this.loading = 'Loading',
    this.noResults = 'No results',
    this.selectAllRows = 'Select all rows',
    this.selectRow = _selectRow,
    this.rowNumber = _rowNumber,
    this.sort = 'Sort',
    this.notSorted = 'not sorted',
    this.sortedAscending = 'sorted ascending',
    this.sortedDescending = 'sorted descending',
    this.ascending = 'ascending',
    this.descending = 'descending',
  });

  static String _selectRow(String row) => 'Select $row';

  static String _rowNumber(int number) => 'row $number';
}

/// A responsive, controlled data table for CRUD and admin screens.
///
/// Presentational only: it does not fetch, sort, filter, or page. The caller
/// owns [rows], [selected], and [sort], and gets told what the user asked
/// for through [onSelectionChanged], [onSortChanged], and [onRowTap].
///
/// **Layouts.** At or above [compactBreakpoint] the table renders a header
/// and one row per item; if the columns need more than the available width
/// (see [minColumnWidth]) the table scrolls horizontally instead of
/// squeezing. Below the breakpoint each row becomes a stacked card with
/// every value labelled, so nothing is clipped on a phone.
///
/// **States.** [error] replaces the body. [loading] with no rows shows
/// skeleton rows; [loading] with rows keeps them visible under a progress
/// bar, so a refresh does not blank the screen. No rows and not loading
/// shows [empty].
///
/// **Keyboard.** Each row is one focus stop. Up/Down move between rows,
/// Enter activates [onRowTap], and Space toggles selection. Sort headers and
/// the select-all checkbox are reachable with Tab.
///
/// **Selection** is by row equality: [selected] should contain the same
/// objects (or `==`-equal ones) that are in [rows]. It may also contain rows
/// that are not on the current page; those are preserved.
///
/// The table lays out every row it is given, so pass one page of rows and
/// put paging controls in [footer] (see a footer).
class ResponsiveDataTable<T> extends StatefulWidget {
  /// The rows to show, already sorted and paged by the caller.
  final List<T> rows;

  /// Column definitions, in display order.
  final List<ResponsiveDataColumn<T>> columns;

  /// The currently selected rows.
  final Set<T> selected;

  /// Called with the new selection. When null, the table is not selectable.
  final ValueChanged<Set<T>>? onSelectionChanged;

  /// Whether more than one row can be selected. When false, selecting a row
  /// replaces the selection and no select-all checkbox is shown.
  final bool multiSelect;

  /// The current sort, shown in the header.
  final TableSortState? sort;

  /// Called with the sort the user asked for.
  final ValueChanged<TableSortState>? onSortChanged;

  /// Called when a row is tapped or activated with Enter.
  final ValueChanged<T>? onRowTap;

  /// Builds trailing per-row actions, such as an overflow menu.
  final Widget Function(T row)? rowActions;

  /// Describes a row for screen readers, e.g. `(u) => u.name`. Used in
  /// "Select …" labels.
  final String Function(T row)? rowLabel;

  /// Whether data is being loaded or refreshed.
  final bool loading;

  /// Shown instead of rows when loading failed. Typically a `InlineAlert`
  /// or a `EmptyState` with a retry action.
  final Widget? error;

  /// Shown when there are no rows and the table is not loading.
  final Widget? empty;

  /// Shown under the rows. The pagination slot.
  final Widget? footer;

  /// Width below which the stacked card layout is used.
  final double compactBreakpoint;

  /// Minimum width given to each column (times its flex) before the wide
  /// layout scrolls horizontally.
  final double minColumnWidth;

  /// How many skeleton rows to show while loading with no rows.
  final int skeletonRows;

  /// Built-in text, such as screen-reader labels.
  final ResponsiveDataTableLabels labels;

  /// Creates a data table.
  const ResponsiveDataTable({
    super.key,
    required this.rows,
    required this.columns,
    this.selected = const {},
    this.onSelectionChanged,
    this.multiSelect = true,
    this.sort,
    this.onSortChanged,
    this.onRowTap,
    this.rowActions,
    this.rowLabel,
    this.loading = false,
    this.error,
    this.empty,
    this.footer,
    this.compactBreakpoint = 600,
    this.minColumnWidth = 120,
    this.skeletonRows = 3,
    this.labels = const ResponsiveDataTableLabels(),
  });

  @override
  State<ResponsiveDataTable<T>> createState() => _ResponsiveDataTableState<T>();
}

class _MoveRowIntent extends Intent {
  const _MoveRowIntent(this.delta);
  final int delta;
}

class _ToggleRowIntent extends Intent {
  const _ToggleRowIntent();
}

class _ResponsiveDataTableState<T> extends State<ResponsiveDataTable<T>> {
  final List<FocusNode> _rowNodes = [];
  int? _focusedRow;

  bool get _selectable => widget.onSelectionChanged != null;

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(covariant ResponsiveDataTable<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNodes();
  }

  void _syncNodes() {
    while (_rowNodes.length < widget.rows.length) {
      _rowNodes.add(FocusNode(debugLabel: 'ResponsiveDataTable row'));
    }
    while (_rowNodes.length > widget.rows.length) {
      _rowNodes.removeLast().dispose();
    }
  }

  @override
  void dispose() {
    for (final node in _rowNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _toggle(T row) {
    final onChanged = widget.onSelectionChanged;
    if (onChanged == null) return;
    final isSelected = widget.selected.contains(row);
    if (!widget.multiSelect) {
      onChanged(isSelected ? <T>{} : <T>{row});
      return;
    }
    final next = Set<T>.of(widget.selected);
    isSelected ? next.remove(row) : next.add(row);
    onChanged(next);
  }

  void _toggleAll() {
    final onChanged = widget.onSelectionChanged;
    if (onChanged == null) return;
    final next = Set<T>.of(widget.selected);
    final allSelected = widget.rows.every(widget.selected.contains);
    allSelected ? next.removeAll(widget.rows) : next.addAll(widget.rows);
    onChanged(next);
  }

  void _requestSort(ResponsiveDataColumn<T> column) {
    final current = widget.sort;
    final ascending = current?.columnId == column.id
        ? !current!.ascending
        : true;
    widget.onSortChanged?.call(TableSortState(column.id, ascending: ascending));
  }

  void _moveFocus(int from, int delta) {
    final target = from + delta;
    if (target < 0 || target >= _rowNodes.length) return;
    _rowNodes[target].requestFocus();
  }

  String _describe(T row, int index) =>
      widget.rowLabel?.call(row) ?? widget.labels.rowNumber(index + 1);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < widget.compactBreakpoint;
        final body = _buildBody(context, constraints, compact);
        final footer = widget.footer;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Reserve the bar's height so a refresh does not shift rows.
            SizedBox(
              height: 2,
              child: widget.loading && widget.rows.isNotEmpty
                  ? const LinearProgressIndicator(minHeight: 2)
                  : null,
            ),
            body,
            ?footer,
          ],
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    BoxConstraints constraints,
    bool compact,
  ) {
    final tokens = DesignTokens.of(context);
    final error = widget.error;
    if (error != null) {
      return Padding(padding: EdgeInsets.all(tokens.spacingMd), child: error);
    }
    if (widget.rows.isEmpty) {
      if (widget.loading) {
        return Semantics(
          label: widget.labels.loading,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.skeletonRows; i++)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spacingMd,
                    vertical: tokens.spacingSm,
                  ),
                  child: const Skeleton(height: 20),
                ),
            ],
          ),
        );
      }
      final empty = widget.empty;
      return Padding(
        padding: EdgeInsets.all(tokens.spacingLg),
        child:
            empty ??
            Text(
              widget.labels.noResults,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
      );
    }
    return compact ? _buildCards(context) : _buildWide(context, constraints);
  }

  // --- Wide layout ---------------------------------------------------------

  Widget _buildWide(BuildContext context, BoxConstraints constraints) {
    final scheme = Theme.of(context).colorScheme;
    final totalFlex = widget.columns.fold<int>(0, (sum, c) => sum + c.flex);
    final needed =
        totalFlex * widget.minColumnWidth +
        (_selectable ? 56 : 0) +
        (widget.rowActions != null ? 56 : 0);
    final available = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : needed;

    final table = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(context),
        Divider(height: 1, color: scheme.outlineVariant),
        for (var i = 0; i < widget.rows.length; i++) ...[
          _buildRow(context, i, compact: false),
          if (i < widget.rows.length - 1)
            Divider(height: 1, color: scheme.outlineVariant),
        ],
      ],
    );

    if (needed <= available) return table;
    return Scrollbar(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(width: needed, child: table),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: scheme.onSurfaceVariant);
    final allSelected =
        widget.rows.isNotEmpty && widget.rows.every(widget.selected.contains);
    final someSelected = widget.rows.any(widget.selected.contains);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          if (_selectable)
            SizedBox(
              width: 56,
              child: widget.multiSelect
                  ? Checkbox(
                      value: allSelected ? true : (someSelected ? null : false),
                      tristate: true,
                      onChanged: (_) => _toggleAll(),
                      semanticLabel: widget.labels.selectAllRows,
                    )
                  : null,
            ),
          for (final column in widget.columns)
            Expanded(
              flex: column.flex,
              child: _buildHeaderCell(context, column, style),
            ),
          if (widget.rowActions != null) const SizedBox(width: 56),
        ],
      ),
    );
  }

  Widget _buildHeaderCell(
    BuildContext context,
    ResponsiveDataColumn<T> column,
    TextStyle? style,
  ) {
    final tokens = DesignTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final sorted = widget.sort?.columnId == column.id;
    final canSort = column.sortable && widget.onSortChanged != null;
    final alignment = column.numeric
        ? MainAxisAlignment.end
        : MainAxisAlignment.start;

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spacingSm,
        vertical: tokens.spacingSm,
      ),
      child: Row(
        mainAxisAlignment: alignment,
        children: [
          Flexible(
            child: Text(
              column.label,
              style: style?.copyWith(color: sorted ? scheme.primary : null),
              softWrap: true,
            ),
          ),
          if (canSort) ...[
            SizedBox(width: tokens.spacingXs),
            Icon(
              sorted
                  ? (widget.sort!.ascending
                        ? Icons.arrow_upward
                        : Icons.arrow_downward)
                  : Icons.unfold_more,
              size: 16,
              color: sorted ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    if (!canSort) {
      return Semantics(header: true, child: content);
    }
    final direction = sorted
        ? (widget.sort!.ascending
              ? widget.labels.sortedAscending
              : widget.labels.sortedDescending)
        : widget.labels.notSorted;
    return Semantics(
      container: true,
      header: true,
      button: true,
      label: '${column.label}, $direction',
      onTap: () => _requestSort(column),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _requestSort(column),
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        child: content,
      ),
    );
  }

  // --- Rows (both layouts) -------------------------------------------------

  Widget _buildRow(BuildContext context, int index, {required bool compact}) {
    final tokens = DesignTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final row = widget.rows[index];
    final isSelected = widget.selected.contains(row);
    final focused = _focusedRow == index;
    final onRowTap = widget.onRowTap;
    final VoidCallback? onTap = onRowTap != null
        ? () => onRowTap(row)
        : (_selectable ? () => _toggle(row) : null);

    final checkbox = _selectable
        ? ExcludeFocus(
            child: Checkbox(
              value: isSelected,
              onChanged: (_) => _toggle(row),
              semanticLabel: widget.labels.selectRow(_describe(row, index)),
            ),
          )
        : null;
    final actions = widget.rowActions?.call(row);

    final Widget content = compact
        ? _buildCardContent(context, row, checkbox, actions)
        : ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                if (checkbox != null) SizedBox(width: 56, child: checkbox),
                for (final column in widget.columns)
                  Expanded(
                    flex: column.flex,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: tokens.spacingSm,
                        vertical: tokens.spacingSm,
                      ),
                      child: Align(
                        alignment: column.numeric
                            ? AlignmentDirectional.centerEnd
                            : AlignmentDirectional.centerStart,
                        child: column.cell(row),
                      ),
                    ),
                  ),
                if (widget.rowActions != null)
                  SizedBox(width: 56, child: Center(child: actions)),
              ],
            ),
          );

    final radius = BorderRadius.circular(
      compact ? tokens.radiusMd : tokens.radiusSm,
    );
    final decorated = DecoratedBox(
      // Painted above the row so the focus ring is never hidden by a cell.
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: focused ? scheme.primary : Colors.transparent,
          width: 2,
        ),
      ),
      child: Material(
        color: isSelected
            ? scheme.primaryContainer.withValues(alpha: 0.4)
            : (compact ? scheme.surfaceContainerLow : Colors.transparent),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          focusNode: _rowNodes[index],
          onTap: onTap,
          onFocusChange: (hasFocus) {
            if (hasFocus) {
              setState(() => _focusedRow = index);
            } else if (_focusedRow == index) {
              setState(() => _focusedRow = null);
            }
          },
          child: content,
        ),
      ),
    );

    return Semantics(
      container: true,
      selected: _selectable ? isSelected : null,
      child: Shortcuts(
        shortcuts: <ShortcutActivator, Intent>{
          const SingleActivator(LogicalKeyboardKey.arrowDown):
              const _MoveRowIntent(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp):
              const _MoveRowIntent(-1),
          if (_selectable)
            const SingleActivator(LogicalKeyboardKey.space):
                const _ToggleRowIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            _MoveRowIntent: CallbackAction<_MoveRowIntent>(
              onInvoke: (intent) => _moveFocus(index, intent.delta),
            ),
            _ToggleRowIntent: CallbackAction<_ToggleRowIntent>(
              onInvoke: (_) => _toggle(row),
            ),
          },
          child: decorated,
        ),
      ),
    );
  }

  // --- Compact layout ------------------------------------------------------

  Widget _buildCards(BuildContext context) {
    final tokens = DesignTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final List<ResponsiveDataColumn<T>> sortable = widget.onSortChanged == null
        ? []
        : widget.columns.where((c) => c.sortable).toList();
    final showToolbar =
        sortable.isNotEmpty || (_selectable && widget.multiSelect);
    final allSelected = widget.rows.every(widget.selected.contains);
    final someSelected = widget.rows.any(widget.selected.contains);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showToolbar)
          Row(
            children: [
              if (_selectable && widget.multiSelect)
                Checkbox(
                  value: allSelected ? true : (someSelected ? null : false),
                  tristate: true,
                  onChanged: (_) => _toggleAll(),
                  semanticLabel: widget.labels.selectAllRows,
                ),
              const Spacer(),
              if (sortable.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: widget.labels.sort,
                  icon: Icon(Icons.sort, color: scheme.onSurfaceVariant),
                  onSelected: (id) =>
                      _requestSort(sortable.firstWhere((c) => c.id == id)),
                  itemBuilder: (context) => [
                    for (final column in sortable)
                      CheckedPopupMenuItem<String>(
                        value: column.id,
                        checked: widget.sort?.columnId == column.id,
                        child: Text(
                          widget.sort?.columnId == column.id
                              ? '${column.label} '
                                    '(${widget.sort!.ascending ? widget.labels.ascending : widget.labels.descending})'
                              : column.label,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        for (var i = 0; i < widget.rows.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: tokens.spacingSm),
            child: _buildRow(context, i, compact: true),
          ),
      ],
    );
  }

  Widget _buildCardContent(
    BuildContext context,
    T row,
    Widget? checkbox,
    Widget? actions,
  ) {
    final tokens = DesignTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: scheme.onSurfaceVariant);

    return Padding(
      padding: EdgeInsets.all(tokens.spacingSm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?checkbox,
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacingSm,
                vertical: tokens.spacingXs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < widget.columns.length; i++) ...[
                    if (i > 0) SizedBox(height: tokens.spacingSm),
                    Text(widget.columns[i].label, style: labelStyle),
                    SizedBox(height: tokens.spacingXs / 2),
                    widget.columns[i].cell(row),
                  ],
                ],
              ),
            ),
          ),
          ?actions,
        ],
      ),
    );
  }
}
