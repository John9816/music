import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/player/roaming_controller.dart';
import '../../widgets/glass.dart';
import '../profile/login_view.dart';
import '../settings/qishui_account_view.dart';
import '../player/player_view.dart';

Future<void> showMusicRoaming(BuildContext context,
    {bool openPlayer = true,
    String? initialMode,
    bool autoStart = false}) async {
  if (!context.read<AuthController>().isLoggedIn) {
    await Navigator.of(context)
        .push(buildAppRoute(context, (_) => const LoginView()));
    if (!context.mounted || !context.read<AuthController>().isLoggedIn) return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: Theme.of(context).platform != TargetPlatform.android,
      builder: (_) => RoamingView(
          openPlayer: openPlayer,
          initialMode: initialMode,
          autoStart: autoStart));
}

/// Home recommendations use the same feed as the picker, without opening it first.
Future<void> startMusicRoaming(BuildContext context, {String? modeId}) async {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  var auth = context.read<AuthController?>();
  if (auth?.isLoggedIn != true) {
    await Navigator.of(context)
        .push(buildAppRoute(context, (_) => const LoginView()));
    if (!context.mounted) return;
    auth = context.read<AuthController?>();
    if (auth?.isLoggedIn != true) return;
  }
  final controller = context.read<RoamingController?>();
  if (controller == null) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('音乐漫游暂不可用，请稍后重试')));
    return;
  }
  if (controller.loading) return;
  final generation = auth!.sessionGeneration;
  final page = ModalRoute.of(context);
  final root = Navigator.of(context, rootNavigator: true);
  final rootPage = _rootRoamingPageRoute(context, root);
  var started = controller.active &&
      controller.session.modeId == modeId &&
      controller.error == null;
  if (!started) {
    try {
      started = await controller.start(modeId: modeId);
    } catch (_) {
      /* Stay on the requesting page and report the source failure. */
    }
  }
  if (!context.mounted ||
      !root.mounted ||
      !identical(auth, context.read<AuthController?>()) ||
      !auth.isLoggedIn ||
      generation != auth.sessionGeneration ||
      !TickerMode.valuesOf(context).enabled ||
      page?.isCurrent != true ||
      rootPage?.isCurrent != true) {
    return;
  }
  if (!started) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(controller.error ?? '暂时无法开始漫游，请检查黑源授权后重试')));
    return;
  }
  root.push(
      buildPlayerRoute(reducedMotion: MediaQuery.disableAnimationsOf(context)));
}

ModalRoute<dynamic>? _rootRoamingPageRoute(
    BuildContext context, NavigatorState root) {
  var route = ModalRoute.of(context);
  context.visitAncestorElements((element) {
    if (element is StatefulElement && element.state is NavigatorState) {
      if (identical(element.state, root)) return false;
      route = ModalRoute.of(element) ?? route;
    }
    return true;
  });
  return route;
}

class RoamingView extends StatefulWidget {
  const RoamingView(
      {super.key,
      this.openPlayer = true,
      this.initialMode,
      this.autoStart = false});
  final bool openPlayer, autoStart;
  final String? initialMode;
  @override
  State<RoamingView> createState() => _RoamingViewState();
}

class _RoamingViewState extends State<RoamingView> {
  late final RoamingController _roaming;
  bool _loadingModes = true;
  String? _modeError;
  @override
  void initState() {
    super.initState();
    _roaming = context.read<RoamingController>();
    unawaited(_load());
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_start(widget.initialMode));
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loadingModes = true;
      _modeError = null;
    });
    try {
      await _roaming.loadModes();
    } catch (_) {
      if (mounted) _modeError = '场景暂不可用，请检查黑源授权后重试';
    }
    if (mounted) setState(() => _loadingModes = false);
  }

  Future<void> _start(String? mode) async {
    final started = await _roaming.start(modeId: mode);
    if (!mounted || !started) return;
    final root = Navigator.of(context, rootNavigator: true);
    final reduced = MediaQuery.disableAnimationsOf(context);
    root.pop();
    if (root.mounted && widget.openPlayer) {
      root.push(buildPlayerRoute(reducedMotion: reduced));
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: _roaming,
      builder: (context, _) => Theme.of(context).platform ==
              TargetPlatform.android
          ? _buildAndroidSheet(context)
          : SizedBox(
              height: MediaQuery.sizeOf(context).height * .78,
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: [
                    const Text('音乐漫游',
                        style: TextStyle(
                            fontSize: 28, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(_roaming.active
                        ? '正在漫游 · ${_roaming.modeName}'
                        : '跟随你的喜好，听见下一首。'),
                    const SizedBox(height: 20),
                    ListTile(
                        leading: const Icon(Icons.auto_awesome),
                        title: const Text('为你推荐'),
                        subtitle: const Text('使用已绑定黑源账号的个人推荐'),
                        trailing: const Icon(Icons.play_arrow_rounded),
                        onTap: _roaming.loading ? null : () => _start(null)),
                    if (_loadingModes || _roaming.loading)
                      const LinearProgressIndicator(),
                    if (_modeError != null || _roaming.error != null)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Column(children: [
                            Text(_roaming.error ?? _modeError!),
                            Wrap(spacing: 8, children: [
                              TextButton(
                                  onPressed: _loadingModes ? null : _load,
                                  child: const Text('重新加载')),
                              TextButton(
                                  onPressed: () => Navigator.of(context).push(
                                      buildAppRoute(context,
                                          (_) => const QishuiAccountView())),
                                  child: const Text('黑源账号')),
                              if (_roaming.active)
                                TextButton(
                                    onPressed: _roaming.loading
                                        ? null
                                        : _roaming.loadMore,
                                    child: const Text('重试续播')),
                            ]),
                          ])),
                    for (final group
                        in _roaming.modes.map((m) => m.group).toSet()) ...[
                      Padding(
                          padding: const EdgeInsets.fromLTRB(4, 18, 4, 12),
                          child: Text(group.isEmpty ? '选择场景' : group,
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w700))),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final mode
                            in _roaming.modes.where((m) => m.group == group))
                          ChoiceChip(
                              label: Text(mode.name),
                              selected: _roaming.active &&
                                  _roaming.session.modeId == mode.id,
                              onSelected: _roaming.loading
                                  ? null
                                  : (_) => _start(mode.id)),
                      ]),
                    ],
                    if (_roaming.active)
                      Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: OutlinedButton(
                              onPressed: () {
                                _roaming.stop();
                                Navigator.pop(context);
                              },
                              child: const Text('结束漫游，保留当前播放'))),
                  ])));

  Widget _buildAndroidSheet(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = _roaming.modes.map((mode) => mode.group).toSet();
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Row(children: [
                const Expanded(
                  child: Text('音乐漫游',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                ),
                GToolbarButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭音乐漫游',
                    onTap: () => Navigator.pop(context)),
              ]),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                children: [
                  Text('选一个场景，接着听。',
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 16),
                  GPressScale(
                    onTap: _roaming.loading ? null : () => _start(null),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 64),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        Icon(Icons.auto_awesome,
                            size: 23, color: scheme.primary),
                        const SizedBox(width: 12),
                        const Expanded(
                            child: Text('为你推荐',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500))),
                        Icon(Icons.play_arrow_rounded, color: scheme.onSurface),
                      ]),
                    ),
                  ),
                  if (_loadingModes || _roaming.loading)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: LinearProgressIndicator(),
                    ),
                  if (_modeError != null || _roaming.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_roaming.error ?? _modeError!,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant)),
                          Wrap(spacing: 8, children: [
                            TextButton(
                                onPressed: _loadingModes ? null : _load,
                                child: const Text('重新加载')),
                            TextButton(
                                onPressed: () => Navigator.of(context).push(
                                    buildAppRoute(context,
                                        (_) => const QishuiAccountView())),
                                child: const Text('管理账号')),
                            if (_roaming.active)
                              TextButton(
                                  onPressed: _roaming.loading
                                      ? null
                                      : _roaming.loadMore,
                                  child: const Text('重试续播')),
                          ]),
                        ],
                      ),
                    ),
                  for (final group in groups) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 20, bottom: 8),
                      child: Text(group.isEmpty ? '选择场景' : group,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurfaceVariant)),
                    ),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      for (final mode in _roaming.modes
                          .where((mode) => mode.group == group))
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: ChoiceChip(
                            avatar:
                                Icon(_sceneIcon(mode.name, mode.id), size: 18),
                            label: Text(mode.name),
                            selected: _roaming.active &&
                                _roaming.session.modeId == mode.id,
                            onSelected: _roaming.loading
                                ? null
                                : (_) => _start(mode.id),
                          ),
                        ),
                    ]),
                  ],
                ],
              ),
            ),
            if (_roaming.active)
              Container(
                padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    border: Border(
                        top: BorderSide(
                            color:
                                scheme.outlineVariant.withValues(alpha: .4)))),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('当前场景',
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant)),
                        const SizedBox(height: 3),
                        Text(_roaming.modeName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: () {
                      _roaming.stop();
                      Navigator.pop(context);
                    },
                    child: const Text('结束漫游'),
                  ),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

class RoamingSection extends StatefulWidget {
  const RoamingSection(
      {super.key, this.showHeading = true, this.compact = false});
  final bool showHeading, compact;
  @override
  State<RoamingSection> createState() => _RoamingSectionState();
}

class _RoamingSectionState extends State<RoamingSection> {
  int? _requestedGeneration;
  bool _starting = false;
  String? _startingMode;
  String? _startError;
  RoamingController? _startErrorController;
  String? _startControllerError;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthController?>();
    final controller = context.read<RoamingController?>();
    if (auth == null ||
        !auth.isLoggedIn ||
        _requestedGeneration != auth.sessionGeneration) {
      _clearStartError();
    }
    if (controller == null ||
        auth == null ||
        !auth.isLoggedIn ||
        _requestedGeneration == auth.sessionGeneration) {
      return;
    }
    _requestedGeneration = auth.sessionGeneration;
    _clearStartError();
    unawaited(controller.loadModes().catchError((Object _) {}));
  }

  void _clearStartError() {
    _startError = null;
    _startErrorController = null;
    _startControllerError = null;
  }

  ModalRoute<dynamic>? _rootPageRoute(NavigatorState root) =>
      _rootRoamingPageRoute(context, root);

  Future<void> _startScene(String? modeId) async {
    if (_starting) return;
    final controller = context.read<RoamingController?>();
    if (controller == null || controller.loading) return;
    setState(() {
      _starting = true;
      _startingMode = modeId;
      _clearStartError();
    });
    final auth = context.read<AuthController?>();
    if (auth == null || !auth.isLoggedIn) {
      await Navigator.of(context)
          .push(buildAppRoute(context, (_) => const LoginView()));
      if (!mounted) return;
    }
    final startAuth = context.read<AuthController?>();
    if (startAuth == null || !startAuth.isLoggedIn) {
      setState(() => _starting = false);
      return;
    }
    final startGeneration = startAuth.sessionGeneration;
    final pageRoute = ModalRoute.of(context);
    final root = Navigator.of(context, rootNavigator: true);
    final rootPageRoute = _rootPageRoute(root);
    var started = false;
    try {
      started = await controller.start(modeId: modeId);
    } catch (_) {
      // A failed start stays beside the scene that requested it.
    }
    if (!mounted) return;
    if (!identical(startAuth, context.read<AuthController?>()) ||
        !startAuth.isLoggedIn ||
        startGeneration != startAuth.sessionGeneration) {
      setState(() => _starting = false);
      return;
    }
    setState(() {
      _starting = false;
      _startError = started ? null : controller.error ?? '暂时无法开始漫游，请重试';
      _startErrorController = started ? null : controller;
      _startControllerError = started ? null : controller.error;
    });
    if (started &&
        root.mounted &&
        TickerMode.valuesOf(context).enabled &&
        pageRoute?.isCurrent == true &&
        rootPageRoute?.isCurrent == true &&
        identical(pageRoute, ModalRoute.of(context)) &&
        identical(rootPageRoute, _rootPageRoute(root)) &&
        identical(root, Navigator.of(context, rootNavigator: true))) {
      root.push(buildPlayerRoute(
          reducedMotion: MediaQuery.disableAnimationsOf(context)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<RoamingController?>();
    if (controller == null) return const SizedBox.shrink();
    if (_startError != null &&
        (!identical(controller, _startErrorController) ||
            controller.loading ||
            controller.active && controller.error == null ||
            controller.error != _startControllerError)) {
      _clearStartError();
    }
    final android = Theme.of(context).platform == TargetPlatform.android;
    final busy = controller.loading || _starting;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
        padding: widget.compact
            ? const EdgeInsets.symmetric(horizontal: 18)
            : const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.showHeading) ...[
            Row(children: [
              const Expanded(
                  child: Text('音乐漫游',
                      style: TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w600))),
              TextButton(
                  onPressed:
                      android && busy ? null : () => showMusicRoaming(context),
                  child:
                      Text(controller.active ? controller.modeName : '全部场景')),
            ]),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(builder: (context, c) {
            final preferred = widget.compact
                ? ['抖音', '驾车', '图书馆', '助眠', '通勤', '健身', 'EMO', 'DJ']
                : ['助眠', '通勤', '健身', 'EMO', '驾车', 'DJ', '抖音'];
            final candidates = [
              for (final word in preferred.take(7))
                ...controller.modes
                    .where((m) =>
                        m.name.toUpperCase().contains(word.toUpperCase()))
                    .take(1),
              ...controller.modes,
            ];
            final seen = <String>{};
            final unique = candidates.where((mode) => seen.add(mode.id));
            // Listen-now is the full roaming catalogue, not a seven-scene preview.
            final modes = (widget.compact ? unique : unique.take(7)).toList();

            final labels = [
              '为你推荐',
              ...modes.map((m) => m.name),
              if (modes.isEmpty) '选择场景'
            ];
            return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (var i = 0; i < labels.length; i++)
                    SizedBox(
                        key: ValueKey(i == 0
                            ? 'roaming-personal-recommendation'
                            : 'roaming-scene-${modes.isNotEmpty ? modes[i - 1].id : "choose"}'),
                        width: 88,
                        child: GPressScale(
                            onTap: busy
                                ? null
                                : () {
                                    final modeId = i > 0 && modes.isNotEmpty
                                        ? modes[i - 1].id
                                        : null;
                                    if (android &&
                                        (i == 0 || modes.isNotEmpty)) {
                                      _startScene(modeId);
                                    } else {
                                      showMusicRoaming(context,
                                          initialMode: modeId,
                                          autoStart:
                                              i == 0 || modes.isNotEmpty);
                                    }
                                  },
                            child: Container(
                                padding: widget.compact
                                    ? const EdgeInsets.only(right: 10)
                                    : const EdgeInsets.symmetric(
                                        vertical: 10, horizontal: 4),
                                decoration: BoxDecoration(
                                    color: android &&
                                            controller.active &&
                                            (i == 0
                                                ? controller.session.modeId ==
                                                    null
                                                : modes.isNotEmpty &&
                                                    controller.session.modeId ==
                                                        modes[i - 1].id)
                                        ? scheme.surfaceContainer
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12)),
                                child: Column(children: [
                                  if (widget.compact)
                                    Container(
                                      width: 78,
                                      height: 78,
                                      decoration: BoxDecoration(
                                        color: i == 0
                                            ? const Color(0xFF1C1C1E)
                                            : scheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      alignment: Alignment.center,
                                      child: _starting &&
                                              _startingMode ==
                                                  (i > 0 && modes.isNotEmpty
                                                      ? modes[i - 1].id
                                                      : null)
                                          ? const SizedBox.square(
                                              dimension: 23,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2))
                                          : Icon(
                                              _sceneIcon(
                                                  i == 0
                                                      ? 'recommended'
                                                      : labels[i],
                                                  i > 0 && modes.isNotEmpty
                                                      ? modes[i - 1].id
                                                      : null),
                                              size: 40,
                                              color: i == 0
                                                  ? Colors.white
                                                  : scheme.onSurface),
                                    )
                                  else if (android &&
                                      _starting &&
                                      _startingMode ==
                                          (i > 0 && modes.isNotEmpty
                                              ? modes[i - 1].id
                                              : null))
                                    const SizedBox.square(
                                        dimension: 23,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                  else
                                    Icon(
                                        android
                                            ? _sceneIcon(
                                                i == 0
                                                    ? 'recommended'
                                                    : labels[i],
                                                i > 0 && modes.isNotEmpty
                                                    ? modes[i - 1].id
                                                    : null)
                                            : [
                                                Icons.auto_awesome,
                                                Icons.nightlight_round,
                                                Icons.headphones,
                                                Icons.fitness_center,
                                                Icons.dark_mode,
                                                Icons.directions_car,
                                                Icons.graphic_eq,
                                                Icons.music_note
                                              ][i % 8],
                                        color: scheme.primary,
                                        size: 23),
                                  const SizedBox(height: 8),
                                  Text(labels[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: widget.compact ? 13 : 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant)),
                                ])))),
                ]));
          }),
          if (android && _startError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_startError!,
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant)),
                  Wrap(spacing: 8, children: [
                    TextButton(
                        onPressed:
                            busy ? null : () => _startScene(_startingMode),
                        child: const Text('重试')),
                    TextButton(
                        onPressed: () => Navigator.of(context).push(
                            buildAppRoute(
                                context, (_) => const QishuiAccountView())),
                        child: const Text('管理账号')),
                  ]),
                ],
              ),
            ),
        ]));
  }
}

IconData _sceneIcon(String name, String? id) {
  final meaning = '$name ${id ?? ''}'.toLowerCase();
  bool matches(List<String> words) => words.any(meaning.contains);
  if (matches(['recommended', '为你推荐'])) return Icons.auto_awesome;
  if (matches(['助眠', '睡', 'sleep', 'relax'])) return Icons.nightlight_round;
  if (matches(['通勤', 'commute'])) return Icons.headphones;
  if (matches(['健身', '运动', 'workout', 'fitness', 'gym'])) {
    return Icons.fitness_center;
  }
  if (matches(['图书馆', 'library', '阅读'])) return Icons.local_library_outlined;
  if (matches(['驾车', '驾驶', 'drive', 'driving'])) return Icons.directions_car;
  if (matches(['emo', '情绪', '伤感'])) return Icons.dark_mode;
  if (matches(['dj', '电音', 'dance'])) return Icons.graphic_eq;
  if (matches(['抖音', 'douyin', 'tiktok'])) return Icons.music_note;
  return Icons.radio_rounded;
}
