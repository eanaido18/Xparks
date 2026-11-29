import 'package:flutter/widgets.dart';

enum ScreenClass { mobile, tablet, desktop }

/// Responsive layout helper matching Xparks breakpoints.
abstract final class ResponsiveLayout {
  static const double tabletBreakpoint = 768;
  static const double desktopBreakpoint = 1024;

  static ScreenClass classify(double width) {
    if (width >= desktopBreakpoint) return ScreenClass.desktop;
    if (width >= tabletBreakpoint) return ScreenClass.tablet;
    return ScreenClass.mobile;
  }

  static ScreenClass of(BuildContext context) =>
      classify(MediaQuery.sizeOf(context).width);
}
