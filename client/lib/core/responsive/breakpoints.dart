import 'package:flutter/material.dart';

/// Responsive layout breakpoints used by the adaptive shell and content grids.
abstract final class Breakpoints {
  static const double mobileMax = 600;
  static const double tabletMax = 1024;
  static const double desktopContentMax = 1280;
  static const double drawerWidth = 280;
  static const double railWidth = 88;
}

enum ScreenSize { compact, medium, expanded }

extension ResponsiveContext on BuildContext {
  double get screenWidth => MediaQuery.sizeOf(this).width;
  double get screenHeight => MediaQuery.sizeOf(this).height;

  ScreenSize get screenSize {
    final w = screenWidth;
    if (w < Breakpoints.mobileMax) return ScreenSize.compact;
    if (w < Breakpoints.tabletMax) return ScreenSize.medium;
    return ScreenSize.expanded;
  }

  bool get isCompact => screenSize == ScreenSize.compact;
  bool get isExpanded => screenSize == ScreenSize.expanded;

  /// Responsive page horizontal padding.
  double get pagePadding => isCompact ? 16 : 28;

  /// Constrains wide content without stretching mobile layouts onto desktop.
  Widget constrainedContent(Widget child) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Breakpoints.desktopContentMax),
        child: child,
      ),
    );
  }
}
