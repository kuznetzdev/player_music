import 'package:flutter/material.dart';

enum PlayerPalette {
  neon('Неон'),
  plum('Слива'),
  porcelain('Фарфор'),
  ocean('Океан'),
  forest('Лес'),
  ember('Угли'),
  mist('Туман'),
  sand('Песок'),
  blossom('Цветение'),
  frost('Инеи'),
  system('Как в системе');

  const PlayerPalette(this.label);

  final String label;

  ThemeData get theme => switch (this) {
    neon || system => _neon,
    plum => _plum,
    porcelain => _porcelain,
    ocean => _ocean,
    forest => _forest,
    ember => _ember,
    mist => _mist,
    sand => _sand,
    blossom => _blossom,
    frost => _frost,
  };
}

final _neon = _theme(
  const Color(0xff0c1014),
  const ColorScheme.dark(
    primary: Color(0xff76efd0),
    onPrimary: Color(0xff08241f),
    primaryContainer: Color(0xff143a35),
    onPrimaryContainer: Color(0xff9cffe3),
    secondary: Color(0xff9d9aff),
    onSecondary: Color(0xff201231),
    secondaryContainer: Color(0xff35284c),
    onSecondaryContainer: Color(0xfff1e6ff),
    surface: Color(0xff111820),
    surfaceContainerLow: Color(0xff192229),
    surfaceContainerHigh: Color(0xff202a32),
    onSurface: Color(0xfff4f8fa),
    onSurfaceVariant: Color(0xffa7b7c1),
    outline: Color(0xff687493),
    outlineVariant: Color(0xff283339),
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

// Seeded schemes keep foreground and container contrast consistent.
ThemeData _seeded(Color seed, Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  return _theme(scheme.surface, scheme);
}

final _ocean = _seeded(const Color(0xff69b9ee), Brightness.dark);
final _forest = _seeded(const Color(0xff8fcf9d), Brightness.dark);
final _ember = _seeded(const Color(0xffff9c77), Brightness.dark);
final _mist = _seeded(const Color(0xff637eaf), Brightness.light);
final _sand = _seeded(const Color(0xffa7793d), Brightness.light);
final _blossom = _seeded(const Color(0xffb65d85), Brightness.light);
final _frost = _seeded(const Color(0xff3b8885), Brightness.light);
