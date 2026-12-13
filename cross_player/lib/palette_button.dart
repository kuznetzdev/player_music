import 'package:flutter/material.dart';

import 'player_themes.dart';

class PaletteButton extends StatelessWidget {
  const PaletteButton({
    super.key,
    required this.palette,
    required this.onSelected,
  });

  final PlayerPalette palette;
  final ValueChanged<PlayerPalette> onSelected;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Цветовая тема',
    onPressed: () async {
      final selected = await showModalBottomSheet<PlayerPalette>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => _PaletteSheet(selected: palette),
      );
      if (selected != null && selected != palette) onSelected(selected);
    },
    icon: const Icon(Icons.palette_outlined),
  );
}

class _PaletteSheet extends StatelessWidget {
  const _PaletteSheet({required this.selected});

  final PlayerPalette selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Цветовая тема', style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              Flexible(
                child: GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 2,
                  childAspectRatio: 2.35,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  children: [
                    for (final option in PlayerPalette.values)
                      _PaletteTile(
                        palette: option,
                        selected: option == selected,
                        onTap: () => Navigator.pop(context, option),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final PlayerPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = palette == PlayerPalette.system
        ? Theme.of(context).colorScheme
        : palette.theme.colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : scheme.outlineVariant,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [scheme.primary, scheme.secondary],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    palette.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurface),
                  ),
                ),
                if (selected)
                  Icon(Icons.check_circle, size: 18, color: scheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
