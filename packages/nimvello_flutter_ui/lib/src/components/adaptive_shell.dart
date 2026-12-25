import 'package:material_ui/material_ui.dart';

import 'nav_destination.dart';

/// The window-width class a [AdaptiveShell] lays out for.
enum ShellBreakpoint {
  /// Phones: bottom navigation.
  compact,

  /// Tablets and small windows: navigation rail.
  medium,

  /// Desktop and wide windows: navigation rail plus the secondary pane.
  expanded;

  /// Classifies [width] in logical pixels.
  static ShellBreakpoint forWidth(
    double width, {
    double medium = 600,
    double expanded = 840,
  }) {
    if (width >= expanded) return ShellBreakpoint.expanded;
    if (width >= medium) return ShellBreakpoint.medium;
    return ShellBreakpoint.compact;
  }
}

/// An app shell that swaps its navigation for the available width: a
/// a Material widget at the bottom when compact, a Material widget at the side
/// when medium or expanded.
///
/// The shell knows nothing about routes. The caller owns [selectedIndex],
/// maps each [ShellDestination] to its own router, and passes the
/// current page as [body]. Anything that should select a destination — a
/// tap, a deep link, a notification — does so by changing [selectedIndex].
///
/// **State survives resizing.** [body] keeps its `State` when the window
/// crosses a breakpoint and the navigation moves. [secondaryPane] is
/// unmounted below the expanded breakpoint, so its `State` is not preserved
/// there; hold any pane state (form, focus, scroll) in a parent the caller
/// owns.
///
/// **Slots.** [status] is a full-width strip under the app bar for
/// caller-supplied connectivity or sync state; the shell does not detect
/// either. [railLeading] and [railTrailing] hold things like an account
/// switcher. [secondaryPane] is shown only when expanded; at narrower widths
/// the caller decides where that content goes.
///
/// Keyboard: destinations are Tab stops, in order, before the body.
class AdaptiveShell extends StatefulWidget {
  /// The top-level destinations.
  final List<ShellDestination> destinations;

  /// Index of the selected destination.
  final int selectedIndex;

  /// Called with a destination's index when it is chosen.
  final ValueChanged<int> onDestinationSelected;

  /// The current page.
  final Widget body;

  /// Optional app bar.
  final PreferredSizeWidget? appBar;

  /// Active destination title shown in the compact app bar when [appBar] is
  /// an [AppBar]. Defaults to the selected destination label.
  final String? compactTitle;

  /// Contextual actions appended to the compact [AppBar] actions.
  final List<Widget>? compactActions;

  /// Hides the inner app bar title at desktop widths when the host window
  /// title bar already displays it.
  final bool nativeWindowTitleBar;

  /// Optional strip under the app bar, e.g. an offline banner.
  final Widget? status;

  /// Optional side pane, shown only at [ShellBreakpoint.expanded].
  final Widget? secondaryPane;

  /// Width of [secondaryPane].
  final double secondaryPaneWidth;

  /// Shown above the rail destinations.
  final Widget? railLeading;

  /// Pinned to the bottom of the rail.
  final Widget? railTrailing;

  /// Optional brand header shown at the top of the navigation rail (above
  /// [railLeading] if both are provided).
  final Widget? brandHeader;

  /// Optional status footer shown at the bottom of the navigation rail (below
  /// [railTrailing] if both are provided).
  final Widget? statusFooter;

  /// Optional floating action button.
  final Widget? floatingActionButton;
  final Widget? drawer;
  final Widget? endDrawer;
  final Color? backgroundColor;

  /// Background color of the navigation rail shown at medium and expanded
  /// widths. Defaults to `colorScheme.surfaceContainerLow`.
  final Color? railBackgroundColor;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final bool? resizeToAvoidBottomInset;
  final bool extendedRail;
  final NavigationRailLabelType? railLabelType;

  /// Width at which the rail replaces the bottom bar.
  final double mediumBreakpoint;

  /// Width at which [secondaryPane] appears.
  final double expandedBreakpoint;

  /// Creates an adaptive shell.
  AdaptiveShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.body,
    this.appBar,
    this.compactTitle,
    this.compactActions,
    this.nativeWindowTitleBar = false,
    this.status,
    this.secondaryPane,
    this.secondaryPaneWidth = 360,
    this.railLeading,
    this.railTrailing,
    this.brandHeader,
    this.statusFooter,
    this.floatingActionButton,
    this.drawer,
    this.endDrawer,
    this.backgroundColor,
    this.railBackgroundColor,
    this.floatingActionButtonLocation,
    this.resizeToAvoidBottomInset,
    this.extendedRail = false,
    this.railLabelType,
    this.mediumBreakpoint = 600,
    this.expandedBreakpoint = 840,
  }) : assert(
         destinations.isNotEmpty,
         'AdaptiveShell requires at least one destination.',
       ),
       assert(
         selectedIndex >= 0 && selectedIndex < destinations.length,
         'AdaptiveShell selectedIndex must identify a destination.',
       ),
       assert(
         mediumBreakpoint <= expandedBreakpoint,
         'mediumBreakpoint must not exceed expandedBreakpoint.',
       );

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  // Global keys move the subtrees, with their State, when the layout around
  // them changes at a breakpoint.
  final GlobalKey _bodyKey = GlobalKey(debugLabel: 'AdaptiveShell body');
  final GlobalKey _paneKey = GlobalKey(debugLabel: 'AdaptiveShell pane');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final breakpoint = ShellBreakpoint.forWidth(
          constraints.maxWidth,
          medium: widget.mediumBreakpoint,
          expanded: widget.expandedBreakpoint,
        );
        final compact = breakpoint == ShellBreakpoint.compact;
        final pane = widget.secondaryPane;
        final showPane = pane != null && breakpoint == ShellBreakpoint.expanded;
        final status = widget.status;

        Widget content = KeyedSubtree(key: _bodyKey, child: widget.body);
        if (showPane) {
          content = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: content),
              VerticalDivider(width: 1, color: scheme.outlineVariant),
              SizedBox(
                width: widget.secondaryPaneWidth,
                child: KeyedSubtree(key: _paneKey, child: pane),
              ),
            ],
          );
        }
        if (status != null) {
          content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              status,
              Expanded(child: content),
            ],
          );
        }
        final railEntries = <({int index, ShellDestination destination})>[
          for (var i = 0; i < widget.destinations.length; i++)
            if (!widget.destinations[i].compactOnly)
              (index: i, destination: widget.destinations[i]),
        ];
        final showRail = !compact && railEntries.length >= 2;
        final railSelectedPos = railEntries.indexWhere(
          (entry) => entry.index == widget.selectedIndex,
        );
        final railSelectedIndex = railSelectedPos >= 0 ? railSelectedPos : null;

        final effectiveRailLeading = _combineSlots(
          widget.brandHeader,
          widget.railLeading,
        );
        // The rail scrolls on short screens, where a flex child cannot lay
        // out. A flexed trailing slot stays outside the scrolled part.
        final railTrailing = widget.railTrailing;
        final flexedTrailing =
            railTrailing is Flexible || railTrailing is Spacer;
        final effectiveRailTrailing = _buildRailTrailing(
          railTrailing,
          widget.statusFooter,
          flexed: flexedTrailing,
        );
        final showBottomBar = compact && widget.destinations.length >= 2;
        final suppliedAppBar = widget.appBar;
        PreferredSizeWidget? appBar = suppliedAppBar;
        if (suppliedAppBar is AppBar) {
          if (compact) {
            appBar = _copyAppBar(
              suppliedAppBar,
              title: Text(
                widget.compactTitle ??
                    widget.destinations[widget.selectedIndex].label,
              ),
              actions: [...?suppliedAppBar.actions, ...?widget.compactActions],
            );
          } else if (breakpoint == ShellBreakpoint.expanded &&
              widget.nativeWindowTitleBar) {
            appBar = _copyAppBar(suppliedAppBar, title: null);
          }
        }

        if (showRail) {
          content = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NavigationRail(
                backgroundColor:
                    widget.railBackgroundColor ?? scheme.surfaceContainerLow,
                extended: widget.extendedRail,
                labelType:
                    widget.railLabelType ??
                    (widget.extendedRail
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all),
                destinations: railEntries
                    .map(
                      (entry) => NavigationRailDestination(
                        icon: Icon(entry.destination.icon),
                        selectedIcon: Icon(
                          entry.destination.selectedIcon ??
                              entry.destination.icon,
                        ),
                        label: Text(entry.destination.label),
                      ),
                    )
                    .toList(),
                selectedIndex: railSelectedIndex,
                onDestinationSelected: (railIndex) {
                  widget.onDestinationSelected(railEntries[railIndex].index);
                },
                leading: effectiveRailLeading,
                trailing: effectiveRailTrailing,
                trailingAtBottom: flexedTrailing || widget.statusFooter != null,
                scrollable: true,
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: scheme.outlineVariant,
              ),
              Expanded(child: content),
            ],
          );
        }

        return Scaffold(
          appBar: appBar,
          drawer: widget.drawer,
          endDrawer: widget.endDrawer,
          backgroundColor: widget.backgroundColor,
          floatingActionButtonLocation: widget.floatingActionButtonLocation,
          resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
          body: SafeArea(child: content),
          floatingActionButton: widget.floatingActionButton,
          bottomNavigationBar: showBottomBar
              ? NavigationBar(
                  destinations: widget.destinations
                      .map(
                        (d) => NavigationDestination(
                          icon: Icon(d.icon),
                          selectedIcon: Icon(d.selectedIcon ?? d.icon),
                          label: d.label,
                        ),
                      )
                      .toList(),
                  selectedIndex: widget.selectedIndex,
                  onDestinationSelected: widget.onDestinationSelected,
                )
              : null,
        );
      },
    );
  }

  AppBar _copyAppBar(AppBar source, {Widget? title, List<Widget>? actions}) =>
      AppBar(
        leading: source.leading,
        automaticallyImplyLeading: source.automaticallyImplyLeading,
        title: title,
        actions: actions ?? source.actions,
        flexibleSpace: source.flexibleSpace,
        bottom: source.bottom,
        elevation: source.elevation,
        scrolledUnderElevation: source.scrolledUnderElevation,
        shadowColor: source.shadowColor,
        surfaceTintColor: source.surfaceTintColor,
        shape: source.shape,
        backgroundColor: source.backgroundColor,
        foregroundColor: source.foregroundColor,
        iconTheme: source.iconTheme,
        actionsIconTheme: source.actionsIconTheme,
        primary: source.primary,
        centerTitle: source.centerTitle,
        excludeHeaderSemantics: source.excludeHeaderSemantics,
        titleSpacing: source.titleSpacing,
        toolbarOpacity: source.toolbarOpacity,
        bottomOpacity: source.bottomOpacity,
        toolbarHeight: source.toolbarHeight,
        leadingWidth: source.leadingWidth,
        toolbarTextStyle: source.toolbarTextStyle,
        titleTextStyle: source.titleTextStyle,
        systemOverlayStyle: source.systemOverlayStyle,
        forceMaterialTransparency: source.forceMaterialTransparency,
      );

  Widget? _combineSlots(Widget? first, Widget? second) {
    if (first == null) return second;
    if (second == null) return first;
    return Column(mainAxisSize: MainAxisSize.min, children: [first, second]);
  }

  Widget? _buildRailTrailing(
    Widget? railTrailing,
    Widget? statusFooter, {
    required bool flexed,
  }) {
    if (railTrailing == null && statusFooter == null) return null;
    if (statusFooter == null) return railTrailing;
    final column = Column(
      mainAxisSize: flexed ? MainAxisSize.max : MainAxisSize.min,
      children: [?railTrailing, statusFooter],
    );
    return flexed ? Expanded(child: column) : column;
  }
}
