import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api/music_social_api.dart';
import '../core/api/user_api.dart';
import '../core/auth/auth_controller.dart';
import '../core/models/song.dart';
import '../core/player/player_controller.dart';
import '../core/services/song_download_service.dart';
import '../core/settings/settings_controller.dart';
import '../features/playlists/create_playlist_dialog.dart';
import '../features/search/artist_names_link.dart';
import 'async_cover.dart';
import 'glass.dart';

/// Shared mobile sheet identity and explicit close/back controls.
class MusicSheetHeader extends StatelessWidget {
  const MusicSheetHeader({
    super.key,
    required this.title,
    required this.closeLabel,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.onBack,
    this.backLabel = '返回',
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? leading;
  final String closeLabel;
  final VoidCallback? onBack;
  final String backLabel;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
      child: Row(children: [
        if (onBack != null) ...[
          IconButton(
            tooltip: backLabel,
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
          const SizedBox(width: 4),
        ] else if (leading != null) ...[
          leading!,
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 18,
                        height: 1.2,
                        fontWeight: TypeScale.semibold,
                        color: scheme.onSurface)),
              ),
              if (subtitle != null || subtitleWidget != null) ...[
                const SizedBox(height: 4),
                DefaultTextStyle.merge(
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color: scheme.onSurfaceVariant),
                    child: subtitleWidget ??
                        Text(subtitle!,
                            maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: closeLabel,
          onPressed: onClose ?? () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close_rounded),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
      ]),
    );
  }
}

class SongActionButton extends StatelessWidget {
  const SongActionButton({
    super.key,
    required this.song,
    this.onPlay,
    this.queueIndex,
    this.onRemove,
    this.removeLabel = '从歌单移除',
    this.showFavoriteAction = true,
    this.horizontal = false,
  });

  final Song song;
  final FutureOr<void> Function()? onPlay;
  final int? queueIndex;
  final FutureOr<void> Function()? onRemove;
  final String removeLabel;
  final bool showFavoriteAction;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (buttonContext) => GIconButton(
        icon: horizontal ? Icons.more_horiz_rounded : Icons.more_vert_rounded,
        tooltip: '更多：${song.name}',
        size: 20,
        padding: 9,
        backgroundColor: Colors.transparent,
        onTap: () => showSongActions(
          context,
          song: song,
          onPlay: onPlay,
          queueIndex: queueIndex,
          onRemove: onRemove,
          removeLabel: removeLabel,
          showFavoriteAction: showFavoriteAction,
          anchor: _globalRect(buttonContext),
        ),
      ),
    );
  }

  Rect? _globalRect(BuildContext context) {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }
}

Future<void> showSongActions(
  BuildContext context, {
  required Song song,
  FutureOr<void> Function()? onPlay,
  int? queueIndex,
  FutureOr<void> Function()? onRemove,
  String removeLabel = '从歌单移除',
  bool showFavoriteAction = true,
  bool downloadOnly = false,
  Rect? anchor,
}) {
  // App overlays use the complete app palette, outside the player's local
  // artwork theme, whose light container surfaces may be left unchanged.
  final overlayContext = Navigator.of(context, rootNavigator: true).context;
  final platform = Theme.of(context).platform;
  final desktop = switch (platform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux =>
      true,
    _ => false,
  };
  if (anchor != null) {
    return showGeneralDialog<void>(
      context: overlayContext,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: '关闭歌曲操作菜单',
      barrierColor: Colors.transparent,
      transitionDuration: PlatformMotion.duration(context, Motion.normal),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return _SongMenuTransition(animation: animation, child: child);
      },
      pageBuilder: (_, __, ___) => _AnchoredSongActionRoute(
        anchor: anchor,
        child: _SongActionSheet(
          song: song,
          onPlay: onPlay,
          queueIndex: queueIndex,
          onRemove: onRemove,
          removeLabel: removeLabel,
          showFavoriteAction: showFavoriteAction,
          downloadOnly: downloadOnly,
          desktop: desktop,
          anchored: true,
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: overlayContext,
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: AnimationStyle(
      duration: PlatformMotion.duration(context, Motion.normal),
      reverseDuration: PlatformMotion.duration(context, Motion.normal),
    ),
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: _SongActionSheet(
        song: song,
        onPlay: onPlay,
        queueIndex: queueIndex,
        onRemove: onRemove,
        removeLabel: removeLabel,
        showFavoriteAction: showFavoriteAction,
        downloadOnly: downloadOnly,
      ),
    ),
  );
}

class _SongMenuTransition extends StatefulWidget {
  const _SongMenuTransition({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_SongMenuTransition> createState() => _SongMenuTransitionState();
}

class _SongMenuTransitionState extends State<_SongMenuTransition> {
  late CurvedAnimation _curve;

  void _createCurve() {
    _curve = CurvedAnimation(
      parent: widget.animation,
      curve: Motion.standard,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void initState() {
    super.initState();
    _createCurve();
  }

  @override
  void didUpdateWidget(_SongMenuTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _curve.dispose();
      _createCurve();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(_curve),
          alignment: Alignment.topRight,
          child: widget.child,
        ),
      );
}

class _SongActionSheet extends StatefulWidget {
  const _SongActionSheet({
    required this.song,
    this.onPlay,
    this.queueIndex,
    this.onRemove,
    this.removeLabel = '从歌单移除',
    this.showFavoriteAction = true,
    this.desktop = false,
    this.anchored = false,
    this.downloadOnly = false,
  });

  final Song song;
  final FutureOr<void> Function()? onPlay;
  final int? queueIndex;
  final FutureOr<void> Function()? onRemove;
  final String removeLabel;
  final bool showFavoriteAction;
  final bool desktop;
  final bool anchored;
  final bool downloadOnly;

  @override
  State<_SongActionSheet> createState() => _SongActionSheetState();
}

class _SongActionSheetState extends State<_SongActionSheet> {
  final UserApi _userApi = UserApi();
  final MusicSocialApi _socialApi = MusicSocialApi();
  bool _liked = false;
  bool _favoriteRequested = false;
  bool _favoriteLoading = false;
  bool _playlistBusy = false;
  bool _playlistLoading = false;
  bool _shareLoading = false;
  List<Map<String, dynamic>>? _playlistChoices;

  void _showSongActions() {
    if (!mounted || _playlistLoading) return;
    setState(() {
      _playlistChoices = null;
      _playlistBusy = false;
      _playlistLoading = false;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.song.source != 'local' &&
        !_favoriteRequested &&
        widget.showFavoriteAction &&
        !widget.downloadOnly) {
      _favoriteRequested = true;
      unawaited(_loadFavorite());
    }
  }

  Future<void> _loadFavorite() async {
    final token = context.read<AuthController>().token;
    if (token == null) return;
    _favoriteLoading = true;
    try {
      final items = await _userApi.getFavorites(token);
      if (!mounted) return;
      setState(() {
        _liked = items.any((item) {
          final id = item['songId'] ?? item['id'];
          final source = item['source'] ?? 'netease';
          return id?.toString() == widget.song.id &&
              source.toString() == widget.song.source;
        });
      });
    } catch (_) {
      // 喜欢状态不影响其他歌曲操作。
    } finally {
      if (mounted) setState(() => _favoriteLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: SongDownloadService.instance,
      builder: (context, _) => _buildActions(context),
    );
  }

  Widget _buildActions(BuildContext context) {
    final downloads = SongDownloadService.instance;
    final downloading = downloads.isDownloading(widget.song);
    final downloaded = downloads.isDownloaded(widget.song);
    final scheme = Theme.of(context).colorScheme;
    final actions = <Widget>[
      if (!widget.downloadOnly) ...[
        if (widget.anchored) ...[
          _action(Icons.play_arrow, '播放', _play),
          _action(Icons.skip_next, '下一首播放', _playNext),
        ] else if (PlatformMotion.isAndroid(context))
          _playbackActions()
        else ...[
          _groupLabel('播放与队列'),
          _action(Icons.play_arrow_rounded, '播放', _play),
          _action(Icons.skip_next_rounded, '下一首播放', _playNext),
        ],
        if (widget.song.source != 'local') ...[
          if (!widget.anchored) ...[
            const Divider(height: 20, indent: 12, endIndent: 12),
            _groupLabel('收藏与分享'),
          ],
          if (widget.showFavoriteAction)
            _action(
              _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              _liked ? '取消喜欢' : '喜欢',
              _favoriteLoading ? null : _toggleFavorite,
              color: _liked ? AppBrand.favoriteRed : null,
              loading: _favoriteLoading,
            ),
          _action(
            Icons.playlist_add_rounded,
            '收藏到歌单',
            _playlistBusy ? null : _addToPlaylist,
            loading: _playlistLoading,
          ),
          _action(
            Icons.share_rounded,
            '分享歌曲',
            _shareLoading ? null : _share,
            loading: _shareLoading,
          ),
        ],
      ],
      if (widget.song.source == 'local')
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text('这首歌曲已保存在本地音乐中',
              style: TextStyle(color: scheme.onSurfaceVariant)),
        )
      else
        _action(
          downloading
              ? Icons.downloading_rounded
              : downloaded
                  ? Icons.download_done_rounded
                  : Icons.download_rounded,
          downloading
              ? '下载中'
              : downloaded
                  ? '已下载'
                  : '下载',
          downloading || downloaded ? null : _download,
          loading: downloading,
          downloaded: downloaded,
        ),
      if (!widget.downloadOnly && widget.onRemove != null) ...[
        const Divider(height: 20, indent: 12, endIndent: 12),
        _action(
          Icons.remove_circle_outline_rounded,
          widget.removeLabel,
          () {
            final remove = widget.onRemove!;
            Navigator.of(context).pop();
            remove();
          },
          color: scheme.error,
        ),
      ],
    ];

    if (widget.anchored && _playlistChoices == null) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      final scheme = Theme.of(context).colorScheme;
      final tier = glassTierOf(context);
      return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: ShadowToken.card(
            context,
            radius: 24,
            opacity: dark ? 0.22 : 0.10,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            enabled: tier != GlassTier.opaque,
            filter: ImageFilter.blur(
              sigmaX: tier == GlassTier.reduced ? 12 : 24,
              sigmaY: tier == GlassTier.reduced ? 12 : 24,
            ),
            child: Material(
              color: tier == GlassTier.opaque
                  ? (dark ? const Color(0xff303030) : scheme.surface)
                  : dark
                      ? const Color(0xda303030)
                      : scheme.surface.withValues(alpha: .9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: glassHairline(context)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!widget.desktop) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.song.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: TypeScale.semibold)),
                              const SizedBox(height: 4),
                              ArtistNamesLink(
                                artists: widget.song.artists,
                                source: widget.song.source,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13,
                                    color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                      ],
                      ...actions,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final choosingPlaylist = _playlistChoices != null;
    return PopScope<void>(
      canPop: !choosingPlaylist,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && choosingPlaylist) _showSongActions();
      },
      child: Material(
          borderRadius: widget.anchored ? BorderRadius.circular(18) : null,
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.82,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MusicSheetHeader(
                    title: choosingPlaylist ? '收藏到歌单' : widget.song.name,
                    subtitle: choosingPlaylist
                        ? widget.song.name
                        : widget.song.artistNames,
                    subtitleWidget: choosingPlaylist
                        ? null
                        : ArtistNamesLink(
                            artists: widget.song.artists,
                            source: widget.song.source,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    leading: AsyncCover(
                      url: widget.song.album.picUrl,
                      size: 48,
                      radius: 10,
                    ),
                    closeLabel: '关闭歌曲操作',
                    onBack: choosingPlaylist ? _showSongActions : null,
                    backLabel: '返回歌曲操作',
                    onClose: () => Navigator.of(context).pop(),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: SingleChildScrollView(
                      key: ValueKey(choosingPlaylist),
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: choosingPlaylist
                            ? [
                                _action(
                                  Icons.add_rounded,
                                  '新建歌单',
                                  _playlistLoading
                                      ? null
                                      : () => _saveToPlaylist(
                                          _PlaylistChooser.createNew),
                                  loading: _playlistLoading,
                                ),
                                if (_playlistChoices!.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text('还没有歌单'),
                                  ),
                                for (final playlist in _playlistChoices!)
                                  _action(
                                    Icons.queue_music_rounded,
                                    _playlistName(playlist),
                                    _playlistLoading
                                        ? null
                                        : () => _saveToPlaylist(playlist),
                                  ),
                              ]
                            : actions,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )),
    );
  }

  Widget _playbackActions() {
    final scheme = Theme.of(context).colorScheme;
    Widget action(String label, IconData icon, VoidCallback onTap,
        {required bool primary}) {
      return Semantics(
        button: true,
        child: GPressScale(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: primary ? scheme.primary : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child:
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon,
                      size: 22,
                      color: primary ? scheme.onPrimary : scheme.onSurface),
                  const SizedBox(width: 6),
                  Flexible(
                      child: Text(label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              color: primary
                                  ? scheme.onPrimary
                                  : scheme.onSurface))),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: IntrinsicHeight(
          child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
              child:
                  action('播放', Icons.play_arrow_rounded, _play, primary: true)),
          const SizedBox(width: 8),
          Expanded(
              child: action('下一首播放', Icons.playlist_play_rounded, _playNext,
                  primary: false)),
        ],
      )),
    );
  }

  Widget _groupLabel(String label) => widget.desktop
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(label,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: TypeScale.medium)),
          ),
        );

  Widget _action(
    IconData icon,
    String title,
    VoidCallback? onTap, {
    Color? color,
    bool loading = false,
    bool downloaded = false,
  }) {
    return ListTile(
      minTileHeight: widget.anchored ? 46 : 52,
      minLeadingWidth: widget.anchored ? 22 : null,
      horizontalTitleGap: widget.anchored ? 10 : null,
      contentPadding:
          EdgeInsets.symmetric(horizontal: widget.anchored ? 14 : 16),
      leading: Icon(icon,
          color: color ?? Theme.of(context).colorScheme.onSurface,
          size: widget.anchored ? 22 : 24),
      title: Text(
        title,
        style: TextStyle(
          color: color,
          fontSize: widget.anchored ? 15 : 16,
          fontWeight: TypeScale.regular,
        ),
      ),
      trailing: loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : downloaded
              ? Icon(Icons.check_rounded,
                  size: 18, color: Theme.of(context).colorScheme.primary)
              : null,
      onTap: onTap,
    );
  }

  void _play() {
    final player = context.read<PlayerController>();
    Navigator.of(context).pop();
    final action = widget.onPlay;
    if (action != null) {
      action();
    } else {
      player.playQueue([widget.song]);
    }
  }

  void _playNext() {
    context.read<PlayerController>().playNext(
          widget.song,
          queueIndex: widget.queueIndex,
        );
    _message('已设为下一首播放');
  }

  Future<void> _toggleFavorite() async {
    if (_favoriteLoading) return;
    final token = context.read<AuthController>().token;
    if (token == null) {
      _message('请先登录后再喜欢歌曲');
      return;
    }
    setState(() => _favoriteLoading = true);
    final nextLiked = !_liked;
    try {
      if (_liked) {
        await _userApi.removeFavorite(
          widget.song.id,
          widget.song.source,
          token,
        );
      } else {
        await _userApi.addFavorite(widget.song, token);
      }
      if (!mounted) return;
      setState(() => _liked = nextLiked);
      final player = context.read<PlayerController>();
      if (player.current?.id == widget.song.id &&
          player.current?.source == widget.song.source) {
        player.setLiked(_liked);
      }
      _message(_liked ? '已加入喜欢的音乐' : '已取消喜欢');
    } catch (error) {
      _message(_errorText(error, '喜欢操作失败'));
    } finally {
      if (mounted) setState(() => _favoriteLoading = false);
    }
  }

  Future<void> _addToPlaylist() async {
    if (_playlistBusy) return;
    final token = context.read<AuthController>().token;
    if (token == null) {
      _message('请先登录后再收藏到歌单');
      return;
    }
    setState(() {
      _playlistBusy = true;
      _playlistLoading = true;
    });
    Object? selection;
    try {
      final playlists = await _userApi.getOwnedPlaylists(token);
      if (!mounted) return;
      setState(() => _playlistLoading = false);
      if (!widget.desktop) {
        setState(() => _playlistChoices = playlists);
        return;
      }
      selection = await showModalBottomSheet<Object>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        showDragHandle: true,
        isScrollControlled: true,
        sheetAnimationStyle: AnimationStyle(
          duration: PlatformMotion.duration(context, Motion.normal),
          reverseDuration: PlatformMotion.duration(context, Motion.normal),
        ),
        builder: (context) =>
            _PlaylistChooser(playlists: playlists, song: widget.song),
      );
    } catch (error) {
      _message(_errorText(error, '收藏到歌单失败'));
    } finally {
      if (mounted) {
        setState(() {
          _playlistBusy = false;
          _playlistLoading = false;
        });
      }
    }
    if (mounted && selection != null) await _saveToPlaylist(selection);
  }

  Future<void> _saveToPlaylist(Object selection) async {
    if (_playlistBusy) return;
    final token = context.read<AuthController>().token;
    if (token == null) {
      _message('请先登录后再收藏到歌单');
      return;
    }
    setState(() => _playlistBusy = true);
    try {
      String? playlistId;
      String? playlistName;
      if (selection == _PlaylistChooser.createNew) {
        final name = await _createPlaylistName();
        if (!mounted || name == null) return;
        setState(() => _playlistLoading = true);
        final created = await _userApi.createPlaylist(name, null, token);
        playlistId = _playlistId(created);
        playlistName = name;
      } else if (selection is Map<String, dynamic>) {
        playlistId = _playlistId(selection);
        playlistName = _playlistName(selection);
      }
      if (playlistId == null) throw Exception('歌单数据缺少 ID');
      if (mounted) setState(() => _playlistLoading = true);
      await _userApi.addSongToPlaylist(playlistId, widget.song, token);
      if (!mounted) return;
      setState(() => _playlistChoices = null);
      _message('已收藏到歌单“${playlistName ?? '未命名歌单'}”');
    } catch (error) {
      _message(_errorText(error, '收藏到歌单失败'));
    } finally {
      if (mounted) {
        setState(() {
          _playlistBusy = false;
          _playlistLoading = false;
        });
      }
    }
  }

  Future<String?> _createPlaylistName() => showDialog<String>(
        context: context,
        useRootNavigator: true,
        builder: (_) => const CreatePlaylistDialog(),
      );

  Future<void> _download() async {
    try {
      final quality = context.read<SettingsController>().downloadQuality;
      final result = await SongDownloadService.instance.download(
        widget.song,
        quality: quality,
      );
      _message(result.alreadyExists ? '歌曲已在下载目录中' : '下载完成');
    } catch (error) {
      _message(_errorText(error, '下载失败'));
    }
  }

  /// 创建服务端分享链接，复制并在 dialog 中提供浏览器打开入口。
  Future<void> _share() async {
    final token = context.read<AuthController>().token;
    if (token == null) {
      _message('请先登录后再分享歌曲');
      return;
    }
    if (_shareLoading) return;
    setState(() => _shareLoading = true);
    final song = widget.song;
    try {
      final share = await _socialApi.saveShare(
        source: song.source,
        songId: song.id,
        name: song.name,
        artist: song.artistNames,
        album: song.album.name,
        coverUrl: song.album.picUrl ?? '',
        durationSec: song.durationMs > 0 ? (song.durationMs / 1000).round() : 0,
        token: token,
      );
      await Clipboard.setData(ClipboardData(text: share.shareUrl));
      if (!mounted) return;
      Navigator.of(context).pop();
      _showShareDialog(share.shareUrl);
    } catch (error) {
      _message(_errorText(error, '分享失败'));
    } finally {
      if (mounted) setState(() => _shareLoading = false);
    }
  }

  void _showShareDialog(String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('分享链接已生成'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('链接已复制到剪贴板，可直接粘贴发送给好友。'),
            const SizedBox(height: 12),
            SelectableText(
              url,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(dialogContext).colorScheme.primary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () async {
              final uri = Uri.parse(url);
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            },
            child: const Text('在浏览器打开'),
          ),
        ],
      ),
    );
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  String _errorText(Object error, String fallback) {
    final text = error.toString().replaceFirst(RegExp(r'^Exception: '), '');
    return text.isEmpty ? fallback : text;
  }

  String? _playlistId(Map<String, dynamic> json) {
    final raw = json['id'] ?? json['playlistId'];
    if (raw != null && raw.toString().isNotEmpty) return raw.toString();
    final playlist = json['playlist'];
    return playlist is Map
        ? _playlistId(Map<String, dynamic>.from(playlist))
        : null;
  }

  String _playlistName(Map<String, dynamic> json) {
    return (json['name'] ?? json['playlistName'] ?? '未命名歌单').toString();
  }
}

class _AnchoredSongActionRoute extends StatelessWidget {
  const _AnchoredSongActionRoute({required this.anchor, required this.child});

  final Rect anchor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final insets = MediaQuery.viewInsetsOf(context);
    return CustomSingleChildLayout(
      key: const ValueKey('song-actions-anchor'),
      delegate: _SongMenuLayout(
        anchor,
        EdgeInsets.fromLTRB(
          math.max(padding.left, insets.left),
          math.max(padding.top, insets.top),
          math.max(padding.right, insets.right),
          math.max(padding.bottom, insets.bottom),
        ),
      ),
      child: child,
    );
  }
}

/// Measure the menu before positioning it: large text can grow or scroll
/// without placing an action outside the safe area.
class _SongMenuLayout extends SingleChildLayoutDelegate {
  const _SongMenuLayout(this.anchor, this.safePadding);

  final Rect anchor;
  final EdgeInsets safePadding;
  static const margin = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(
        256.0, constraints.maxWidth - safePadding.horizontal - margin * 2);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(
          0, constraints.maxHeight - safePadding.vertical - margin * 2),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minLeft = safePadding.left + margin;
    final maxLeft = math.max(
        minLeft, size.width - safePadding.right - childSize.width - margin);
    final minTop = safePadding.top + margin;
    final maxTop = math.max(
        minTop, size.height - safePadding.bottom - childSize.height - margin);
    final below = anchor.bottom + 6;
    final top = below <= maxTop ? below : anchor.top - childSize.height - 6;
    return Offset((anchor.right - childSize.width).clamp(minLeft, maxLeft),
        top.clamp(minTop, maxTop));
  }

  @override
  bool shouldRelayout(_SongMenuLayout oldDelegate) =>
      anchor != oldDelegate.anchor || safePadding != oldDelegate.safePadding;
}

class _PlaylistChooser extends StatelessWidget {
  const _PlaylistChooser({required this.playlists, this.song, this.count});
  final int? count;

  static const createNew = '__create_new_playlist__';
  final List<Map<String, dynamic>> playlists;
  final Song? song;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.65,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MusicSheetHeader(
              title: count == null ? '收藏到歌单' : '收藏全部到歌单',
              subtitle: count == null ? song?.name : '$count 首歌曲',
              closeLabel: '关闭歌单选择',
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                itemCount: playlists.isEmpty ? 2 : playlists.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return ListTile(
                      minTileHeight: 52,
                      leading: const Icon(Icons.add_rounded),
                      title: const Text('新建歌单'),
                      onTap: () => Navigator.of(context).pop(createNew),
                    );
                  }
                  if (playlists.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('还没有歌单', textAlign: TextAlign.center),
                    );
                  }
                  final playlist = playlists[index - 1];
                  return ListTile(
                    minTileHeight: 52,
                    leading: const Icon(Icons.queue_music_rounded),
                    title: Text(
                      (playlist['name'] ?? playlist['playlistName'] ?? '未命名歌单')
                          .toString(),
                    ),
                    onTap: () => Navigator.of(context).pop(playlist),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Direct playlist entry shared by the player's plus button.
Future<void> showAddSongToPlaylist(BuildContext context,
        {required Song song}) =>
    showAddSongsToPlaylist(context, songs: [song], single: true);

Future<void> showAddSongsToPlaylist(
  BuildContext context, {
  required List<Song> songs,
  UserApi? userApi,
  bool single = false,
  String? excludePlaylistId,
}) async {
  if (songs.isEmpty) return;
  final auth = context.read<AuthController>();
  final token = auth.token;
  final session = auth.sessionGeneration;
  bool current() =>
      context.mounted &&
      auth.sessionGeneration == session &&
      auth.token == token;
  var saved = 0;
  final messenger = ScaffoldMessenger.of(context);
  if (token == null) {
    messenger.showSnackBar(const SnackBar(content: Text('请先登录后再收藏到歌单')));
    return;
  }
  try {
    final api = userApi ?? UserApi();
    final playlists = (await api.getOwnedPlaylists(token))
        .where((item) =>
            excludePlaylistId == null ||
            (item['id'] ?? item['playlistId'])?.toString() != excludePlaylistId)
        .toList();
    if (!context.mounted || !current()) return;
    final overlayContext = Navigator.of(context, rootNavigator: true).context;
    final selection = await showModalBottomSheet<Object>(
        context: overlayContext,
        useRootNavigator: true,
        useSafeArea: true,
        showDragHandle: true,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        clipBehavior: Clip.antiAlias,
        sheetAnimationStyle: AnimationStyle(
          duration: PlatformMotion.duration(context, Motion.normal),
          reverseDuration: PlatformMotion.duration(context, Motion.normal),
        ),
        constraints: single ? null : const BoxConstraints(maxWidth: 560),
        builder: (_) => _PlaylistChooser(
            playlists: playlists,
            song: single ? songs.first : null,
            count: single ? null : songs.length));
    if (!current() || !overlayContext.mounted || selection == null) {
      return;
    }
    Map<String, dynamic>? selected;
    String? name;
    if (selection == _PlaylistChooser.createNew) {
      name = await showCreatePlaylistDialog(overlayContext);
      if (!current() || name == null) return;
      selected = await api.createPlaylist(name, null, token);
    } else if (selection is Map<String, dynamic>) {
      selected = selection;
      name = (selection['name'] ?? selection['playlistName'])?.toString();
    }
    final nested = selected?['playlist'];
    final id = selected?['id'] ??
        selected?['playlistId'] ??
        (nested is Map ? nested['id'] : null);
    if (id == null) throw Exception('歌单数据缺少 ID');
    if (!current()) return;
    if (single) {
      await api.addSongToPlaylist(id.toString(), songs.first, token);
    } else {
      await api.addSongsToPlaylist(id.toString(), songs, token,
          isCurrent: current, onProgress: (count) => saved = count);
    }
    if (current()) {
      messenger
          .showSnackBar(SnackBar(content: Text('已收藏到歌单“${name ?? '未命名歌单'}”')));
    }
  } catch (_) {
    if (current()) {
      messenger.showSnackBar(SnackBar(
          content: Text(saved == 0 ? '收藏到歌单失败，请重试' : '已收藏 $saved 首，其余歌曲未能保存')));
    }
  }
}
