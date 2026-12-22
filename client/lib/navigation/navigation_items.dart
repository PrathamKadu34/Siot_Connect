import 'package:flutter/material.dart';
import '../domain/entities/role.dart';
import '../domain/permissions/permission_matrix.dart';
import 'route_paths.dart';

class NavItem {
  const NavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.permissions,
  });

  final String path;
  final String label;
  final IconData icon;

  /// Any one of these permissions grants access to the destination.
  final List<String> permissions;

  bool isAllowedFor(AppRole role) =>
      permissions.any((p) => PermissionMatrix.can(role, p));
}

/// All implemented destinations, filtered by the client permission matrix.
/// Server-side authorization remains the authoritative security boundary.
List<NavItem> implementedNavigationItems(AppRole role) {
  return const <NavItem>[
    NavItem(
      path: RoutePaths.dashboard,
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      permissions: ['dashboard.view'],
    ),
    NavItem(
      path: RoutePaths.analytics,
      label: 'Analytics',
      icon: Icons.insights_outlined,
      permissions: ['institution.analytics.view', 'dashboard.view'],
    ),
    NavItem(
      path: RoutePaths.approvals,
      label: 'Approvals',
      icon: Icons.pending_actions_outlined,
      permissions: ['users.approve.hod', 'users.approve.staff', 'users.approve.student'],
    ),
    NavItem(
      path: RoutePaths.academic,
      label: 'Academic',
      icon: Icons.menu_book_outlined,
      permissions: ['academic.subjects.view', 'academic.timetable.view'],
    ),
    NavItem(
      path: RoutePaths.attendance,
      label: 'Attendance',
      icon: Icons.qr_code_scanner,
      permissions: ['attendance.view.all', 'attendance.view.department',
        'attendance.view.assigned', 'attendance.view.own', 'attendance.qr.scan'],
    ),
    NavItem(
      path: RoutePaths.notices,
      label: 'Notices',
      icon: Icons.campaign_outlined,
      permissions: ['notices.view'],
    ),
    NavItem(
      path: RoutePaths.assignments,
      label: 'Assignments',
      icon: Icons.assignment_outlined,
      permissions: ['assignments.view'],
    ),
    NavItem(
      path: RoutePaths.learning,
      label: 'Learning Hub',
      icon: Icons.local_library_outlined,
      permissions: ['learning.view'],
    ),
    NavItem(
      path: RoutePaths.map,
      label: 'Campus Map',
      icon: Icons.map_outlined,
      permissions: ['map.view'],
    ),
    NavItem(
      path: RoutePaths.complaints,
      label: 'Complaints',
      icon: Icons.report_problem_outlined,
      permissions: ['complaints.submit', 'complaints.view.own',
        'complaints.view.department', 'complaints.view.all'],
    ),
    NavItem(
      path: RoutePaths.notifications,
      label: 'Notifications',
      icon: Icons.notifications_outlined,
      permissions: ['notifications.view'],
    ),
    NavItem(
      path: RoutePaths.certificates,
      label: 'Certificates',
      icon: Icons.verified_outlined,
      permissions: ['certificates.view.own', 'certificates.view.department',
        'certificates.view.all'],
    ),
    NavItem(
      path: RoutePaths.users,
      label: 'Directory',
      icon: Icons.people_outline,
      permissions: ['users.view.all', 'users.view.department'],
    ),
    NavItem(
      path: RoutePaths.profile,
      label: 'Profile',
      icon: Icons.person_outline,
      permissions: ['profile.manage.self'],
    ),
    NavItem(
      path: RoutePaths.settings,
      label: 'Settings',
      icon: Icons.settings_outlined,
      permissions: ['profile.manage.self'],
    ),
    NavItem(
      path: RoutePaths.help,
      label: 'Help',
      icon: Icons.help_outline,
      permissions: ['profile.manage.self'],
    ),
  ].where((item) => item.isAllowedFor(role)).toList();
}
