import 'package:flutter/material.dart';
import '../../domain/entities/user_account.dart';
import '../../navigation/navigation_items.dart';
import 'breakpoints.dart';

/// Material 3 adaptive navigation shell:
/// - compact (<600dp): bottom NavigationBar + overflow menu
/// - medium (600–1024dp): NavigationRail
/// - expanded (>=1024dp): persistent NavigationDrawer (280dp)
class AdaptiveScaffold extends StatelessWidget {
  const AdaptiveScaffold({
    super.key,
    required this.currentPath,
    required this.title,
    required this.items,
    required this.user,
    required this.onNavigate,
    required this.onSignOut,
    required this.onToggleTheme,
    required this.isOnline,
    required this.isDark,
    required this.child,
  });

  final String currentPath;
  final String title;
  final List<NavItem> items;
  final UserAccount user;
  final ValueChanged<String> onNavigate;
  final VoidCallback onSignOut;
  final VoidCallback onToggleTheme;
  final bool isOnline;
  final bool isDark;
  final Widget child;

  int get _selectedIndex {
    final i = items.indexWhere((item) => item.path == currentPath);
    return i < 0 ? 0 : i;
  }

  List<Widget> _appBarActions(BuildContext context) {
    return [
      _ConnectivityBadge(isOnline: isOnline),
      IconButton(
        tooltip: isDark ? 'Light mode' : 'Dark mode',
        icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
        onPressed: onToggleTheme,
      ),
      if (context.isCompact && items.length > 4)
        PopupMenuButton<NavItem>(
          tooltip: 'More destinations',
          icon: const Icon(Icons.more_vert),
          onSelected: (item) => onNavigate(item.path),
          itemBuilder: (_) => items
              .skip(4)
              .map((item) => PopupMenuItem<NavItem>(
                    value: item,
                    child: Row(children: [
                      Icon(item.icon, size: 20),
                      const SizedBox(width: 12),
                      Text(item.label),
                    ]),
                  ))
              .toList(),
        ),
      _UserAvatar(user: user, onTap: () => onNavigate('/profile')),
      const SizedBox(width: 8),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final size = context.screenSize;
    final selected = _selectedIndex;
    final content = context.constrainedContent(
      Padding(
        padding: EdgeInsets.all(context.pagePadding),
        child: child,
      ),
    );

    if (size == ScreenSize.compact) {
      return Scaffold(
        appBar: AppBar(title: Text(title), actions: _appBarActions(context)),
        body: content,
        bottomNavigationBar: NavigationBar(
          selectedIndex: selected,
          onDestinationSelected: (i) => onNavigate(items[i].path),
          destinations: items
              .take(4)
              .map((item) => NavigationDestination(
                    icon: Icon(item.icon),
                    label: item.label,
                  ))
              .toList(),
        ),
      );
    }

    if (size == ScreenSize.medium) {
      return Scaffold(
        appBar: AppBar(title: Text(title), actions: _appBarActions(context)),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: selected,
              onDestinationSelected: (i) => onNavigate(items[i].path),
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Icon(Icons.school_outlined,
                    color: Theme.of(context).colorScheme.secondary, size: 28),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: IconButton(
                    tooltip: 'Sign out',
                    icon: const Icon(Icons.logout_outlined),
                    onPressed: onSignOut,
                  ),
                ),
              ),
              destinations: items
                  .map((item) => NavigationRailDestination(
                        icon: Icon(item.icon),
                        label: Text(item.label),
                      ))
                  .toList(),
            ),
            const VerticalDivider(thickness: 1, width: 1),
            Expanded(child: content),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(title), actions: _appBarActions(context)),
      body: Row(
        children: [
          SizedBox(
            width: Breakpoints.drawerWidth,
            child: NavigationDrawer(
              selectedIndex: selected,
              onDestinationSelected: (i) => onNavigate(items[i].path),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.school, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SIOT CONNECT',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          Text('Smart Campus', style: TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ]),
                ),
                const Divider(),
                ...items.map((item) => NavigationDrawerDestination(
                      icon: Icon(item.icon),
                      label: Text(item.label),
                    )),
                const Spacer(),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.logout_outlined),
                  title: const Text('Sign out'),
                  onTap: onSignOut,
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          const VerticalDivider(thickness: 1, width: 1),
          Expanded(child: content),
        ],
      ),
    );
  }
}

class _ConnectivityBadge extends StatelessWidget {
  const _ConnectivityBadge({required this.isOnline});

  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Chip(
        visualDensity: VisualDensity.compact,
        avatar: Icon(
          isOnline ? Icons.wifi : Icons.wifi_off,
          size: 15,
          color: isOnline ? colors.primary : colors.error,
        ),
        label: Text(isOnline ? 'Online' : 'Offline',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.user, required this.onTap});

  final UserAccount user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final initials = user.fullName
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Tooltip(
      message: user.fullName,
      child: IconButton(
        onPressed: onTap,
        icon: CircleAvatar(
          radius: 17,
          backgroundColor: Theme.of(context).colorScheme.secondary,
          child: Text(initials.isEmpty ? '?' : initials,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}
