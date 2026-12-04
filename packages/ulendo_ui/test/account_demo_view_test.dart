import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

void main() {
  setUpAll(() async {
    final fontDirectory = Platform.environment['ACCOUNT_PREVIEW_FONT_DIR'];
    if (fontDirectory == null) return;
    for (final entry in {
      'Roboto': 'Roboto-Regular.ttf',
      'MaterialIcons': 'MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(entry.key)
        ..addFont(
          File('$fontDirectory/${entry.value}')
              .readAsBytes()
              .then((bytes) => ByteData.sublistView(bytes)),
        );
      await loader.load();
    }
  });
  for (final scale in [1.0, 2.0]) {
    testWidgets('wraps long identity and reaches options at scale $scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      try {
        final boundaryKey = GlobalKey();
        var theme = buildAppTheme();
        if (Platform.environment['ACCOUNT_PREVIEW_FONT_DIR'] != null) {
          // Replace only the binding's fallback font for readable captures.
          final style = theme.outlinedButtonTheme.style!;
          theme = theme.copyWith(
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: style.copyWith(
                textStyle: WidgetStatePropertyAll(
                  style.textStyle!.resolve({})!.copyWith(fontFamily: 'Roboto'),
                ),
              ),
            ),
          );
        }
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: RepaintBoundary(
                key: boundaryKey,
                child: const Scaffold(
                  body: AccountDemoView(
                    sampleName: 'Sample rider with a very long display name',
                    samplePhone: '+265 000 000 000 (sample phone number)',
                    versionLabel: 'Version 0.1.0 (demo)',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _capturePreview(tester, boundaryKey, 'scale-$scale-top');
        final ordered = [
          'Your account',
          'Personal details',
          'Support & about',
          'Help & support',
          'About Ulendo',
          'Sign out',
        ];
        for (var i = 1; i < ordered.length; i++) {
          expect(
            tester.getTopLeft(find.text(ordered[i])).dy,
            greaterThan(tester.getTopLeft(find.text(ordered[i - 1])).dy),
          );
        }
        expect(find.byType(CircleAvatar), findsOneWidget);
        expect(find.text('Demo profile · Sample details'), findsOneWidget);
        expect(find.text('Your account'), findsOneWidget);
        expect(find.text('Support & about'), findsOneWidget);
        expect(find.byIcon(Icons.chevron_right), findsNWidgets(3));
        for (final title in [
          'Personal details',
          'Help & support',
          'About Ulendo',
          'Sign out',
        ]) {
          await tester.ensureVisible(find.text(title));
          await tester.pumpAndSettle();
          expect(find.text(title).hitTestable(), findsOneWidget);
          final node = tester
              .getSemantics(find.bySemanticsLabel(RegExp('^$title\\.')))
              .getSemanticsData();
          expect(node.flagsCollection.isEnabled, ui.Tristate.isFalse);
          expect(node.flagsCollection.isButton, isTrue);
          expect(node.hasAction(ui.SemanticsAction.tap), isFalse);
          expect(node.hasAction(ui.SemanticsAction.longPress), isFalse);
          if (title == 'About Ulendo') {
            await _capturePreview(tester, boundaryKey, 'scale-$scale-about');
          }
          await tester.tap(find.text(title));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await _capturePreview(tester, boundaryKey, 'scale-$scale-bottom');
        expect(find.textContaining('Privacy policy'), findsOneWidget);
        expect(find.textContaining('Terms'), findsOneWidget);
        expect(find.text('Unavailable in demo'), findsNWidgets(4));
        final disabled = tester
            .widgetList<Semantics>(find.byType(Semantics))
            .where(
              (widget) =>
                  widget.properties.enabled == false &&
                  (widget.properties.label?.contains('Unavailable in demo') ??
                      false),
            )
            .toList();
        expect(disabled, hasLength(4));
        final signOut = tester.widget<OutlinedButton>(
          find.byType(OutlinedButton),
        );
        expect(signOut.onPressed, isNull);
        expect(signOut.onLongPress, isNull);
        for (final widget in disabled) {
          expect(widget.properties.onTap, isNull);
          expect(widget.properties.button, isTrue);
          expect(widget.properties.label, contains('Unavailable in demo'));
        }
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(AccountDemoView), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    });
  }
}

Future<void> _capturePreview(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  final directory = Platform.environment['ACCOUNT_PREVIEW_DIR'];
  if (directory == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File('$directory/$name.png')
          .writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
