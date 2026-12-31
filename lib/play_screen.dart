import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ads.dart';
import 'collection.dart';
import 'app_info.dart';
import 'game.dart';
import 'l10n/app_localizations.dart';
import 'style.dart';

typedef _Look = ({
  bool open,
  bool flag,
  bool mine,
  bool exploded,
  int count,
  bool finished,
  bool won,
});

class PlayScreen extends StatefulWidget {
  const PlayScreen({super.key, required this.game, required this.collection});
  final MineGame game;
  final CloudCollection collection;
  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen> with WidgetsBindingObserver {
  late MineGame game = widget.game;
  final stopwatch = Stopwatch();
  Timer? timer;
  bool flagMode = false, saving = false;
  bool confirmingExit = false, helpOpen = false;
  int get seconds => stopwatch.elapsed.inSeconds;
  // The running clock and each cell rebuild alone; the rest of the page stays.
  final clock = ValueNotifier(0);
  late final cells = {
    for (final i in game.shape.cells) i: ValueNotifier(_look(i)),
  };
  Widget? board;
  double? boardWidth;

  _Look _look(int i) {
    final open = game.opened.contains(i);
    return (
      open: open,
      flag: game.flagged.contains(i),
      mine: game.finished && game.mines.contains(i),
      exploded: i == game.exploded,
      count: open ? game.adjacent(i) : 0,
      finished: game.finished,
      won: game.status == GameStatus.won,
    );
  }

  void refreshBoard() {
    clock.value = seconds;
    for (final MapEntry(key: i, value: cell) in cells.entries) {
      cell.value = _look(i);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && stopwatch.isRunning) clock.value = seconds;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      stopwatch.stop();
    } else if (game.status == GameStatus.playing &&
        !confirmingExit &&
        !helpOpen) {
      stopwatch.start();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    stopwatch.stop();
    clock.dispose();
    for (final cell in cells.values) {
      cell.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void interact(int index, {bool flag = false}) {
    if (game.finished) return;
    setState(() {
      if (flag || flagMode) {
        game.flag(index);
      } else {
        game.open(index);
        if (game.status == GameStatus.playing) stopwatch.start();
        if (game.finished) stopwatch.stop();
      }
      refreshBoard();
    });
    if (game.finished) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  Future<void> collect() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final piece = await widget.collection.collect(game, seconds);
      await Ads.show();
      if (mounted) Navigator.pop(context, piece);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).cloudSaveFailed)),
        );
      }
    }
  }

  Future<void> retry() async {
    await Ads.show();
    if (!mounted) return;
    setState(() {
      game = MineGame(
        shape: game.shape,
        seed: game.seed,
        name: game.name,
        id: game.id,
        source: game.source,
        difficulty: game.difficulty,
      );
      stopwatch
        ..stop()
        ..reset();
      flagMode = false;
      refreshBoard();
    });
  }

  Future<void> confirmExit() async {
    if (confirmingExit || saving) return;
    confirmingExit = true;
    stopwatch.stop();
    final l = AppLocalizations.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          game.status == GameStatus.won ? l.exitWonTitle : l.exitTitle,
        ),
        content: Text(l.exitBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.keepPlaying),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.leave),
          ),
        ],
      ),
    );
    confirmingExit = false;
    if (!mounted) return;
    if (leave == true) {
      Navigator.pop(context);
    } else if (game.status == GameStatus.playing) {
      stopwatch.start();
    }
  }

  Future<void> help() async {
    helpOpen = true;
    stopwatch.stop();
    await showPlayHelp(context);
    helpOpen = false;
    if (mounted && game.status == GameStatus.playing) stopwatch.start();
  }

  @override
  Widget build(BuildContext context) {
    final won = game.status == GameStatus.won;
    final lost = game.status == GameStatus.lost;
    final l = AppLocalizations.of(context);
    return PopScope<CloudPiece>(
      canPop:
          !saving &&
          (game.status == GameStatus.ready || game.status == GameStatus.lost),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) confirmExit();
      },
      child: Scaffold(
        body: SkyBackground(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 24, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: l.backToSky,
                        onPressed: saving
                            ? null
                            : () => Navigator.maybePop(context),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Chip(
                            label: Text(
                              l.difficultyBadge(
                                game.difficulty.index + 1,
                                l.difficulty(game.difficulty.name),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: l.howToPlay,
                        onPressed: help,
                        icon: const Icon(Icons.help_outline, size: 21),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 26),
                    child: Column(
                      children: [
                        const SizedBox(height: 24),
                        Text(
                          won
                              ? l.wonTitle
                              : lost
                              ? l.lostTitle
                              : game.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 27,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          won
                              ? l.wonBody
                              : lost
                              ? l.lostBody
                              : l.playBody,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: mutedInk, fontSize: 14),
                        ),
                        const SizedBox(height: 30),
                        Wrap(
                          alignment: WrapAlignment.spaceEvenly,
                          spacing: 24,
                          runSpacing: 16,
                          children: [
                            _Stat(
                              Icons.flag_outlined,
                              '${max(0, game.mineCount - game.flagged.length)}',
                              l.minesLeft,
                            ),
                            ValueListenableBuilder(
                              valueListenable: clock,
                              builder: (_, seconds, _) => _Stat(
                                Icons.timer_outlined,
                                clockLabel(seconds),
                                l.timeSpent,
                              ),
                            ),
                            _Stat(
                              Icons.grid_view_rounded,
                              '${game.opened.length}/${game.safeCount}',
                              l.openedCells,
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final width = min(constraints.maxWidth, 380.0);
                            // The same widget is skipped when the page rebuilds.
                            if (width == boardWidth) return board!;
                            boardWidth = width;
                            return board = SizedBox(
                              width: width,
                              height:
                                  width * game.shape.rows / game.shape.columns +
                                  28,
                              child: InteractiveViewer(
                                minScale: 1,
                                maxScale: 2.5,
                                boundaryMargin: const EdgeInsets.all(40),
                                child: Center(
                                  child: SizedBox(
                                    width: width,
                                    height:
                                        width *
                                        game.shape.rows /
                                        game.shape.columns,
                                    child: GridView.builder(
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      padding: EdgeInsets.zero,
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: game.shape.columns,
                                          ),
                                      itemCount:
                                          game.shape.columns * game.shape.rows,
                                      itemBuilder: (context, i) =>
                                          game.shape.cells.contains(i)
                                          ? ValueListenableBuilder(
                                              valueListenable: cells[i]!,
                                              builder: (context, look, _) =>
                                                  _cell(context, i, look),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 18),
                        if (!game.finished) ...[
                          SegmentedButton<bool>(
                            direction:
                                MediaQuery.sizeOf(context).width < 360 ||
                                    MediaQuery.textScalerOf(context).scale(14) >
                                        17
                                ? Axis.vertical
                                : Axis.horizontal,
                            segments: [
                              ButtonSegment(
                                value: false,
                                icon: const Icon(Icons.touch_app_outlined),
                                label: Text(l.openCell),
                              ),
                              ButtonSegment(
                                value: true,
                                icon: const Icon(Icons.flag_outlined),
                                label: Text(l.placeFlag),
                              ),
                            ],
                            selected: {flagMode},
                            onSelectionChanged: (selection) =>
                                setState(() => flagMode = selection.first),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            l.firstCellHint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              color: mutedInk,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l.zoomHint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              color: mutedInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (game.finished)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(26, 20, 26, 22),
                    child: PrimaryButton(
                      label: won
                          ? (saving ? l.keepingCloud : l.placeInMySky)
                          : l.tryAgain,
                      icon: won ? Icons.add_rounded : Icons.refresh_rounded,
                      onPressed: saving
                          ? null
                          : won
                          ? collect
                          : retry,
                    ),
                  ),
                if (!game.finished)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20, top: 14),
                    child: Eyebrow(l.playEyebrow),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(BuildContext context, int i, _Look look) {
    final (:open, :flag, :mine, :exploded, :count, :finished, :won) = look;
    final colors = [
      ink,
      const Color(0xFF3675A2),
      const Color(0xFF48866D),
      accent,
      const Color(0xFF7863A2),
    ];
    final row = i ~/ game.shape.columns + 1, col = i % game.shape.columns + 1;
    final l = AppLocalizations.of(context);
    final description = mine
        ? l.cellMine
        : flag
        ? l.cellFlag
        : open
        ? l.cellOpen(count)
        : l.cellClosed;
    return Semantics(
      label: l.cellSemantics(row, col, description),
      button: !open && !finished,
      child: GestureDetector(
        key: ValueKey('cell-$i'),
        onTap: () => interact(i),
        onLongPress: () => interact(i, flag: true),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.all(1.2),
          decoration: BoxDecoration(
            color: exploded
                ? const Color(0xFFE9AC91)
                : open
                ? Colors.white.withValues(alpha: .42)
                : Colors.white.withValues(alpha: .93),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: open
                  ? Colors.white.withValues(alpha: .32)
                  : const Color(0xFFB8CEDF),
              width: .7,
            ),
          ),
          alignment: Alignment.center,
          child: mine
              ? Icon(
                  won ? Icons.flag_rounded : Icons.bolt_rounded,
                  size: 19,
                  color: accent,
                )
              : flag
              ? const Icon(Icons.flag_rounded, size: 19, color: accent)
              : open && count > 0
              ? Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors[min(count, 4)],
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.value, this.label);
  final IconData icon;
  final String value, label;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: mutedInk),
          const SizedBox(width: 7),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(color: mutedInk, fontSize: 11)),
    ],
  );
}
