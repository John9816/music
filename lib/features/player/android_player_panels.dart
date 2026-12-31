part of 'player_view.dart';

class _PlayerDisplay {
  bool rotated = false;
  bool? previousWake;
  Future<void> rotate(Orientation current) async {
    rotated = true;
    await SystemChrome.setPreferredOrientations(current == Orientation.portrait
        ? const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight
          ]
        : const [DeviceOrientation.portraitUp]);
  }

  void restore() {
    if (rotated) {
      unawaited(
          SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    }
    if (previousWake != null) {
      unawaited(WakelockPlus.toggle(enable: previousWake!));
    }
  }
}

Future<void> _shareFromPlayer(BuildContext context, Song song) async {
  final token = context.read<AuthController>().token;
  final messenger = ScaffoldMessenger.of(context);
  void message(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));
  if (token == null) {
    message('请先登录后再分享歌曲');
    return;
  }
  try {
    final share = await MusicSocialApi().saveShare(
        source: song.source,
        songId: song.id,
        name: song.name,
        artist: song.artistNames,
        album: song.album.name,
        coverUrl: song.album.picUrl ?? '',
        durationSec: (song.durationMs / 1000).round(),
        token: token);
    await Clipboard.setData(ClipboardData(text: share.shareUrl));
    if (context.mounted) message('歌曲分享链接已复制');
  } catch (_) {
    if (context.mounted) message('分享失败，请稍后再试');
  }
}

class _MorePanel extends StatefulWidget {
  const _MorePanel({required this.display});
  final _PlayerDisplay display;
  @override
  State<_MorePanel> createState() => _MorePanelState();
}

class _MorePanelState extends State<_MorePanel> {
  bool? awake;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    _readWake();
  }

  Future<void> _readWake() async {
    try {
      final value = await WakelockPlus.enabled;
      if (mounted) setState(() => awake = value);
    } catch (_) {/* unavailable on unsupported hosts */}
  }

  Future<void> _toggle() async {
    if (busy || awake == null) return;
    busy = true;
    try {
      widget.display.previousWake ??= awake;
      await WakelockPlus.toggle(enable: !awake!);
      await _readWake();
    } catch (_) {
      if (mounted) setState(() => awake = null);
    } finally {
      busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final song = player.current;
    if (song == null) return const SizedBox.shrink();
    final settings = context.watch<SettingsController>();
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    void go(String action) => Navigator.pop(context, action);
    Widget entry(IconData icon, String title, String? action,
            [String value = '']) =>
        InkWell(
            onTap: action == null ? null : () => go(action),
            child: SizedBox(
                height: 47.5,
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Row(children: [
                      Icon(icon,
                          size: 21,
                          color: action == null ? panelMuted : Colors.white),
                      const SizedBox(width: 13),
                      ConstrainedBox(
                          constraints: BoxConstraints(
                              maxWidth: math.max(
                                  90, MediaQuery.sizeOf(context).width - 200)),
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(title,
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      color: action == null
                                          ? panelMuted
                                          : Colors.white)))),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(value,
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: panelMuted, fontSize: 12))),
                      if (action != null)
                        const Icon(Icons.chevron_right_rounded,
                            size: 17, color: panelMuted)
                    ]))));
    Widget footer(String label, IconData icon, VoidCallback? tap,
            {bool active = false}) =>
        Expanded(
            child: Material(
                color: active ? playerAccent : playerCardColor,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                    onTap: tap,
                    child: SizedBox(
                        height: 42,
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon,
                                  size: 18,
                                  color:
                                      tap == null ? panelMuted : Colors.white),
                              const SizedBox(width: 7),
                              Flexible(
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(label,
                                          style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600))))
                            ])))));
    Widget section(String label) => SizedBox(
        height: 31,
        child: Align(
            alignment: Alignment.centerLeft,
            child: Text(' $label',
                style: const TextStyle(color: panelMuted, fontSize: 12))));
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          SizedBox(
              height: math.max(
                  68, MediaQuery.textScalerOf(context).scale(26) * 1.5 + 8),
              child: Row(children: [
                AsyncCover(url: song.album.picUrl, size: 40, radius: 9),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(song.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                      Text(song.artistNames,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              const TextStyle(fontSize: 11, color: panelMuted))
                    ])),
                IconButton(
                    tooltip: '关闭播放菜单',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded,
                        size: 21, color: panelMuted))
              ])),
          Expanded(
              child: SingleChildScrollView(
                  child: Column(children: [
            Row(spacing: 8, children: [
              for (final item in const [
                ('playlist', Icons.playlist_add_rounded, '收藏歌单'),
                ('song', Icons.file_download_outlined, '下载'),
                ('share', Icons.ios_share_rounded, '分享'),
                ('sleep', Icons.timer_outlined, '定时关闭')
              ])
                Expanded(
                    child: Material(
                        color: playerCardColor,
                        borderRadius: BorderRadius.circular(15),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                            onTap: () => go(item.$1),
                            child: SizedBox(
                                height: 62,
                                child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(item.$2, size: 22),
                                      const SizedBox(height: 5),
                                      Flexible(
                                          child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(item.$3,
                                                  style: const TextStyle(
                                                      fontSize: 12))))
                                    ])))))
            ]),
            section('探索与发现'),
            panelGroup([
              entry(Icons.person_outline_rounded, '查看歌手',
                  song.artists.isEmpty ? null : 'artist', song.artistNames),
              entry(Icons.album_outlined, '查看专辑',
                  song.album.detailId == '0' ? null : 'album', song.album.name),
              entry(Icons.library_music_outlined, '听相似歌曲', null),
              entry(
                  Icons.explore_outlined,
                  '音乐漫游',
                  context.read<RoamingController?>() == null
                      ? null
                      : 'roaming'),
              entry(Icons.headphones_outlined, '一起听', null),
            ]),
            section('播放与视听'),
            panelGroup([
              entry(Icons.speed_rounded, '播放速度', 'speed',
                  '${player.playbackSpeed}x'),
              entry(Icons.equalizer_rounded, '均衡器', 'eq'),
              entry(
                  Icons.tune_rounded,
                  '音频详情与音效',
                  'audio',
                  player.effectiveQuality == null
                      ? ''
                      : _mobileQualityLabel(player.effectiveQuality!)),
              entry(Icons.palette_outlined, '播放页皮肤', 'skin',
                  settings.playerSkin.label),
              entry(Icons.text_fields_rounded, '歌词设置', 'lyrics'),
              ListenableBuilder(
                  listenable: FloatingLyricsService.instance,
                  builder: (_, child) => entry(
                      Icons.picture_in_picture_alt_rounded,
                      '悬浮歌词',
                      'floating',
                      FloatingLyricsService.instance.active ? '已开启' : '已关闭')),
              ListTile(
                leading: Icon(player.playbackMode.icon),
                title: const Text('播放模式'),
                subtitle: Text(player.playbackMode.label),
                trailing: const PlaybackModeButton(),
              ),
              entry(Icons.graphic_eq_rounded, '频谱视图', 'spectrum'),
              entry(Icons.image_outlined, '歌词分享卡', 'lyriccard'),
              entry(Icons.speaker_group_outlined, '蓝牙与投屏', 'device'),
              entry(Icons.info_outline_rounded, '歌曲百科', 'info'),
            ]),
            const SizedBox(height: 6)
          ]))),
          Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 14),
              child: Row(spacing: 10, children: [
                footer(landscape ? '竖屏播放' : '横屏播放',
                    Icons.screen_rotation_rounded, () => go('rotate')),
                footer('屏幕常亮', Icons.light_mode_outlined,
                    awake == null ? null : _toggle,
                    active: awake == true)
              ]))
        ]));
  }
}

class _AudioPanel extends StatelessWidget {
  const _AudioPanel();
  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final song = player.current;
    if (song == null) return const SizedBox.shrink();
    final settings = context.watch<SettingsController>();
    Widget row(String label, String value, {VoidCallback? tap}) => InkWell(
        onTap: tap,
        child: Container(
            constraints: const BoxConstraints(minHeight: 45.5),
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Row(children: [
              Flexible(
                  fit: FlexFit.tight,
                  child: Text(label, style: const TextStyle(fontSize: 14))),
              Text(value,
                  style: const TextStyle(fontSize: 13, color: panelMuted)),
              if (tap != null)
                const Icon(Icons.chevron_right_rounded,
                    size: 16, color: panelMuted)
            ])));
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          panelHeader(context, '音频详情', '${song.name} • ${song.artistNames}'),
          Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
            panelHeading('音源与规格'),
            panelGroup([
              row('当前音源', _sourceLabel(song.source)),
              row(
                  player.effectiveQuality == null ? '设置音质' : '当前音质',
                  _mobileQualityLabel(player.effectiveQuality ??
                      settings.qualityForSource(song.source)),
                  tap: () => Navigator.pop(context, 'quality')),
              row('预估码率', '未知'),
              row('采样率 / 格式', '未知'),
              row('加载方式', player.loading ? '加载中' : '未知'),
            ]),
            panelHeading('播放处理'),
            panelGroup([
              row('智能衔接（AutoMix）', settings.autoMix ? '已开启' : '已关闭',
                  tap: () => settings.setAutoMix(!settings.autoMix)),
              ListenableBuilder(
                  listenable: player.equalizer,
                  builder: (_, child) => row(
                      '均衡器（EQ）', player.equalizer.enabled ? '已开启' : '已关闭',
                      tap: () => Navigator.pop(context, 'eq'))),
              row('响度均衡（音量归一化）', '暂不支持'),
              row('播放速度', '${player.playbackSpeed}x',
                  tap: () => Navigator.pop(context, 'speed')),
            ]),
            const SizedBox(height: 14)
          ]))
        ]));
  }
}
