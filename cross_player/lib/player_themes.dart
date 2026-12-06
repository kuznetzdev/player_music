import 'package:flutter/material.dart';

enum PlayerPalette {
  neon('Неон'),
  plum('Слива'),
  porcelain('Фарфор'),
  system('Как в системе');

  const PlayerPalette(this.label);

  final String label;

  ThemeData get theme => switch (this) {
    neon || system => _neon,
    plum => _plum,
    porcelain => _porcelain,
  };
}

final _neon = _theme(
  const Color(0xff0a0b12),
  const ColorScheme.dark(
    primary: Color(0xff70f4ff),
    onPrimary: Color(0xff0a171c),
    primaryContainer: Color(0xff132331),
    onPrimaryContainer: Color(0xff9cf7ff),
    secondary: Color(0xffbe9fff),
    onSecondary: Color(0xff201231),
    secondaryContainer: Color(0xff35284c),
    onSecondaryContainer: Color(0xfff1e6ff),
    surface: Color(0xff101320),
    surfaceContainerLow: Color(0xff16182c),
    surfaceContainerHigh: Color(0xff181d30),
    onSurface: Color(0xfff2f5ff),
    onSurfaceVariant: Color(0xffa7aec4),
    outline: Color(0xff687493),
    outlineVariant: Color(0xff292e46),
    error: Color(0xffffb4a9),
    onError: Color(0xff601613),
  ),
);

final _plum = _theme(
  const Color(0xff140d17),
  const ColorScheme.dark(
    primary: Color(0xffffbe91),
    onPrimary: Color(0xff2d120a),
    primaryContainer: Color(0xff3a2428),
    onPrimaryContainer: Color(0xffffd0b1),
    secondary: Color(0xffeaa9df),
    onSecondary: Color(0xff341331),
    secondaryContainer: Color(0xff462747),
    onSecondaryContainer: Color(0xfffbe0f5),
    surface: Color(0xff201522),
    surfaceContainerLow: Color(0xff2a1528),
    surfaceContainerHigh: Color(0xff302032),
    onSurface: Color(0xfffff2f8),
    onSurfaceVariant: Color(0xffccb2c7),
    outline: Color(0xff9b7894),
    outlineVariant: Color(0xff483449),
    error: Color(0xffffb4a9),
    onError: Color(0xff601613),
  ),
);

final _porcelain = _theme(
  const Color(0xfff5f3fc),
  const ColorScheme.light(
    primary: Color(0xff5740a8),
    onPrimary: Color(0xffffffff),
    primaryContainer: Color(0xffe9e0ff),
    onPrimaryContainer: Color(0xff443082),
    secondary: Color(0xff086663),
    onSecondary: Color(0xffffffff),
    secondaryContainer: Color(0xffd4f1ec),
    onSecondaryContainer: Color(0xff0b4947),
    surface: Color(0xffffffff),
    surfaceContainerLow: Color(0xffe9e2fa),
    surfaceContainerHigh: Color(0xfff1edf9),
    onSurface: Color(0xff231a36),
    onSurfaceVariant: Color(0xff574d67),
    outline: Color(0xff7d708b),
    outlineVariant: Color(0xffd8d0e6),
    error: Color(0xffa62e47),
    onError: Color(0xffffffff),
  ),
);

ThemeData _theme(Color background, ColorScheme colors) => ThemeData(
  useMaterial3: true,
  brightness: colors.brightness,
  scaffoldBackgroundColor: background,
  colorScheme: colors,
  tooltipTheme: const TooltipThemeData(
    waitDuration: Duration(milliseconds: 450),
  ),
);
