import 'package:anx_reader/widgets/common/container/filled_container.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/page/iap_page.dart';
import 'package:anx_reader/page/settings_page/more_settings_page.dart';
import 'package:anx_reader/providers/iap.dart';
import 'package:anx_reader/service/iap/iap_service.dart';
import 'package:anx_reader/utils/env_var.dart';
import 'package:anx_reader/widgets/settings/about.dart';
import 'package:anx_reader/widgets/settings/theme_mode.dart';
import 'package:anx_reader/widgets/settings/webdav_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.controller});

  final ScrollController? controller;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final ScrollController _scrollController =
      widget.controller ?? ScrollController();
  Widget _panel(List<Widget> children) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: FilledContainer(
          child: Material(
            type: MaterialType.transparency,
            child: Column(children: children),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        controller: _scrollController,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 80),
          child: Column(
            children: [
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      L10n.of(context).navBarSettings,
                      style: Theme.of(context)
                          .textTheme
                          .headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
              _panel([
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 10, 16),
                  child: ChangeThemeMode(),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: webdavSwitch(context, setState, ref),
                ),
              ]),
              _panel([
                const MoreSettings(),
                if (EnvVar.enableInAppPurchase)
                  ListTile(
                    title: Text(L10n.of(context).iapPageTitle),
                    leading: const Icon(Icons.star_outline),
                    subtitle: Text(ref.watch(iapProvider).maybeWhen(
                          data: (state) => state.status.title(context),
                          orElse: () => L10n.of(context).iapStatusUnknown,
                        )),
                    onTap: () {
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (context) => const IAPPage()));
                    },
                  ),
                const About(),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
