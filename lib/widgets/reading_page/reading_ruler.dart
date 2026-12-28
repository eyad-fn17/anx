import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:flutter/material.dart';

/// A band that helps the eye keep its line. Touches pass through it; drag the
/// handle at the right edge to move it.
class ReadingRuler extends StatefulWidget {
  const ReadingRuler({super.key});

  @override
  State<ReadingRuler> createState() => _ReadingRulerState();
}

class _ReadingRulerState extends State<ReadingRuler> {
  static const _height = 40.0;
  double _y = Prefs().readingRulerY;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Prefs(),
      builder: (context, _) {
        if (!Prefs().readingRuler) return const SizedBox.shrink();
        final color = Theme.of(context).colorScheme.primary;
        return LayoutBuilder(
          builder: (context, box) {
            final top = _y * (box.maxHeight - _height);
            return Stack(
              children: [
                Positioned(
                  top: top,
                  left: 0,
                  right: 0,
                  height: _height,
                  child: IgnorePointer(
                    child: ColoredBox(color: color.withAlpha(40)),
                  ),
                ),
                Positioned(
                  top: top,
                  right: 0,
                  width: _height,
                  height: _height,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (d) => setState(() {
                      _y = (_y + d.delta.dy / (box.maxHeight - _height))
                          .clamp(0.0, 1.0);
                    }),
                    onVerticalDragEnd: (_) => Prefs().readingRulerY = _y,
                    child: Icon(Icons.drag_handle, color: color),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
