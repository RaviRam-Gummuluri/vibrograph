import 'package:flutter/material.dart';

const cobalt = Color(0xff0037b0);
const porcelain = Color(0xfffaf8ff);
const ink = Color(0xff1a1b23);
const outline = Color(0xff434655);
const recessed = Color(0xffededf9);
const amber = Color(0xff904d00);
const amberSurface = Color(0xffffede3);
const green = Color(0xff15803d);
const greenSurface = Color(0xffdcfce7);

ThemeData studentTheme() {
  const scheme = ColorScheme.light(
    primary: cobalt,
    onPrimary: Colors.white,
    secondary: amber,
    secondaryContainer: amberSurface,
    onSecondaryContainer: Color(0xff4d2600),
    surface: porcelain,
    onSurface: ink,
    onSurfaceVariant: outline,
    outline: outline,
    outlineVariant: Color(0xffaaaab5),
    surfaceContainerLowest: Colors.white,
    surfaceContainer: recessed,
  );
  const heading = 'Atkinson Hyperlegible';
  const body = 'Andika';
  const border = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
    borderSide: BorderSide(color: outline, width: 2),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: porcelain,
    fontFamily: body,
    textTheme: const TextTheme(
      displaySmall: TextStyle(
        fontFamily: heading,
        fontSize: 36,
        fontWeight: FontWeight.w700,
      ),
      headlineLarge: TextStyle(
        fontFamily: heading,
        fontSize: 28,
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: TextStyle(
        fontFamily: heading,
        fontSize: 24,
        fontWeight: FontWeight.w700,
      ),
      titleLarge: TextStyle(
        fontFamily: heading,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        fontFamily: heading,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: TextStyle(fontFamily: body, fontSize: 18, height: 1.4),
      bodyMedium: TextStyle(fontFamily: body, fontSize: 16, height: 1.4),
      labelLarge: TextStyle(
        fontFamily: heading,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
      labelMedium: TextStyle(
        fontFamily: heading,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: porcelain,
      foregroundColor: ink,
      elevation: 0,
      toolbarHeight: 72,
      titleTextStyle: TextStyle(
        fontFamily: heading,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: cobalt,
        foregroundColor: Colors.white,
        minimumSize: const Size(56, 56),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(56, 56),
        foregroundColor: cobalt,
        side: const BorderSide(color: cobalt, width: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: cobalt, width: 3),
      ),
      contentPadding: EdgeInsets.all(16),
    ),
  );
}

class StatusPill extends StatelessWidget {
  const StatusPill(
    this.label, {
    super.key,
    required this.icon,
    this.success = false,
  });
  final String label;
  final IconData icon;
  final bool success;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: success ? greenSurface : amberSurface,
      border: Border.all(color: success ? green : amber),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: success ? green : amber),
        const SizedBox(width: 6),
        Flexible(
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
      ],
    ),
  );
}

class BottomAction extends StatelessWidget {
  const BottomAction({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 532),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    ),
  );
}

class SelectionTile extends StatelessWidget {
  const SelectionTile({
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    super.key,
  });
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? const Color(0xffe3eaff) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? cobalt : outline, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (subtitle != null) Text(subtitle!),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: selected ? cobalt : outline,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
