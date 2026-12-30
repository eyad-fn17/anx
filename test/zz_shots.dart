import 'dart:io';

import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/main.dart';
import 'package:anx_reader/utils/color_scheme.dart';
import 'package:anx_reader/widgets/bookshelf/book_caption.dart';
import 'package:anx_reader/widgets/common/anx_nav_bar.dart';
import 'package:anx_reader/widgets/common/container/filled_container.dart';
import 'package:anx_reader/widgets/settings/settings_section.dart';
import 'package:anx_reader/widgets/settings/settings_tile.dart';
import 'package:anx_reader/widgets/settings/settings_title.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> font(String family, List<String> names) async {
  final dir = '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final loader = FontLoader(family);
  for (final n in names) {
    loader.addFont(File('$dir/$n')
        .readAsBytes()
        .then((b) => ByteData.view(b.buffer)));
  }
  await loader.load();
}

Widget shelf() => Scaffold(
      appBar: AppBar(title: const Text('Anx Reader'), actions: const [
        Icon(Icons.search),
        SizedBox(width: 16),
      ]),
      body: GridView.count(
        padding: const EdgeInsets.all(20),
        crossAxisCount: 3,
        childAspectRatio: .48,
        crossAxisSpacing: 18,
        mainAxisSpacing: 20,
        children: [
          for (final (i, t) in [
            'The Left Hand of Darkness',
            'Dune',
            'Middlemarch',
            'Kindred',
            'Solaris',
            'Persuasion'
          ].indexed)
            Column(children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.primaries[i * 2].shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              BookCaption(
                  title: t,
                  author: 'Author name',
                  progress: [0.4, 0.0, 1.0, 0.7, 0.1, 0.0][i]),
            ]),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.all(12),
        child: AnxNavBar(
          index: 0,
          onTap: (_) {},
          items: const [
            (icon: Icons.menu_book, label: 'Bookshelf'),
            (icon: Icons.show_chart, label: 'Statistics'),
            (icon: Icons.note, label: 'Notes'),
            (icon: Icons.settings, label: 'Settings'),
          ],
        ),
      ),
    );

Widget settings() => Scaffold(
      body: ListView(padding: const EdgeInsets.only(top: 24), children: [
        SettingsSection(title: const Text('Sync'), tiles: [
          SettingsTile.switchTile(
            leading: const Icon(Icons.sync),
            title: const Text('Auto sync'),
            initialValue: true,
            onToggle: (_) {},
          ),
          SettingsTile.navigation(
            leading: const Icon(Icons.history),
            title: const Text('Sync history'),
            description: const Text('Last synced today'),
            onPressed: (_) {},
          ),
        ]),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FilledContainer(
            child: Material(
              type: MaterialType.transparency,
              child: Column(children: [
                for (final (id, t, i) in const [
                  (0, 'Appearance', Icons.palette),
                  (1, 'Reading', Icons.book),
                ])
                  settingsTitle(
                    icon: Icon(i),
                    title: t,
                    isMobile: false,
                    id: id,
                    selectedIndex: 0,
                    setDetail: (_, _) {},
                    subPage: const SizedBox(),
                    subtitle: const ['Theme', 'language'],
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );

Widget controls() => Scaffold(
      appBar: AppBar(title: const Text('Controls')),
      floatingActionButton:
          FloatingActionButton(onPressed: () {}, child: const Icon(Icons.add)),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const TextField(
            decoration: InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'Search')),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(onPressed: () {}, child: const Text('Download')),
          OutlinedButton(onPressed: () {}, child: const Text('Cancel')),
          TextButton(onPressed: () {}, child: const Text('Clear')),
          const InputChip(label: Text('Fiction')),
        ]),
        Slider(value: .4, onChanged: (_) {}),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('This week: 90 of 150 minutes'),
                SizedBox(height: 10),
                LinearProgressIndicator(value: .6),
              ],
            ),
          ),
        ),
        const AlertDialog(
          insetPadding: EdgeInsets.only(top: 16),
          title: Text('Delete book?'),
          content: Text('This removes it from this device.'),
          actions: [TextButton(onPressed: null, child: Text('Delete'))],
        ),
      ]),
    );

void main() {
  for (final (name, dark, eink) in [
    ('light', false, false),
    ('dark', true, false),
    ('eink', false, true),
  ]) {
    testWidgets(name, (tester) async {
      SharedPreferences.setMockInitialValues({'eInkMode': eink});
      await Prefs().initPrefs();
      await tester.runAsync(() async {
        await font('Roboto', [
          'Roboto-Regular.ttf',
          'Roboto-Medium.ttf',
          'Roboto-Bold.ttf',
        ]);
        await font('MaterialIcons', ['MaterialIcons-Regular.otf']);
      });
      tester.view.physicalSize = const Size(1200, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue =
          dark ? Brightness.dark : Brightness.light;
      await tester.pumpWidget(Builder(
        builder: (context) => MaterialApp(
          navigatorKey: navigatorKey,
          debugShowCheckedModeBanner: false,
          theme: colorSchema(Prefs(), context, Brightness.light),
          home: Row(children: [
            Expanded(child: shelf()),
            const VerticalDivider(width: 2),
            Expanded(child: settings()),
            const VerticalDivider(width: 2),
            Expanded(child: controls()),
          ]),
        ),
      ));
      await tester.pump(const Duration(seconds: 1));
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
    });
  }
}
