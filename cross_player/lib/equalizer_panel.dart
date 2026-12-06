import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'player_controller.dart';

class EqualizerPanel extends StatelessWidget {
  const EqualizerPanel({super.key, required this.player});

  final PlayerController player;

  static const _presets = <String, List<double>>{
    'Нейтральный': [0, 0, 0, 0, 0],
    'Техно': [5, 3, 0, 2, 4],
    'Хаус': [4, 2, -1, 2, 3],
    'Хип-хоп': [6, 4, 0, 1, 3],
    'Рок': [4, 2, -1, 3, 4],
    'Голос': [-3, -1, 4, 3, 0],
  };

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final selected = _presets.entries.where(
              (preset) => listEquals(preset.value, player.equalizerGains),
            );
            final activePreset = selected.isEmpty ? null : selected.first.key;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Эквалайзер',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontFamily: 'Tektur',
                            fontWeight: FontWeight.w600,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Закрыть эквалайзер',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    children: [
                      Text(
                        'Пресеты',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final entry in _presets.entries)
                            ChoiceChip(
                              label: Text(entry.key),
                              selected: entry.key == activePreset,
                              onSelected: (_) =>
                                  player.setEqualizerGains(entry.value),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      for (
                        var index = 0;
                        index < player.equalizerFrequencies.length;
                        index++
                      )
                        _BandControl(
                          frequency: player.equalizerFrequencies[index],
                          gain: player.equalizerGains[index],
                          onChanged: (value) {
                            final gains = List<double>.of(
                              player.equalizerGains,
                            );
                            gains[index] = value;
                            player.setEqualizerGains(gains);
                          },
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BandControl extends StatelessWidget {
  const _BandControl({
    required this.frequency,
    required this.gain,
    required this.onChanged,
  });

  final int frequency;
  final double gain;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = frequency >= 1000
        ? '${frequency ~/ 1000} кГц'
        : '$frequency Гц';
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          SizedBox(
            width: 60,
            child: Text(label, style: TextStyle(color: colors.onSurface)),
          ),
          Expanded(
            child: Slider(
              value: gain.clamp(-8.0, 8.0).toDouble(),
              min: -8,
              max: 8,
              divisions: 32,
              label: '${gain.toStringAsFixed(1)} дБ',
              semanticFormatterCallback: (value) =>
                  '$label, ${value.toStringAsFixed(1)} дБ',
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 54,
            child: Text(
              '${gain > 0 ? '+' : ''}${gain.toStringAsFixed(1)} дБ',
              textAlign: TextAlign.end,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
