import 'package:flutter/material.dart';

import 'player_controller.dart';

String countdown(Duration remaining) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = remaining.inHours;
  return '${hours > 0 ? '$hours:' : ''}${two(remaining.inMinutes % 60)}:${two(remaining.inSeconds % 60)}';
}

Future<void> showSleepTimer(BuildContext context, PlayerController player) {
  var minutes = ((player.sleepRemaining.value?.inSeconds ?? 1800) / 60)
      .ceil()
      .clamp(1, 180)
      .toInt();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: StatefulBuilder(
          builder: (context, refresh) {
            void change(int value) => refresh(() => minutes = value);
            void apply(Duration? value) {
              player.setSleepTimer(value);
              Navigator.pop(context);
            }

            return ValueListenableBuilder(
              valueListenable: player.sleepRemaining,
              builder: (context, remaining, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Таймер сна',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (remaining != null)
                    Text('Осталось ${countdown(remaining)}'),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Минус минута',
                        onPressed: minutes > 1
                            ? () => change(minutes - 1)
                            : null,
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$minutes мин',
                            style: Theme.of(context).textTheme.displaySmall,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Плюс минута',
                        onPressed: minutes < 180
                            ? () => change(minutes + 1)
                            : null,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                  Slider(
                    value: minutes.toDouble(),
                    min: 1,
                    max: 180,
                    divisions: 179,
                    semanticFormatterCallback: (v) => '${v.round()} мин',
                    onChanged: (v) => change(v.round()),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final n in [15, 30, 45, 60])
                        ChoiceChip(
                          showCheckmark: false,
                          label: Text('$n'),
                          selected: n == minutes,
                          onSelected: (_) => change(n),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.bedtime_outlined),
                      onPressed: () => apply(Duration(minutes: minutes)),
                      label: Text(
                        remaining == null ? 'Запустить' : 'Запустить заново',
                      ),
                    ),
                  ),
                  if (remaining != null)
                    TextButton(
                      onPressed: () => apply(null),
                      child: const Text('Отключить таймер'),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}
