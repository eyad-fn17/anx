import 'dart:async';
import 'dart:io';

import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/models/read_theme.dart';
import 'package:anx_reader/page/reading_page.dart';
import 'package:flutter/material.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

double _number(String key, double fallback) =>
    Prefs().prefs.getDouble(key) ?? fallback;

/// Sends the animation speed to the page. 0 means no motion.
void applyReaderMotion() {
  final reduced = Prefs().prefs.getBool('reduceMotion') ?? false;
  final scale = reduced ? 0 : _number('motionScale', 1);
  epubPlayerKey.currentState?.webViewController.execute(
    'window.anxMotion = $scale',
  );
}

/// Burn-in protection, a moving clock and an idle screensaver over the reader.
class ReaderAmbient extends StatefulWidget {
  const ReaderAmbient({super.key, required this.book, required this.child});

  final Book book;
  final Widget child;

  @override
  State<ReaderAmbient> createState() => _ReaderAmbientState();
}

class _ReaderAmbientState extends State<ReaderAmbient> {
  static const _shifts = [
    Offset.zero,
    Offset(1, 0),
    Offset(1, 1),
    Offset(0, 1),
    Offset(-1, 1),
    Offset(-1, 0),
    Offset(-1, -1),
    Offset(0, -1),
    Offset(1, -1),
  ];
  static const _clockSpots = [
    Alignment(-0.9, -0.97),
    Alignment(0.9, -0.97),
    Alignment(0.9, 0.97),
    Alignment(-0.9, 0.97),
  ];

  late final Timer _timer;
  int _seconds = 0;
  int _idle = 0;
  String _cfi = '';
  bool _saver = false;
  Future<List<Book>>? _shelf;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final cfi = epubPlayerKey.currentState?.cfi ?? '';
      // Turning a page with keys or buttons also counts as activity.
      if (cfi != _cfi) _idle = 0;
      _cfi = cfi;
      _seconds++;
      _idle++;
      final after = _number('saverMinutes', 0) * 60;
      final show = after > 0 &&
          _idle >= after &&
          ModalRoute.of(context)?.isCurrent == true;
      if (show && !_saver) _shelf = bookDao.selectNotDeleteBooks();
      final on = Prefs().prefs;
      if (show != _saver ||
          (show && _seconds % 30 == 0) ||
          (on.getBool('burnIn') ?? false) ||
          (on.getBool('ambientClock') ?? false)) {
        setState(() => _saver = show);
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _wake() {
    _idle = 0;
    if (_saver) setState(() => _saver = false);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = Prefs().prefs;
    final step = _number('burnInSeconds', 60).round().clamp(10, 600);
    final shift = prefs.getBool('burnIn') ?? false
        ? _shifts[(_seconds ~/ step) % _shifts.length] *
            _number('burnInPixels', 3)
        : Offset.zero;
    final theme = Prefs().readTheme;
    final color = Color(int.parse(theme.textColor, radix: 16));
    final time = TimeOfDay.now().format(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _wake(),
      onPointerHover: (_) => _wake(),
      child: ColoredBox(
        color: Color(int.parse(theme.backgroundColor, radix: 16)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.translate(offset: shift, child: widget.child),
            if (prefs.getBool('ambientClock') ?? false)
              IgnorePointer(
                child: AnimatedAlign(
                  duration: const Duration(seconds: 3),
                  alignment: _clockSpots[(_seconds ~/ 120) % 4],
                  child: Text(
                    time,
                    style: TextStyle(fontSize: 12, color: color.withAlpha(110)),
                  ),
                ),
              ),
            if (_saver) PointerInterceptor(child: _screensaver(time)),
          ],
        ),
      ),
    );
  }

  Widget _screensaver(String time) {
    final style = Prefs().prefs.getString('saverStyle') ?? 'cover';
    final progress = epubPlayerKey.currentState?.percentage ?? 0;
    Widget cover(Book book) => Image.file(
          File(book.coverFullPath),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) =>
              const Icon(Icons.book, color: Colors.white38, size: 48),
        );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _wake,
      child: ColoredBox(
        color: Colors.black,
        // Drifts so the screensaver itself cannot burn in.
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            32.0 + _seconds ~/ 30 % 5 * 4,
            48,
            48.0 - _seconds ~/ 30 % 5 * 4,
            32,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (style == 'cover')
                Flexible(child: cover(widget.book))
              else if (style == 'shelf')
                Flexible(
                  child: FutureBuilder<List<Book>>(
                    future: _shelf,
                    builder: (_, snapshot) => GridView.count(
                      crossAxisCount: 4,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 0.66,
                      children: [
                        for (final book
                            in (snapshot.data ?? const <Book>[]).take(12))
                          cover(book),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text(
                time,
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 48,
                  decoration: TextDecoration.none,
                ),
              ),
              Text(
                '${widget.book.title} · ${(progress * 100).round()}%',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white38,
                  fontSize: 14,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// AMOLED, screensaver and motion options.
class AmbientSettings extends StatefulWidget {
  const AmbientSettings({super.key});

  @override
  State<AmbientSettings> createState() => _AmbientSettingsState();
}

class _AmbientSettingsState extends State<AmbientSettings> {
  Widget _switch(String title, bool value, FutureOr<void> Function(bool) set) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        value: value,
        onChanged: (v) async {
          await set(v);
          if (mounted) setState(() {});
        },
      );

  Widget _slider(
    String title,
    String key,
    double fallback,
    double min,
    double max,
    int divisions,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$title: ${_number(key, fallback).toStringAsFixed(1)}'),
          Slider(
            min: min,
            max: max,
            divisions: divisions,
            value: _number(key, fallback).clamp(min, max),
            onChanged: (v) async {
              await Prefs().prefs.setDouble(key, v);
              applyReaderMotion();
              if (mounted) setState(() {});
            },
          ),
        ],
      );

  Future<void> _setAmoled(bool on) async {
    final prefs = Prefs().prefs;
    await prefs.setBool('amoled', on);
    ReadTheme theme;
    if (on) {
      await prefs.setString('beforeAmoled', Prefs().readTheme.toJson());
      Prefs().autoAdjustReadingTheme = false;
      Prefs().saveHideStatusBar(true);
      theme = ReadTheme(
        backgroundColor: 'FF000000',
        textColor: 'FFB8B8B8',
        backgroundImagePath: '',
      );
    } else {
      final old = prefs.getString('beforeAmoled');
      if (old == null) return;
      theme = ReadTheme.fromJson(old);
    }
    Prefs().saveReadThemeToPrefs(theme);
    epubPlayerKey.currentState?.changeTheme(theme);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = Prefs().prefs;
    bool flag(String key) => prefs.getBool(key) ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _switch('AMOLED black, no system bars', flag('amoled'), _setAmoled),
        _switch(
          'Burn-in protection (pixel shift)',
          flag('burnIn'),
          (v) => prefs.setBool('burnIn', v),
        ),
        if (flag('burnIn')) ...[
          _slider('Shift every (seconds)', 'burnInSeconds', 60, 10, 300, 29),
          _slider('Shift distance (px)', 'burnInPixels', 3, 1, 8, 7),
        ],
        _switch(
          'Moving clock',
          flag('ambientClock'),
          (v) => prefs.setBool('ambientClock', v),
        ),
        // Keep this below the screen timeout, or the screen sleeps first.
        _slider(
          'Screensaver after (minutes, 0 = off)',
          'saverMinutes',
          0,
          0,
          30,
          30,
        ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'cover', label: Text('Cover')),
            ButtonSegment(value: 'shelf', label: Text('Bookshelf')),
            ButtonSegment(value: 'clock', label: Text('Clock')),
          ],
          selected: {prefs.getString('saverStyle') ?? 'cover'},
          onSelectionChanged: (v) async {
            await prefs.setString('saverStyle', v.first);
            if (mounted) setState(() {});
          },
        ),
        _switch('Reduced motion', flag('reduceMotion'), (v) async {
          await prefs.setBool('reduceMotion', v);
          applyReaderMotion();
        }),
        _slider('Page animation duration (×)', 'motionScale', 1, 0.5, 2, 6),
      ],
    );
  }
}
