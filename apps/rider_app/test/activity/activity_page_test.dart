import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/activity/activity_demo_data.dart';
import 'package:rider_app/activity/activity_page.dart';
import 'package:ulendo_ui/ulendo_ui.dart';

void main() {
  setUpAll(() async {
    final directory = Platform.environment['ACTIVITY_PREVIEW_FONT_DIR'];
    if (directory == null) return;
    for (final entry in {
      'Roboto': 'Roboto-Regular.ttf',
      'MaterialIcons': 'MaterialIcons-Regular.otf',
    }.entries) {
      await (FontLoader(entry.key)..addFont(
            File('$directory/${entry.value}')
                .readAsBytes()
                .then(ByteData.sublistView),
          ))
          .load();
    }
  });

  test(
    'completed fixtures are distinct, newest first, and totals reconcile',
    () {
      expect(samplePastRides.length, greaterThanOrEqualTo(3));
      for (final field in [
        samplePastRides.map((ride) => ride.reference),
        samplePastRides.map((ride) => ride.destination),
        samplePastRides.map((ride) => ride.driverName),
        samplePastRides.map((ride) => ride.totalLabel),
      ]) {
        expect(field.toSet().length, samplePastRides.length);
      }
      expect(samplePastRides.map((ride) => ride.dateTimeLabel), [
        '3 Dec 2026 · 14:30',
        '2 Dec 2026 · 09:15',
        '1 Dec 2026 · 17:45',
      ]);
      int amount(String value) =>
          int.parse(value.replaceAll(RegExp(r'[^0-9]'), ''));
      for (final ride in samplePastRides) {
        expect(
          ride.fareLines.fold<int>(
            0,
            (sum, line) => sum + amount(line.amountLabel),
          ),
          amount(ride.totalLabel),
          reason: ride.reference,
        );
      }
    },
  );

  for (final large in [false, true]) {
    testWidgets('provider-free navigation and receipt, large text: $large', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(
        large ? const Size(320, 640) : const Size(390, 844),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      final key = GlobalKey();
      const longText =
          'A very long sample address and building description near the central market in Lilongwe';
      final original = samplePastRides[1];
      final selected = large
          ? SamplePastRide(
              reference: original.reference,
              dateTimeLabel: original.dateTimeLabel,
              pickup: '$longText pickup entrance',
              destination: '$longText destination entrance',
              driverName: 'Tadala Mbewe with a very long sample driver name',
              vehicleLabel: 'Blue Toyota Vitz with a very long vehicle description · LL 4721',
              paymentMethodLabel: original.paymentMethodLabel,
              fareLines: [
                const SampleFareLine(
                  label:
                      'A very long base fare description for this sample ride',
                  amountLabel: 'MK 1,000',
                ),
                ...original.fareLines.skip(1),
              ],
              totalLabel: original.totalLabel,
            )
          : original;
      final current = large
          ? const SampleCurrentRide(
              statusLabel: 'Driver on the way',
              pickup: '$longText pickup entrance',
              destination: '$longText destination entrance',
              driverName: 'Thoko Banda with a very long sample driver name',
              vehicleLabel: 'Silver Toyota Corolla with a long sample description · LL 2048',
            )
          : sampleCurrentRide;
      final prefix = large ? 'narrow-2x' : 'standard';
      try {
        var theme = buildAppTheme();
        if (Platform.environment['ACTIVITY_PREVIEW_FONT_DIR'] != null) {
          // Replace the test binding's Ahem title fallback in captures only.
          theme = theme.copyWith(
            appBarTheme: theme.appBarTheme.copyWith(
              titleTextStyle: theme.appBarTheme.titleTextStyle!.copyWith(
                fontFamily: 'Roboto',
              ),
            ),
          );
        }
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(large ? 2 : 1)),
                child: child!,
              ),
              home: ActivityPage(
                currentRide: current,
                pastRides: [samplePastRides[0], selected, samplePastRides[2]],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sample activity'), findsOneWidget);
        await capture(tester, key, '$prefix-activity');
        await tapCard(tester, RegExp('^View sample current ride'));
        expect(find.text('Current ride'), findsOneWidget);
        await capture(tester, key, '$prefix-current-top');
        expect(
          find.text('This is a preview with no live tracking.'),
          findsOneWidget,
        );
        for (final text in [
          current.pickup,
          current.destination,
          current.driverName,
          current.vehicleLabel,
        ]) {
          expect(find.text(text), findsOneWidget);
          await tester.ensureVisible(find.text(text));
          await tester.pumpAndSettle();
          expect(find.text(text).hitTestable(), findsOneWidget);
        }
        expect(find.textContaining('Completed'), findsNothing);
        expect(find.textContaining('receipt'), findsNothing);
        expect(find.textContaining('Final total'), findsNothing);
        await capture(tester, key, '$prefix-current-bottom');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Activity'), findsOneWidget);
        await tapCard(tester, RegExp('^View past rides'));
        expect(find.text('Completed · Sample'), findsNWidgets(3));
        for (var i = 1; i < 3; i++) {
          expect(
            tester
                .getTopLeft(find.text(samplePastRides[i - 1].dateTimeLabel))
                .dy,
            lessThan(
              tester.getTopLeft(find.text(samplePastRides[i].dateTimeLabel)).dy,
            ),
          );
        }
        await capture(tester, key, '$prefix-history');
        await tapCard(
          tester,
          RegExp(
            '^View sample completed ride\\. ${RegExp.escape(selected.dateTimeLabel)}',
          ),
        );
        expect(find.text('Ride details'), findsOneWidget);
        await capture(tester, key, '$prefix-details-top');
        for (final text in [
          selected.pickup,
          selected.destination,
          selected.driverName,
          selected.vehicleLabel,
          selected.paymentMethodLabel,
          'Final total: ${selected.totalLabel}',
          'For preview only',
          ...selected.fareLines.map((line) => line.label),
        ]) {
          expect(find.text(text), findsOneWidget);
          await tester.ensureVisible(find.text(text));
          await tester.pumpAndSettle();
          expect(find.text(text).hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        expect(find.text('Reference: ${selected.reference}'), findsNWidgets(2));
        expect(find.text(selected.dateTimeLabel), findsNWidgets(2));
        for (final other in [samplePastRides.first, samplePastRides.last]) {
          expect(find.text(other.destination), findsNothing);
          expect(find.text('Reference: ${other.reference}'), findsNothing);
        }
        await tester.ensureVisible(find.text('Sample receipt'));
        await tester.pumpAndSettle();
        await capture(tester, key, '$prefix-details-receipt');
        await tester.ensureVisible(
          find.text('Final total: ${selected.totalLabel}'),
        );
        await tester.pumpAndSettle();
        await capture(tester, key, '$prefix-details-total');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Past rides'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Activity'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('empty history stays honest and returns to Activity', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const ActivityPage(pastRides: []),
      ),
    );
    await tester.ensureVisible(find.text('Past rides'));
    await tester.tap(find.text('Past rides'));
    await tester.pumpAndSettle();
    expect(find.text('No past rides'), findsOneWidget);
    expect(
      find.text('Sample completed rides will appear here.'),
      findsOneWidget,
    );
    expect(find.text('Sample activity'), findsOneWidget);
    expect(find.text('View ride details →'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Activity'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> tapCard(WidgetTester tester, RegExp label) async {
  final finder = find.bySemanticsLabel(label);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final node = tester.getSemantics(finder);
  expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
  expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
  expect(node.rect.width, greaterThanOrEqualTo(48));
  expect(node.rect.height, greaterThanOrEqualTo(48));
  // Long cards can exceed the viewport; tap their visible portion.
  final viewport = Offset.zero & tester.binding.renderViews.first.size;
  final visible = tester
      .getRect(finder)
      .intersect(Rect.fromLTRB(0, 100, viewport.width, viewport.height));
  expect(visible.height, greaterThan(0));
  await tester.tapAt(visible.center);
  await tester.pumpAndSettle();
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  final directory = Platform.environment['ACTIVITY_PREVIEW_DIR'];
  if (directory == null) return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(directory).create(recursive: true);
      await File('$directory/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
