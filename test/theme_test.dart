import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/theme/theme.dart';

void main() {
  test('wallpaper scheme uses Android roles exactly, filling the rest from the seed', () {
    final s = AppTheme.wallpaperScheme(
      Brightness.light,
      roles: {'primary': 0xFF4A5C92, 'surfaceContainer': 0xFFEEEDF4},
      seed: 0xFF4A5C92,
    )!;
    expect(s.primary, const Color(0xFF4A5C92));
    expect(s.surfaceContainer, const Color(0xFFEEEDF4));
    // Not given by Android: comes from the seed, so it is still set.
    expect(s.inversePrimary, isNot(Colors.transparent));
  });

  test('without roles it falls back to the seed, and without either there is none', () {
    final s = AppTheme.wallpaperScheme(Brightness.dark, seed: 0xFF4A5C92);
    expect(s, isNotNull);
    expect(s!.brightness, Brightness.dark);
    expect(AppTheme.wallpaperScheme(Brightness.light), isNull);
  });

  test('raised contrast darkens the blue theme\'s secondary text', () {
    final normal = AppTheme.light().colorScheme.onSurfaceVariant;
    final high = AppTheme.light(contrast: 1).colorScheme.onSurfaceVariant;
    expect(high.computeLuminance(), lessThan(normal.computeLuminance()));
    expect(AppTheme.light(contrast: 1).colorScheme.primary, const Color(0xFF1D4ED8));
  });
}
