import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const Color appPrimary = Color(0xFF285A8E);
const Color appPrimarySurface = Color(0xFFE8EEF5);
const Color appSecondary = Color(0xFF227B78);
const Color appSecondarySurface = Color(0xFFEAF5F2);
const Color appSecondaryBorder = Color(0xFFC9E4DC);
const Color appCanvas = Color(0xFFF4F6F9);
const Color appSurface = Colors.white;
const Color appTextPrimary = Color(0xFF172B43);
const Color appTextSecondary = Color(0xFF526174);
const Color appTextMuted = Color(0xFF5F6F82);
const Color appBorder = Color(0xFFE1E6ED);
const Color appSuccess = Color(0xFF256B4A);
const Color appWarning = Color(0xFF8A5A00);
const Color appWarningSurface = Color(0xFFFFF4DC);
const Color appError = Color(0xFFB3261E);
const Color appErrorSurface = Color(0xFFF9DEDC);
const Color appInfo = Color(0xFF2F6F8F);
const Color appSnackbarSurface = Color(0xFF26384D);

const SystemUiOverlayStyle appSystemUiOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: appCanvas,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
);

final ThemeData appTheme = ThemeData(
  useMaterial3: true,
  colorScheme:
      ColorScheme.fromSeed(
        seedColor: appPrimary,
        brightness: Brightness.light,
      ).copyWith(
        primary: appPrimary,
        onPrimary: appSurface,
        primaryContainer: appPrimarySurface,
        onPrimaryContainer: appPrimary,
        secondary: appSecondary,
        onSecondary: appSurface,
        secondaryContainer: appSecondarySurface,
        onSecondaryContainer: appTextPrimary,
        tertiary: appInfo,
        onTertiary: appSurface,
        error: appError,
        onError: appSurface,
        errorContainer: appErrorSurface,
        onErrorContainer: appError,
        surface: appSurface,
        onSurface: appTextPrimary,
        onSurfaceVariant: appTextSecondary,
        outline: appBorder,
        outlineVariant: appBorder,
        inverseSurface: appSnackbarSurface,
        onInverseSurface: appSurface,
      ),
  scaffoldBackgroundColor: appCanvas,
  dividerColor: appBorder,
  appBarTheme: const AppBarTheme(
    backgroundColor: appCanvas,
    foregroundColor: appTextPrimary,
    elevation: 0,
    centerTitle: false,
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: appSystemUiOverlayStyle,
    titleTextStyle: TextStyle(
      color: appTextPrimary,
      fontSize: 20,
      fontWeight: FontWeight.w700,
    ),
  ),
  textTheme: const TextTheme(
    headlineSmall: TextStyle(
      color: appTextPrimary,
      fontWeight: FontWeight.w700,
    ),
    titleLarge: TextStyle(color: appTextPrimary, fontWeight: FontWeight.w700),
    titleMedium: TextStyle(color: appTextPrimary, fontWeight: FontWeight.w600),
    bodyLarge: TextStyle(color: appTextSecondary),
    bodyMedium: TextStyle(color: appTextSecondary),
    bodySmall: TextStyle(color: appTextMuted),
    labelLarge: TextStyle(fontWeight: FontWeight.w600),
  ),
  cardTheme: CardThemeData(
    color: appSurface,
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: appBorder),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: appPrimary,
      foregroundColor: appSurface,
      elevation: 0,
      minimumSize: const Size(64, 48),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(foregroundColor: appPrimary),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: appPrimary,
      minimumSize: const Size(64, 48),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      side: const BorderSide(color: appBorder),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: appSurface,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: appBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: appBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: appPrimary, width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: appError),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: appError, width: 1.5),
    ),
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: appSurface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  ),
  drawerTheme: const DrawerThemeData(
    backgroundColor: appSurface,
    surfaceTintColor: Colors.transparent,
  ),
  popupMenuTheme: const PopupMenuThemeData(
    color: appSurface,
    surfaceTintColor: Colors.transparent,
    textStyle: TextStyle(color: appTextPrimary),
  ),
  bottomNavigationBarTheme: const BottomNavigationBarThemeData(
    backgroundColor: appSurface,
    selectedItemColor: appPrimary,
    unselectedItemColor: appTextSecondary,
    elevation: 0,
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: appSurface,
    indicatorColor: appPrimarySurface,
    surfaceTintColor: Colors.transparent,
    labelTextStyle: WidgetStateProperty.resolveWith(
      (states) => TextStyle(
        color: states.contains(WidgetState.selected)
            ? appPrimary
            : appTextSecondary,
        fontWeight: states.contains(WidgetState.selected)
            ? FontWeight.w600
            : FontWeight.w400,
      ),
    ),
  ),
  dividerTheme: const DividerThemeData(color: appBorder, thickness: 1),
  snackBarTheme: SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: appSnackbarSurface,
    contentTextStyle: const TextStyle(color: appSurface),
    actionTextColor: appSurface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  ),
  iconTheme: const IconThemeData(color: appPrimary),
  floatingActionButtonTheme: const FloatingActionButtonThemeData(
    backgroundColor: appPrimary,
    foregroundColor: appSurface,
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(color: appPrimary),
);
