import 'dart:convert';
import 'dart:io';

import 'package:cloud_minesweeper/collection.dart';
import 'package:cloud_minesweeper/game.dart';
import 'package:cloud_minesweeper/l10n/app_localizations.dart';
import 'package:cloud_minesweeper/main.dart';
import 'package:cloud_minesweeper/play_screen.dart';
import 'package:cloud_minesweeper/style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'core_test.dart' show solved;

/// Widgets rebuilt while [action] runs.
Future<List<Widget>> rebuilt(Future<void> Function() action) async {
  final widgets = <Widget>[];
  debugOnRebuildDirtyWidget = (element, _) => widgets.add(element.widget);
  try {
    await action();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return widgets;
}

int cells(List<Widget> widgets) =>
    widgets.whereType<AnimatedContainer>().length;

void main() {
  testWidgets('a flag redraws one cell and the clock redraws none', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = MineGame(
      shape: CloudShape(16, 14, [for (var i = 0; i < 224; i++) i]),
      seed: 7,
      name: 'cloud',
    )..open(0);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PlayScreen(
          game: game,
          collection: CloudCollection(File('/unused-rebuild.json')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final closed = [
      for (final i in game.shape.cells)
        if (!game.opened.contains(i)) i,
    ];

    final flagged = await rebuilt(() async {
      await tester.longPress(find.byKey(ValueKey('cell-${closed.first}')));
      await tester.pumpAndSettle();
    });
    expect(game.flagged, {closed.first});
    expect(cells(flagged), 1);

    await tester.tap(find.byKey(ValueKey('cell-${closed[1]}')));
    await tester.pumpAndSettle();
    final ticked = await rebuilt(() => tester.pump(const Duration(seconds: 2)));
    expect(cells(ticked), 0);
  });

  testWidgets('looking around redraws the sky, not the panel', (tester) async {
    final directory = Directory.systemTemp.createTempSync('rebuild-test-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/sky.json');
    final piece = CloudPiece.fromWin(solved(seed: 71), 60)..placed = true;
    file.writeAsStringSync(
      jsonEncode({
        'version': 1,
        'clouds': [piece.toJson()],
      }),
    );
    final collection = CloudCollection(file);
    await tester.runAsync(collection.load);
    await tester.pumpWidget(
      CloudApp(collection: collection, enableSensors: false),
    );
    await tester.pumpAndSettle();
    final canvas = tester.getTopLeft(find.byKey(const ValueKey('sky-canvas')));
    final gesture = await tester.startGesture(canvas + const Offset(12, 12));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    final before = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('directional-sky-background')),
    );
    final moved = await rebuilt(() async {
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
    });
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moved.whereType<PrimaryButton>(), isEmpty);
    expect(moved.whereType<Slider>(), isEmpty);
    expect(
      tester.widget<CustomPaint>(
        find.byKey(const ValueKey('directional-sky-background')),
      ),
      isNot(same(before)),
    );
  });
}
