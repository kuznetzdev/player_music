import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_updates.dart';
import 'collections.dart';
import 'palette_button.dart';
import 'playback_art.dart';
import 'track_metadata.dart';
import 'view_options.dart';
import 'audio_service_handler.dart';
import 'palette_preferences.dart';
import 'player_controller.dart';
import 'library_panel.dart';
import 'library_storage.dart';
import 'player_themes.dart';
import 'equalizer_panel.dart';
import 'seek_bar.dart';
import 'signal_artwork.dart';
import 'transport_controls.dart';
import 'windows_updates.dart';

enum _ImportAction { files, folder }

class _VolnaIcon extends StatelessWidget {
  const _VolnaIcon({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/volna_icon.png',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({
    required this.action,
    required this.onAction,
    required this.onDismiss,
    required this.status,
    this.progress,
  });

  final String action;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;
  final String status;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updateAction = FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: onAction,
      child: Text(action),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth <
                420 * MediaQuery.textScalerOf(context).scale(14) / 14;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const _VolnaIcon(size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Semantics(
                        liveRegion: progress == null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Доступно обновление',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              status,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!compact && progress == null) ...[
                      const SizedBox(width: 8),
                      updateAction,
                    ],
                    IconButton(
                      tooltip: 'Скрыть до следующего запуска',
                      onPressed: onDismiss,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                if (progress case final value?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(48, 4, 8, 8),
                    child: LinearProgressIndicator(
                      value: value,
                      semanticsLabel: 'Подготовка обновления',
                    ),
                  )
                else if (compact)
                  Padding(
                    padding: const EdgeInsets.only(left: 48, top: 8),
                    child: updateAction,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows && await launchPreparedWindowsUpdate()) exit(0);
  if (Platform.isAndroid) {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    late final SoLoudAudioHandler handler;
    final androidPlayer = PlayerController(
      libraryStorage: LibraryStorage(),
      requestAudioFocus: () => handler.requestAudioFocus(),
      releaseAudioFocus: () => session.setActive(false),
    );
    await AudioService.init(
      builder: () => handler = SoLoudAudioHandler(androidPlayer, session),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'dev.kuznetz.volna.playback',
        androidNotificationChannelName: 'Воспроизведение',
        androidNotificationIcon: 'drawable/volna_notification',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
      ),
    );
    unawaited(androidPlayer.restoreLibrary());
    runApp(
      WaveApp(
        playerController: androidPlayer,
        initialPalette: await loadPlayerPalette(),
        loadUpdate: checkForAppUpdate,
      ),
    );
    return;
  }
  final playerController = PlayerController(libraryStorage: LibraryStorage());
  unawaited(playerController.restoreLibrary());
  runApp(
    WaveApp(
      playerController: playerController,
      initialPalette: await loadPlayerPalette(),
      loadUpdate: checkForAppUpdate,
    ),
  );
  if (Platform.isWindows) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(markRunningWindowsUpdateReady());
    });
  }
}

class WaveApp extends StatefulWidget {
  const WaveApp({
    super.key,
    this.initialPalette = PlayerPalette.neon,
    this.loadUpdate,
    this.playerController,
  });

  final PlayerPalette initialPalette;
  final Future<AppUpdate?> Function()? loadUpdate;
  final PlayerController? playerController;

  @override
  State<WaveApp> createState() => _WaveAppState();
}

class _WaveAppState extends State<WaveApp> {
  final _options = ViewOptions();

  @override
  void initState() {
    super.initState();
    if (widget.playerController != null) unawaited(_options.load());
  }

  @override
  void dispose() {
    _options.dispose();
    super.dispose();
  }

  late PlayerPalette _palette = widget.initialPalette;

  void _selectPalette(PlayerPalette palette) {
    if (_palette == palette) return;
    setState(() => _palette = palette);
    unawaited(savePlayerPalette(palette));
  }

  @override
  Widget build(BuildContext context) {
    final followsSystem = _palette == PlayerPalette.system;
    return MaterialApp(
      title: 'Волна',
      builder: (context, child) => ListenableBuilder(
        listenable: _options,
        builder: (context, _) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations:
                !_options.motion || MediaQuery.disableAnimationsOf(context),
          ),
          child: child!,
        ),
      ),
      debugShowCheckedModeBanner: false,
      theme: followsSystem ? PlayerPalette.porcelain.theme : _palette.theme,
      darkTheme: followsSystem ? PlayerPalette.neon.theme : null,
      themeMode: followsSystem ? ThemeMode.system : ThemeMode.light,
      themeAnimationDuration:
          MediaQuery.maybeDisableAnimationsOf(context) == true
          ? Duration.zero
          : const Duration(milliseconds: 180),
      home: PlayerScreen(
        options: _options,
        controller: widget.playerController,
        palette: _palette,
        onPaletteSelected: _selectPalette,
        loadUpdate: widget.loadUpdate,
      ),
    );
  }
}

class PlayerScreen extends StatefulWidget {
  final ViewOptions options;
  const PlayerScreen({
    required this.options,
    super.key,
    required this.palette,
    required this.onPaletteSelected,
    this.loadUpdate,
    this.controller,
  });

  final PlayerPalette palette;
  final ValueChanged<PlayerPalette> onPaletteSelected;
  final Future<AppUpdate?> Function()? loadUpdate;
  final PlayerController? controller;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  final _collections = MusicCollections();
  final _scroll = ScrollController();
  bool _mini = false;
  bool _ready = false;
  String? _metadataPath;
  TrackMetadata _metadata = const TrackMetadata();

  Future<void> _loadCollections() async {
    try {
      await _collections.load();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось открыть подборки. Перезапустите плеер.'),
          ),
        );
      }
    }
  }

  void _trackChanged() {
    final path = player.currentTrack?.path;
    if (_metadataPath == path) return;
    _metadataPath = path;
    _metadata = const TrackMetadata();
    if (path == null) return;
    readTrackMetadata(path).then((value) {
      if (mounted && path == _metadataPath) setState(() => _metadata = value);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(player.saveSession());
    }
  }

  void _onScroll() {
    final show = _scroll.offset > 295 && MediaQuery.sizeOf(context).width < 760;
    if (show != _mini) setState(() => _mini = show);
  }

  Future<void> _favorite(Track track) async {
    try {
      await _collections.toggleFavorite(track.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сохранить избранное')),
        );
      }
    }
  }

  Future<void> _sleep() async {
    final minutes = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                'Таймер сна',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            for (final value in [15, 30, 45, 60, 90])
              ListTile(
                title: Text('$value мин'),
                leading: const Icon(Icons.bedtime_outlined),
                onTap: () => Navigator.pop(context, value),
              ),
            if (player.sleepUntil != null)
              ListTile(
                title: const Text('Отключить таймер'),
                leading: const Icon(Icons.timer_off_outlined),
                onTap: () => Navigator.pop(context, 0),
              ),
          ],
        ),
      ),
    );
    if (!mounted || minutes == null) return;
    player.setSleepTimer(minutes == 0 ? null : Duration(minutes: minutes));
  }

  late final PlayerController player;
  final _queueScroll = ScrollController();
  final _queueSearch = TextEditingController();
  final _queueSearchFocus = FocusNode();
  List<int> _queueMatches = const [];
  String _queueMatchQuery = '';
  int _queueRevision = -1;
  bool _foldersOpen = false;
  final _libraryKey = GlobalKey();

  void _showLibrary(bool folders, {bool focusSearch = false}) {
    setState(() => _foldersOpen = folders);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _libraryKey.currentContext;
      if (!mounted || target == null) return;
      if (focusSearch) _queueSearchFocus.requestFocus();
      Scrollable.ensureVisible(
        target,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  ViewOptions get _view => widget.options;
  bool _signalSettingsOpen = false;
  AppUpdate? _availableUpdate;
  double? _updateProgress;
  bool _updateReady = false;
  bool _applyingUpdate = false;
  String? _updateError;

  ColorScheme get _colors => Theme.of(context).colorScheme;

  @override
  void initState() {
    super.initState();
    player = widget.controller ?? PlayerController();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    player.addListener(_trackChanged);
    _trackChanged();
    if (widget.controller != null) {
      unawaited(_loadCollections());
    } else {
      _ready = true;
    }
    final load = widget.loadUpdate;
    if (load != null) unawaited(_loadUpdate(load));
  }

  Future<void> _loadUpdate(Future<AppUpdate?> Function() load) async {
    final update = await load();
    if (!mounted || update == null) return;
    setState(() => _availableUpdate = update);
  }

  Future<void> _prepareUpdate(AppUpdate update) async {
    if (_updateProgress != null) return;
    setState(() {
      _updateProgress = 0;
      _updateError = null;
    });
    try {
      final cache = await getTemporaryDirectory();
      final asset = File(
        p.join(
          cache.path,
          'volna-updates',
          Platform.isWindows ? '${update.version}.zip' : 'update.apk',
        ),
      );
      await downloadAppUpdate(
        update,
        asset,
        onProgress: (progress) {
          if (!mounted ||
              (progress * 100).floor() ==
                  ((_updateProgress ?? 0) * 100).floor()) {
            return;
          }
          setState(() => _updateProgress = progress);
        },
      );
      if (Platform.isWindows) {
        try {
          await prepareWindowsUpdate(asset, update.version);
        } finally {
          await asset.delete();
        }
      }
      if (mounted) setState(() => _updateReady = true);
    } on Exception catch (error) {
      debugPrint('Ошибка подготовки обновления: ${error.runtimeType}');
      if (mounted) {
        setState(
          () => _updateError = 'Подготовка не удалась. Повторите попытку.',
        );
      }
    } finally {
      if (mounted) setState(() => _updateProgress = null);
    }
  }

  Future<void> _applyUpdate() async {
    if (_applyingUpdate) return;
    setState(() {
      _applyingUpdate = true;
      _updateError = null;
    });
    try {
      if (Platform.isWindows) {
        if (await launchPreparedWindowsUpdate()) exit(0);
        if (mounted) {
          setState(() {
            _updateReady = false;
            _updateError = 'Запуск обновления не удался. Повторите подготовку.';
          });
        }
      } else {
        final result = await const MethodChannel('volna/update_install')
            .invokeMethod<String>('install');
        if (result == 'permissionRequired' && mounted) {
          setState(
            () => _updateError =
                'Разрешите установку в настройках и вернитесь сюда.',
          );
        }
      }
    } on Exception catch (error) {
      debugPrint('Ошибка установки обновления: ${error.runtimeType}');
      if (mounted) {
        setState(
          () =>
              _updateError = 'Не удалось открыть установку. Повторите попытку.',
        );
      }
    } finally {
      if (mounted) setState(() => _applyingUpdate = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    player.removeListener(_trackChanged);
    _scroll.dispose();
    _collections.dispose();
    _queueScroll.dispose();
    _queueSearch.dispose();
    _queueSearchFocus.dispose();
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shortcuts = defaultTargetPlatform == TargetPlatform.windows;
    final background = Theme.of(context).scaffoldBackgroundColor;
    final dark = _colors.brightness == Brightness.dark;
    final overlay = dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    final screen = AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: background,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: _screen(shortcuts),
    );
    if (!shortcuts) return screen;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.space,
          control: true,
          includeRepeats: false,
        ): player.togglePlayback,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _showLibrary(false, focusSearch: true),
        const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
          control: true,
          includeRepeats: false,
        ): player.previous,
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          control: true,
          includeRepeats: false,
        ): player.next,
        const SingleActivator(
          LogicalKeyboardKey.keyO,
          control: true,
          includeRepeats: false,
        ): player.pickFiles,
        const SingleActivator(
          LogicalKeyboardKey.keyO,
          control: true,
          shift: true,
          includeRepeats: false,
        ): player.pickFolder,
      },
      child: Focus(autofocus: true, skipTraversal: true, child: screen),
    );
  }

  Widget _screen(bool shortcuts) => Scaffold(
    bottomNavigationBar: !_mini
        ? null
        : ListenableBuilder(
            listenable: player,
            builder: (context, _) {
              final track = player.currentTrack;
              if (track == null) return const SizedBox.shrink();
              return Material(
                color: _colors.surfaceContainerHigh,
                child: SafeArea(
                  top: false,
                  child: ListTile(
                    onTap: () => _scroll.animateTo(
                      0,
                      duration: Duration(
                        milliseconds: MediaQuery.disableAnimationsOf(context)
                            ? 1
                            : 250,
                      ),
                      curve: Curves.easeOut,
                    ),
                    leading: Icon(
                      Icons.keyboard_arrow_up_rounded,
                      color: _colors.primary,
                    ),
                    title: Text(
                      _metadata.title ?? p.basenameWithoutExtension(track.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: player.isPlaying ? 'Пауза' : 'Воспроизвести',
                          onPressed: player.togglePlayback,
                          icon: Icon(
                            player.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Следующий трек',
                          onPressed: player.hasNext ? player.next : null,
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          final artworkHeight = (constraints.maxHeight * (wide ? .44 : .31))
              .clamp(140.0, wide ? 320.0 : 284.0)
              .toDouble();
          final queueHeight = (constraints.maxHeight - 140)
              .clamp(290.0, 532.0)
              .toDouble();
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1192),
              child: SingleChildScrollView(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(
                  wide ? 34 : 16,
                  wide ? 26 : 16,
                  wide ? 34 : 16,
                  24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(shortcuts: shortcuts, wide: wide),
                    SizedBox(height: wide ? 21 : 15),

                    AnimatedSize(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      alignment: Alignment.topCenter,
                      curve: Curves.easeOutCubic,
                      child: switch (_availableUpdate) {
                        final update? => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _UpdateBanner(
                            action: _updateReady
                                ? (Platform.isWindows
                                      ? 'Перезапустить'
                                      : 'Установить')
                                : 'Обновить',
                            status:
                                _updateError ??
                                switch (_updateProgress) {
                                  1 => 'Проверяем пакет…',
                                  final progress? =>
                                    'Загружаем в фоне · ${(progress * 100).floor()}%',
                                  null when _updateReady =>
                                    'Версия ${update.version} готова к установке',
                                  null => 'Версия ${update.version}',
                                },
                            progress: _updateProgress,
                            onAction: _updateProgress != null || _applyingUpdate
                                ? null
                                : _updateReady
                                ? _applyUpdate
                                : () => _prepareUpdate(update),
                            onDismiss:
                                _updateProgress != null || _applyingUpdate
                                ? null
                                : () => setState(() => _availableUpdate = null),
                          ),
                        ),
                        null => const SizedBox.shrink(),
                      },
                    ),
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        player,
                        _collections,
                        _view,
                      ]),
                      builder: (context, _) {
                        final nowPlaying = _nowPlaying(
                          shortcuts: shortcuts,
                          wide: wide,
                          artworkHeight: artworkHeight,
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (player.error case final error?) ...[
                              _error(error),
                              const SizedBox(height: 12),
                            ],
                            if (wide)
                              Stack(
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(flex: 15, child: nowPlaying),
                                      const SizedBox(width: 1),
                                      Expanded(
                                        flex: 9,
                                        child: _queue(height: queueHeight),
                                      ),
                                    ],
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: Row(
                                        children: [
                                          const Spacer(flex: 15),
                                          VerticalDivider(
                                            width: 1,
                                            color: _colors.outlineVariant,
                                          ),
                                          const Spacer(flex: 9),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else ...[
                              nowPlaying,
                              const SizedBox(height: 24),

                              _queue(
                                height:
                                    _foldersOpen || player.tracks.length > 10
                                    ? queueHeight
                                    : null,
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Future<void> _showSignalSettings({required bool wide}) async {
    if (wide) {
      setState(() => _signalSettingsOpen = !_signalSettingsOpen);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      backgroundColor: _colors.surfaceContainerHigh,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * .8),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              16 + MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Настроить визуализацию',
                        style: Theme.of(sheetContext).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Закрыть',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                StatefulBuilder(
                  builder: (_, refresh) => _signalSettings(refresh: refresh),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _header({required bool shortcuts, required bool wide}) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: wide ? 12 : 8,
    runSpacing: 12,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.graphic_eq_rounded,
            color: _colors.primary,
            size: wide ? 40 : 32,
          ),
          SizedBox(width: wide ? 10 : 7),
          Text(
            'Волна',
            style: TextStyle(
              color: _colors.onSurface,

              fontSize: wide ? 27 : 23,
              fontWeight: FontWeight.w700,
              letterSpacing: -.4,
            ),
          ),
        ],
      ),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          PaletteButton(
            palette: widget.palette,
            onSelected: widget.onPaletteSelected,
          ),
          IconButton(
            tooltip: 'Мои папки',
            onPressed: () => _showLibrary(true),
            icon: const Icon(Icons.folder_open_rounded),
          ),
          Tooltip(
            message: shortcuts
                ? 'Добавить файлы (Ctrl+O) или папку (Ctrl+Shift+O)'
                : 'Добавить файлы или папку',
            child: PopupMenuButton<_ImportAction>(
              tooltip: 'Добавить музыку',
              onSelected: (action) => switch (action) {
                _ImportAction.files => player.pickFiles(),
                _ImportAction.folder => player.pickFolder(),
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _ImportAction.files,
                  child: const ListTile(
                    leading: Icon(Icons.audio_file_outlined),
                    title: Text('Добавить файлы'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: _ImportAction.folder,
                  child: const ListTile(
                    leading: Icon(Icons.folder_open_outlined),
                    title: Text('Добавить папку'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
              child: Container(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                decoration: BoxDecoration(
                  color: _colors.primary,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(
                  Icons.add_rounded,
                  color: _colors.onPrimary,
                  size: 26,
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _error(String message) => MaterialBanner(
    content: Text(message),
    backgroundColor: _colors.surfaceContainerHigh,
    leading: Icon(Icons.info_outline, color: _colors.error),
    actions: [
      TextButton(onPressed: player.clearError, child: const Text('Закрыть')),
    ],
  );

  Widget _nowPlaying({
    required bool shortcuts,
    required bool wide,
    required double artworkHeight,
  }) {
    final track = player.currentTrack;
    final isPlaying = player.isPlaying;
    final finished =
        player.duration > Duration.zero && player.position >= player.duration;
    final credits = [_metadata.artist, _metadata.album].nonNulls.join(' · ');
    final status = player.requestedTrackIndex != null
        ? 'Открывается выбранный трек'
        : track == null
        ? 'Добавьте музыку с устройства'
        : credits.isNotEmpty
        ? credits
        : isPlaying
        ? 'Воспроизводится'
        : finished
        ? 'Трек завершён'
        : 'На паузе';

    return Padding(
      padding: EdgeInsets.all(wide ? 12 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: SizedBox(
              height: artworkHeight,
              child: PlaybackArt(
                player: player,
                options: _view,
                metadata: _metadata,
                settings: () => _showSignalSettings(wide: wide),
              ),
            ),
          ),
          if (wide)
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              curve: Curves.easeOutCubic,
              child: _signalSettingsOpen
                  ? _signalSettings()
                  : const SizedBox.shrink(),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              wide ? 14 : 2,
              wide ? 20 : 16,
              wide ? 14 : 2,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _trackName(track, wide: wide),
                          const SizedBox(height: 4),
                          Text(
                            status,
                            style: TextStyle(
                              color: isPlaying
                                  ? _colors.primary
                                  : _colors.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (track == null)
                      FilledButton.icon(
                        onPressed: player.pickFolder,
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: const Text("Папка"),
                      ),
                    const SizedBox(width: 8),
                    if (track != null) ...[
                      IconButton(
                        tooltip: _collections.isFavorite(track.path)
                            ? 'Убрать из избранного'
                            : 'В избранное',
                        onPressed: _ready ? () => _favorite(track) : null,
                        icon: Icon(
                          _collections.isFavorite(track.path)
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: _colors.primary,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Действия с треком',
                        onPressed: _ready
                            ? () => showTrackMenu(
                                context,
                                player,
                                _collections,
                                track,
                              )
                            : null,
                        icon: const Icon(Icons.more_horiz_rounded),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                SeekBar(
                  key: ValueKey(player.currentTrack ?? player),
                  position: player.position,
                  duration: player.duration,
                  onSeek: player.seek,
                ),
                const SizedBox(height: 12),
                TransportControls(
                  shortcuts: shortcuts,
                  playing: isPlaying,
                  onToggle: track != null ? player.togglePlayback : null,
                  onPrevious: player.hasPrevious ? player.previous : null,
                  onNext: player.hasNext ? player.next : null,
                  repeat: player.repeatMode,
                  onRepeat: player.cycleRepeatMode,
                  shuffleEnabled: player.shuffleEnabled,
                  onShuffle: player.toggleShuffle,
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: _ready
                          ? () => showCollections(context, player, _collections)
                          : null,
                      icon: const Icon(Icons.library_music_rounded),
                      label: const Text('Подборки'),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Таймер сна',
                          onPressed: _sleep,
                          icon: Icon(
                            player.sleepUntil == null
                                ? Icons.bedtime_outlined
                                : Icons.bedtime_rounded,
                            color: player.sleepUntil == null
                                ? null
                                : _colors.primary,
                          ),
                        ),
                        VolumeButton(
                          volume: player.volume,
                          onVolumeChanged: player.setVolume,
                        ),
                        IconButton(
                          tooltip: 'Эквалайзер',
                          onPressed: _showEqualizer,
                          icon: const Icon(Icons.equalizer_rounded),
                        ),
                      ],
                    ),
                  ],
                ),
                if (player.sleepUntil case final until?)
                  TextButton(
                    onPressed: _sleep,
                    child: Text(
                      'Пауза в ${TimeOfDay.fromDateTime(until).format(context)} · Изменить',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _signalSettings({StateSetter? refresh}) {
    void change(VoidCallback update) {
      _view.change(update);
      refresh?.call(() {});
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Режим'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 2,
              children: [
                for (final shape in SignalShape.values)
                  ChoiceChip(
                    label: Text(switch (shape) {
                      SignalShape.spectrum => 'Спектр',
                      SignalShape.spectrogram => 'Спектрограмма',
                      SignalShape.ring => 'Кольцо',
                    }),
                    selected: _view.shape == shape,
                    onSelected: (_) => change(() => _view.shape = shape),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('Интенсивность')),
                Text('${(_view.intensity * 100).round()}%'),
              ],
            ),
            Slider(
              value: _view.intensity,
              divisions: 20,
              semanticFormatterCallback: (value) =>
                  'Интенсивность визуализации, ${(value * 100).round()}%',
              onChanged: (value) {
                _view.change(() => _view.intensity = value, save: false);
                refresh?.call(() {});
              },
              onChangeEnd: (value) => change(() => _view.intensity = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Показывать обложки'),
              subtitle: const Text('Если у трека есть обложка'),
              value: _view.cover,
              onChanged: (v) => change(() => _view.cover = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Анимации'),
              value: _view.motion,
              onChanged: (v) => change(() => _view.motion = v),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEqualizer() async {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    if (narrow) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (context) => FractionallySizedBox(
          heightFactor: .9,
          child: EqualizerPanel(player: player),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
            child: EqualizerPanel(player: player),
          ),
        ),
      );
    }
  }

  Widget _trackName(Track? track, {required bool wide}) {
    final title = track == null
        ? 'Ваша музыка'
        : _metadata.title ?? p.basenameWithoutExtension(track.name);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: title,
      liveRegion: true,
      excludeSemantics: true,
      child: AnimatedSwitcher(
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [...previous, ?current],
        ),
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 190),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, .08),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: Text(
          title,
          key: ValueKey(track?.path),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: _colors.onSurface,

            fontSize: wide ? 32 : 26,

            height: 1.16,
            fontWeight: FontWeight.w600,
            letterSpacing: -.7,
          ),
        ),
      ),
    );
  }

  Widget _queue({double? height}) {
    final tracks = player.tracks;
    final query = normalizeQueueSearch(_queueSearch.text);
    if (_queueMatchQuery != query || _queueRevision != player.libraryRevision) {
      _queueMatchQuery = query;
      _queueRevision = player.libraryRevision;
      _queueMatches = query.isEmpty
          ? const []
          : queueSearchIndices(tracks, query);
    }
    final visibleCount = query.isEmpty ? tracks.length : _queueMatches.length;
    Widget row(int visibleIndex) {
      final index = query.isEmpty ? visibleIndex : _queueMatches[visibleIndex];
      return _queueRow(index, tracks[index]);
    }

    Widget tab(String label, bool folders) {
      final selected = _foldersOpen == folders;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            onPressed: () => setState(() => _foldersOpen = folders),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              backgroundColor: selected
                  ? _colors.primaryContainer
                  : Colors.transparent,
              foregroundColor: selected
                  ? _colors.onPrimaryContainer
                  : _colors.onSurfaceVariant,
            ),
            child: Text(label, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    final heading = Container(
      key: _libraryKey,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          tab(
            query.isEmpty
                ? 'Треки · ${tracks.length}'
                : 'Найдено · $visibleCount',
            false,
          ),
          tab('Папки · ${player.libraryFolders.length}', true),
        ],
      ),
    );
    if (_foldersOpen) {
      return SizedBox(
        height: height ?? 420,
        child: Column(
          children: [
            heading,
            Expanded(
              child: LibraryPanel(
                player: player,
                row: (i) => _queueRow(i, tracks[i]),
              ),
            ),
          ],
        ),
      );
    }
    final content = tracks.isEmpty
        ? const _EmptyQueue()
        : query.isNotEmpty && _queueMatches.isEmpty
        ? const _NoQueueSearchResults()
        : height == null
        ? Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
            child: Column(
              children: [
                for (var index = 0; index < visibleCount; index++) row(index),
              ],
            ),
          )
        : Scrollbar(
            controller: _queueScroll,
            child: ListView.builder(
              controller: _queueScroll,
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
              itemCount: visibleCount,
              itemBuilder: (context, index) => row(index),
            ),
          );

    return SizedBox(
      height: height,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          if (player.libraryBusy) const LinearProgressIndicator(),
          if (tracks.isNotEmpty) _queueSearchField(),
          if (height == null) content else Expanded(child: content),
        ],
      ),
    );
  }

  Widget _queueSearchField() => Padding(
    padding: const EdgeInsets.fromLTRB(0, 12, 0, 2),
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _clearQueueSearch,
      },
      child: TextField(
        controller: _queueSearch,
        focusNode: _queueSearchFocus,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Поиск по трекам',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _queueSearch.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Очистить поиск',
                  icon: const Icon(Icons.clear),
                  onPressed: _clearQueueSearch,
                ),
          isDense: true,
          filled: true,
          fillColor: _colors.surfaceContainerHigh,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: _colors.primary, width: 2),
          ),
        ),
      ),
    ),
  );

  void _clearQueueSearch() {
    if (_queueSearch.text.isNotEmpty) {
      _queueSearch.clear();
      setState(() {});
    }
    _queueSearchFocus.unfocus();
  }

  Widget _queueRow(int index, Track track) {
    final selected = index == player.currentIndex;
    final pending = index == player.requestedTrackIndex;
    final showPlaying = selected && player.isPlaying;
    final tileShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    return Semantics(
      selected: selected || pending,
      value: pending ? 'Открывается' : null,
      child: Material(
        color: pending
            ? _colors.secondaryContainer
            : selected
            ? _colors.primaryContainer
            : Colors.transparent,
        shape: tileShape,
        child: ListTile(
          minTileHeight: 50,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: SizedBox(
            width: 24,
            child: pending
                ? Icon(
                    Icons.more_horiz_rounded,
                    size: 20,
                    color: _colors.onSecondaryContainer,
                  )
                : selected
                ? Icon(
                    showPlaying
                        ? Icons.graphic_eq_rounded
                        : Icons.play_arrow_rounded,
                    size: 20,
                    color: _colors.onPrimaryContainer,
                  )
                : Center(
                    child: Text(
                      '${index + 1}',
                      style: TextStyle(
                        color: _colors.onSurfaceVariant,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
          ),
          selected: selected || pending,
          selectedColor: pending
              ? _colors.onSecondaryContainer
              : _colors.onPrimaryContainer,
          textColor: _colors.onSurface,
          shape: tileShape,
          title: Tooltip(
            message: track.name,
            excludeFromSemantics: true,
            child: Text(
              track.name,
              style: selected || pending
                  ? const TextStyle(fontWeight: FontWeight.w600)
                  : null,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          trailing: IconButton(
            tooltip: 'Действия с треком',
            onPressed: _ready
                ? () => showTrackMenu(context, player, _collections, track)
                : null,
            icon: const Icon(Icons.more_horiz_rounded),
          ),
          onTap: () {
            if (player.customQueue) player.clearCollection();
            if (player.currentIndex == index) {
              player.togglePlayback();
            } else {
              player.playTrack(index);
            }
          },
        ),
      ),
    );
  }
}

final _queueSearchSeparators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

String normalizeQueueSearch(String value) => value
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(_queueSearchSeparators, ' ')
    .trim();

final _searchNames = Expando<String>();

String _searchName(Track track) =>
    _searchNames[track] ??= normalizeQueueSearch(track.name);

List<int> queueSearchIndices(List<Track> tracks, String normalizedQuery) {
  final words = normalizedQuery.split(' ');
  return [
    for (final (index, track) in tracks.indexed)
      if (normalizedQuery.isEmpty || words.every(_searchName(track).contains))
        index,
  ];
}

class _NoQueueSearchResults extends StatelessWidget {
  const _NoQueueSearchResults();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Text(
        'Ничего не найдено. Измените запрос или очистите поиск.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Добавьте музыку кнопкой «+» или подключите папку.',
              style: TextStyle(
                color: colors.onSurface,

                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
