import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

extension BuildContextX on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get textTheme => Theme.of(this).textTheme;
  MediaQueryData get mediaQuery => MediaQuery.of(this);
  double get screenWidth => MediaQuery.of(this).size.width;
  double get screenHeight => MediaQuery.of(this).size.height;
  bool get isRtl => Directionality.of(this) == TextDirection.rtl;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  bool get isAr {
    final app = findAncestorWidgetOfExactType<MaterialApp>();
    if (app?.locale != null) {
      return app!.locale!.languageCode != 'en';
    }
    return true;
  }

  Color get scaffoldBg =>
      isDark ? AppColors.darkBackground : AppColors.background;
  Color get cardBg => isDark ? AppColors.darkCard : AppColors.surface;
  Color get surfaceSubtle =>
      isDark ? AppColors.darkSurface : AppColors.surfaceVariant;
  Color get inputBg =>
      isDark ? AppColors.darkSurface : AppColors.inputFill;
  Color get borderCol => isDark ? AppColors.darkBorder : AppColors.cardBorder;
  Color get textPrimary =>
      isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
  Color get textSecondary =>
      isDark ? AppColors.darkTextSecondary : AppColors.textSecondary;
  Color get textMuted => isDark ? Colors.white54 : AppColors.textHint;

  /// Inline bilingual helper anchored cleanly to the active app locale.
  String tr(String ar, String en) => isAr ? ar : en;

  void showSnack(String message, {bool isError = false}) {
    final messenger = ScaffoldMessenger.of(this);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        backgroundColor: isError ? Colors.red.shade700 : AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: isError ? 5 : 3),
      ),
    );
  }
}
