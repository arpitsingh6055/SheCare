// Shared harness for rendered PNG captures of every screen and state.
//
// Real fonts are loaded so the PNGs show actual type, not test boxes:
// Roboto and Material Icons from the Flutter SDK cache, and Noto Serif
// (pulled from the Android 14 emulator image, OFL licensed) standing in for
// Android's system "serif" family, which is what a phone renders.
//
// Run with:  flutter test test_goldens --update-goldens
// The PNGs land in test_goldens/out/<phase>/ (phase from GOLDEN_PHASE).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:avela/domain.dart';
import 'package:avela/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final phase = Platform.environment['GOLDEN_PHASE'] ?? 'after';

/// Component styles built from a TextStyle with no font family fall back to
/// the test engine's block font. On a phone they fall back to Roboto, so the
/// harness names Roboto explicitly. Colours, sizes and weights are untouched.
ThemeData withDeviceFonts(ThemeData t) {
  TextStyle? r(TextStyle? s) => s?.copyWith(fontFamily: s.fontFamily ?? 'Roboto');
  WidgetStateProperty<TextStyle?>? w(WidgetStateProperty<TextStyle?>? p) =>
      p == null ? null : WidgetStateProperty.resolveWith((states) => r(p.resolve(states)));
  ButtonStyle? b(ButtonStyle? s) => s?.copyWith(textStyle: w(s.textStyle));
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamily: null).copyWith(
          labelLarge: r(t.textTheme.labelLarge),
          labelMedium: r(t.textTheme.labelMedium),
          labelSmall: r(t.textTheme.labelSmall),
          bodyLarge: r(t.textTheme.bodyLarge),
          bodyMedium: r(t.textTheme.bodyMedium),
          bodySmall: r(t.textTheme.bodySmall),
          titleLarge: r(t.textTheme.titleLarge),
          titleMedium: r(t.textTheme.titleMedium),
          titleSmall: r(t.textTheme.titleSmall),
        ),
    filledButtonTheme: FilledButtonThemeData(style: b(t.filledButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: b(t.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: b(t.textButtonTheme.style)),
    chipTheme: t.chipTheme.copyWith(labelStyle: r(t.chipTheme.labelStyle ?? const TextStyle())),
    snackBarTheme: t.snackBarTheme.copyWith(contentTextStyle: r(t.snackBarTheme.contentTextStyle)),
    navigationBarTheme: t.navigationBarTheme.copyWith(labelTextStyle: w(t.navigationBarTheme.labelTextStyle)),
    appBarTheme: t.appBarTheme.copyWith(titleTextStyle: r(t.appBarTheme.titleTextStyle)),
    listTileTheme: t.listTileTheme.copyWith(titleTextStyle: r(t.listTileTheme.titleTextStyle), subtitleTextStyle: r(t.listTileTheme.subtitleTextStyle)),
  );
}

/// The SDK ships `Roboto-Regular.ttf`; Windows ignores case, Linux doesn't.
File _anyCase(String path) {
  final f = File(path);
  if (f.existsSync()) return f;
  final name = path.split('/').last.toLowerCase();
  return f.parent.listSync().whereType<File>().firstWhere((x) => x.path.split(RegExp(r'[/\\\\]')).last.toLowerCase() == name);
}

Future<void> loadFonts() async {
  final root = Directory.current.path; // app/
  // The project-local toolchain on Windows, or whichever SDK runs the tests.
  final local = '$root/../.tooling/flutter';
  final flutter = Directory(local).existsSync() ? local : Platform.environment['FLUTTER_ROOT'] ?? local;
  final sdk = '$flutter/bin/cache/artifacts/material_fonts';
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      final bytes = _anyCase(f).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await family('Ahem', ['$sdk/roboto-regular.ttf', '$sdk/roboto-medium.ttf', '$sdk/roboto-bold.ttf']);
  await family('FlutterTest', ['$sdk/roboto-regular.ttf', '$sdk/roboto-medium.ttf', '$sdk/roboto-bold.ttf']);
  await family('Roboto', ['$sdk/roboto-regular.ttf', '$sdk/roboto-medium.ttf', '$sdk/roboto-bold.ttf']);
  await family('monospace', ['$sdk/roboto-regular.ttf']);
  await family('MaterialIcons', ['$sdk/materialicons-regular.otf']);
  await family('PlusJakartaSans', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) '$root/assets/fonts/PlusJakartaSans-$w.ttf',
  ]);
  await family('serif', ['$root/test_goldens/fonts/NotoSerif-Regular.ttf', '$root/test_goldens/fonts/NotoSerif-Bold.ttf']);
}

class FakeVault extends Vault {
  final List<DailyLog> store;
  final Map<String, dynamic> prefs;
  final bool pin;
  FakeVault({List<DailyLog>? logs, Map<String, dynamic>? settings, this.pin = false})
      : store = [...?logs],
        prefs = {...?settings};
  @override
  bool get isOpen => true;
  @override
  Future<bool> exists() async => true;
  @override
  Future<bool> hasPin() async => pin;
  @override
  Future<bool> hasBiometric() async => false;
  @override
  Future<List<DailyLog>> logs() async => [...store];
  @override
  Future<Map<String, dynamic>> settings() async => {...prefs};
  @override
  Future<void> set(String name, dynamic value) async => prefs[name] = value;
  @override
  Future<void> save(DailyLog log) async {
    store.removeWhere((l) => l.date == log.date);
    store.add(log);
  }

  @override
  Future<void> delete(String date) async => store.removeWhere((l) => l.date == date);
}

final today = day(DateTime.now());
DateTime ago(int n) => today.subtract(Duration(days: n));
DailyLog start(int daysAgo, {String flow = 'Medium', List<String> tags = const []}) =>
    DailyLog(date: dateKey(ago(daysAgo)), flow: flow, periodStart: true, tags: [...tags]);
DailyLog end(int daysAgo) => DailyLog(date: dateKey(ago(daysAgo)), flow: 'Light', periodEnd: true);
DailyLog note(int daysAgo, {String flow = 'None', List<String> tags = const [], Map<String, dynamic>? measures}) =>
    DailyLog(date: dateKey(ago(daysAgo)), flow: flow, tags: [...tags], measures: measures);

/// Logged history fixtures used by every phase.
class Fixtures {
  static List<DailyLog> none() => [];

  /// One period, 12 days ago: estimate from a typical cycle.
  static List<DailyLog> one() => [start(12), end(8)];

  /// Two periods (one cycle).
  static List<DailyLog> two() => [start(41), end(37), start(12, tags: ['Cramps']), end(8)];

  /// Four periods (three cycles): personal estimate.
  static List<DailyLog> many() => [
        start(98, tags: ['Cramps']),
        end(94),
        start(70, tags: ['Cramps', 'Fatigue']),
        end(65),
        start(41, tags: ['Bloating']),
        end(36),
        start(12, tags: ['Cramps', 'Headache']),
        end(8),
        note(3, tags: ['Bloating'], measures: {'energy': 3}),
      ];

  /// On day 2 of a period.
  static List<DailyLog> onPeriod() => [start(59), end(55), start(30), end(25), start(1, flow: 'Heavy', tags: ['Cramps']), note(0, flow: 'Medium', tags: ['Cramps', 'Fatigue'])];

  /// Late: window ended a few days ago.
  static List<DailyLog> late() => [start(100), end(96), start(71), end(67), start(42), end(38)];
}

class Viewport {
  final String id;
  final Size size;
  final Brightness brightness;
  final double scale;
  const Viewport(this.id, this.size, this.brightness, this.scale);
  @override
  String toString() => id;
}

final matrix = [
  for (final s in const [Size(360, 640), Size(412, 915)])
    for (final b in Brightness.values)
      for (final sc in const [1.0, 2.0])
        Viewport('${s.width.toInt()}x${s.height.toInt()}_${b.name}_${sc == 1 ? '1x' : '2x'}', s, b, sc),
];

Future<void> setViewport(WidgetTester tester, Viewport v) async {
  tester.view.physicalSize = v.size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = v.scale;
  tester.platformDispatcher.platformBrightnessTestValue = v.brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

const _privacy = MethodChannel('app.avela/privacy');
void mockChannels() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_privacy, (call) async => null);
  const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(storage, (call) async => null);
}

/// Captures the whole screen as `test_goldens/out/<phase>/<name>__<viewport>.png`
/// and fails on any layout exception (overflow) raised while rendering.
Future<void> shoot(WidgetTester tester, String name, Viewport v) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
  await decodeImages(tester);
  final ex = tester.takeException();
  if (ex != null) {
    final log = File('test_goldens/out/$phase/_layout_exceptions.txt')..createSync(recursive: true);
    log.writeAsStringSync('$name @ $v: ${ex.toString().split('\n').first}\n', mode: FileMode.append);
  }
  if (phase != 'before') expect(ex, isNull, reason: '$name @ $v threw: $ex');
  await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('out/$phase/${name}__$v.png'));
  // GOLDEN_SHARP=1 also writes 2x captures for the README and store pages.
  if (Platform.environment['GOLDEN_SHARP'] != null && v.scale == 1) {
    await tester.runAsync(() async {
      // ignore: invalid_use_of_protected_member
      final layer = tester.binding.renderViews.first.layer! as OffsetLayer;
      final image = await layer.toImage(Offset.zero & v.size, pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('test_goldens/out/sharp/${name}__$v.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }
}

/// Image decoding runs on real async in tests: decode every on-screen image
/// before a capture so the 3D illustrations appear in the PNGs.
Future<void> decodeImages(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final el in find.byType(Image).evaluate()) {
      final w = el.widget as Image;
      await precacheImage(w.image, el);
    }
  });
  await tester.pumpAndSettle(const Duration(milliseconds: 50));
}

/// A capture test that draws real, blurred shadows (as a phone does) instead
/// of the test default of flat ones.
void shot(String description, Future<void> Function(WidgetTester) body) => testWidgets(description, (t) async {
  debugDisableShadows = false;
  try {
    await body(t);
  } finally {
    debugDisableShadows = true;
  }
});
