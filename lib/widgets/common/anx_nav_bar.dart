import 'package:flutter/material.dart';

/// The floating pill that switches between the app's main pages.
class AnxNavBar extends StatelessWidget {
  const AnxNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });

  final List<({IconData icon, String label})> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(34),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: ColoredBox(
          color: colors.surfaceContainer.withValues(alpha: .96),
          // The floating bar already keeps clear of the system gesture area.
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: NavigationBar(
              selectedIndex: index,
              onDestinationSelected: onTap,
              destinations: [
                for (final item in items)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    label: item.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
