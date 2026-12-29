import 'package:flutter/material.dart';

const linkBg = Color(0xFF090A0F);
const linkChrome = Color(0xFF06070A);
const linkCard = Color(0xFF0E1017);
const linkHover = Color(0xFF161B26);
const linkBorder = Color(0xFF1E2230);
const linkMuted = Color(0xFF64748B);
const linkSecondary = Color(0xFF94A3B8);
const linkFg = Color(0xFFF1F5F9);
const linkAccent = Color(0xFF06B6D4);
const linkOk = Color(0xFF10B981);
const linkDanger = Color(0xFFF43F5E);
const linkInk = Color(0xFF041016);

const linkSans = 'Inter';
const linkMono = 'JetBrainsMono';

ThemeData lanLinkTheme() {
  const scheme = ColorScheme.dark(
    surface: linkBg,
    primary: linkAccent,
    onPrimary: linkInk,
    onSurface: linkFg,
    error: linkDanger,
    outline: linkBorder,
  );
  final radius = BorderRadius.circular(8);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: linkSans,
    scaffoldBackgroundColor: linkBg,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    splashFactory: InkRipple.splashFactory,
    dividerColor: linkBorder,
    appBarTheme: const AppBarTheme(
      backgroundColor: linkChrome,
      foregroundColor: linkFg,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 48,
      titleTextStyle: TextStyle(
        fontFamily: linkSans,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: linkFg,
      ),
      shape: Border(bottom: BorderSide(color: linkBorder)),
    ),
    cardTheme: CardThemeData(
      color: linkCard,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: linkBorder),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: linkCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: linkBorder),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: linkCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: linkBorder),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: linkCard,
      contentTextStyle: TextStyle(fontFamily: linkSans, color: linkFg),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: linkAccent,
        foregroundColor: linkInk,
        disabledBackgroundColor: linkHover,
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: linkSans,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: linkFg,
        side: const BorderSide(color: linkBorder),
        shape: RoundedRectangleBorder(borderRadius: radius),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: linkSans,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: linkSecondary,
        textStyle: const TextStyle(fontFamily: linkSans, fontSize: 13),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF090B10),
      labelStyle: const TextStyle(color: linkSecondary, fontSize: 13),
      hintStyle: const TextStyle(color: linkMuted, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: linkBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: linkBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: linkAccent),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: linkSecondary,
      textColor: linkFg,
      dense: true,
    ),
  );
}

String formatBytes(int bytes) {
  if (bytes >= 1000000000) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  if (bytes >= 1000000) return '${(bytes / 1e6).toStringAsFixed(1)} MB';
  if (bytes >= 1000) return '${(bytes / 1e3).toStringAsFixed(0)} KB';
  return '$bytes B';
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String body,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Confirm'),
        ),
      ],
    ),
  );
  return ok == true;
}
