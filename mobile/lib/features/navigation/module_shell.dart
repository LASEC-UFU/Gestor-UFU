import 'package:flutter/material.dart';

class ModuleScrollScope extends InheritedWidget {
  const ModuleScrollScope({
    super.key,
    required this.onScroll,
    this.headerShown = true,
    required super.child,
  });
  final ValueChanged<double> onScroll;
  final bool headerShown;
  static ModuleScrollScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ModuleScrollScope>();
  @override
  bool updateShouldNotify(ModuleScrollScope oldWidget) =>
      onScroll != oldWidget.onScroll || headerShown != oldWidget.headerShown;
}

/// Drawer navigation leaves the module's bottom edge free. Header changes only
/// after a meaningful user scroll, never once per pixel or horizontal movement.
class ModuleShell extends StatefulWidget {
  const ModuleShell({
    super.key,
    required this.header,
    required this.body,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.pageKey,
    this.backgroundColor,
    this.computerName,
    this.drawerActions = const [],
  });
  final PreferredSizeWidget header;
  final Widget body;
  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final String pageKey;
  final Color? backgroundColor;
  final String? computerName;
  final List<Widget> drawerActions;
  @override
  State<ModuleShell> createState() => _ModuleShellState();
}

class _ModuleShellState extends State<ModuleShell>
    with SingleTickerProviderStateMixin {
  final _scaffold = GlobalKey<ScaffoldState>();
  late final _header = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  bool _shown = true;
  double _distance = 0;
  int _direction = 0;
  @override
  void dispose() {
    _header.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ModuleShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageKey != widget.pageKey) {
      _distance = 0;
      _direction = 0;
      _show(true);
    }
  }

  void _show(bool value) {
    if (value == _shown) return;
    setState(() => _shown = value);
    if (MediaQuery.disableAnimationsOf(context)) {
      _header.value = value ? 1 : 0;
    } else if (value) {
      _header.forward();
    } else {
      _header.reverse();
    }
  }

  void _scroll(double delta) {
    if (delta == 0 || MediaQuery.viewInsetsOf(context).bottom > 0) return;
    final direction = delta.sign.toInt();
    if (_direction != direction) {
      _direction = direction;
      _distance = 0;
    }
    _distance += delta.abs();
    if (_distance >= 24) {
      _show(delta < 0);
      _distance = 0;
    }
  }

  bool _notification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      if (notification.metrics.pixels <=
          notification.metrics.minScrollExtent + 1) {
        _show(true);
      } else {
        _scroll(notification.scrollDelta ?? 0);
      }
    }
    return false;
  }

  void _menu() {
    _show(true);
    _scaffold.currentState?.openDrawer();
  }

  @override
  Widget build(BuildContext context) => ModuleScrollScope(
    onScroll: _scroll,
    headerShown: _shown,
    child: Scaffold(
      key: _scaffold,
      backgroundColor: widget.backgroundColor,
      drawer: NavigationDrawer(
        selectedIndex: widget.selectedIndex,
        onDestinationSelected: (index) {
          _scaffold.currentState?.closeDrawer();
          _show(true);
          widget.onDestinationSelected(index);
        },
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 12, 20),
            child: Row(
              children: [
                const Icon(Icons.school_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Gestor UFU',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (widget.computerName != null)
                        Text(
                          widget.computerName!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Fechar menu',
                  onPressed: () => _scaffold.currentState?.closeDrawer(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          for (final destination in widget.destinations)
            NavigationDrawerDestination(
              icon: destination.icon,
              selectedIcon: destination.selectedIcon,
              label: Text(destination.label),
            ),
          if (widget.drawerActions.isNotEmpty)
            const Padding(padding: EdgeInsets.all(12), child: Divider()),
          ...widget.drawerActions,
          const SizedBox(height: 20),
        ],
      ),
      body: SafeArea(
        child: NotificationListener<ScrollNotification>(
          onNotification: _notification,
          child: Stack(
            children: [
              Column(
                children: [
                  ClipRect(
                    child: SizeTransition(
                      sizeFactor: CurvedAnimation(
                        parent: _header,
                        curve: Curves.easeOutCubic,
                      ),
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        height: widget.header.preferredSize.height,
                        child: widget.header,
                      ),
                    ),
                  ),
                  Expanded(child: widget.body),
                ],
              ),
              if (!_shown)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Material(
                    elevation: 1,
                    color: Theme.of(context).colorScheme.surface,
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Mostrar navegação',
                      onPressed: _menu,
                      icon: const Icon(Icons.menu_rounded),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
