part of 'desktop_settings_workspace.dart';

class _LibrarySettings extends StatelessWidget {
  const _LibrarySettings({required this.shares});
  final bool shares;
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController?>();
    final token = auth?.token;
    if (token == null || token.isEmpty) {
      return _SettingsPaneList(children: [
        SettingsGroup(children: [
          SettingsRow(
              icon: CupertinoIcons.person_crop_circle,
              title: '登录 DuckMusic',
              subtitle: shares ? '登录后管理此设备创建的分享' : '登录后同步喜欢的歌曲、歌单与播放历史',
              onTap: () => _open(context, const LoginView())),
          if (shares)
            SettingsRow(
                icon: CupertinoIcons.link,
                title: '打开链接',
                onTap: () => showShareInputSheet(context)),
        ])
      ]);
    }
    return KeyedSubtree(
        key: ValueKey(auth?.sessionGeneration),
        child: shares ? _MyShares(token) : _CloudLibrary(token, auth?.userId));
  }
}

class _MyShares extends StatefulWidget {
  const _MyShares(this.token);
  final String token;
  @override
  State<_MyShares> createState() => _MySharesState();
}

class _MySharesState extends State<_MyShares> {
  final _api = MusicSocialApi();
  late final _index = ShareHistory.current();
  bool _busy = false;
  bool get _current =>
      mounted && context.read<AuthController>().token == widget.token;

  Future<void> _action(
      ShareHistory index, ShareEntry entry, String action) async {
    if (_busy || !_current) return;
    final messenger = ScaffoldMessenger.of(context);
    void message(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    setState(() => _busy = true);
    try {
      if (action == 'delete') {
        final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('取消分享？'),
                    content: Text('《${entry.name}》的分享链接将失效。'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('返回')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('取消分享'))
                    ]));
        if (ok != true || !_current) return;
        await _api.deleteShare(entry.source, entry.songId, widget.token);
        await index.record(entry, remove: true);
      } else {
        final live =
            await _api.getShareStatus(entry.source, entry.songId, widget.token);
        if (!_current) return;
        if (live == null || live.token.isEmpty) {
          message('此分享已失效');
          await index.record(entry, remove: true);
        } else if (action == 'copy') {
          await Clipboard.setData(ClipboardData(text: live.shareUrl));
          if (_current) message('分享链接已复制');
        } else if (mounted) {
          _open(context, ShareSongView(token: live.token));
        }
      }
    } catch (_) {
      if (_current) message('分享操作失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ShareHistory?>(
      future: _index,
      builder: (context, snapshot) {
        final index = snapshot.data;
        final items = index?.entries ?? const <ShareEntry>[];
        return ListView(children: [
          Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                  onPressed: () => showShareInputSheet(context),
                  icon: const Icon(CupertinoIcons.link, size: 15),
                  label: const Text('打开链接'))),
          if (snapshot.connectionState != ConnectionState.done)
            const LinearProgressIndicator()
          else if (items.isEmpty)
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 86, 20, 16),
                child: Column(children: [
                  const Icon(CupertinoIcons.share,
                      size: 40, color: desktopAccent),
                  const SizedBox(height: 18),
                  const Text('还没有分享过音乐',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('从歌曲的「更多」菜单选择分享，此设备创建的链接会出现在这里。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ]))
          else if (index != null) ...[
            const SettingsSection('此设备创建的分享', first: true),
            SettingsGroup(children: [
              for (final e in items)
                ListTile(
                    leading: const Icon(CupertinoIcons.music_note),
                    title: Text(e.name),
                    subtitle: Text(e.artist),
                    onTap: _busy ? null : () => _action(index, e, 'open'),
                    trailing: PopupMenuButton<String>(
                        enabled: !_busy,
                        onSelected: (a) => _action(index, e, a),
                        itemBuilder: (_) => const [
                              PopupMenuItem(value: 'copy', child: Text('复制链接')),
                              PopupMenuItem(
                                  value: 'delete', child: Text('取消分享')),
                            ]))
            ])
          ]
        ]);
      });
}

class _CloudLibrary extends StatefulWidget {
  const _CloudLibrary(this.token, this.user);
  final String token;
  final String? user;
  @override
  State<_CloudLibrary> createState() => _CloudLibraryState();
}

class _CloudLibraryState extends State<_CloudLibrary> {
  final _api = UserApi();
  bool _busy = false, _failed = false;
  Map<String, dynamic> _saved = {}, _remote = {};
  String get _key => 'cloud.summary.${widget.user}';
  bool get _current =>
      mounted && context.read<AuthController>().token == widget.token;
  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check({bool sync = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_current) return;
      if (widget.user != null) {
        try {
          final saved = jsonDecode(prefs.getString(_key) ?? '{}');
          if (saved is Map<String, dynamic>) _saved = saved;
        } on FormatException {/* Refresh below. */}
      }
      final token = widget.token;
      final data = await Future.wait([
        _api.getFavorites(token),
        _api.getUserPlaylists(token),
        _api.getHistory(token)
      ]);
      if (!_current) return;
      final owned = data[1].where(UserApi.isOwnedPlaylist);
      final counts = owned.map((r) => int.tryParse('${r['trackCount']}'));
      _remote = {
        '喜欢的歌曲': data[0].length,
        '自建歌单': owned.length,
        '歌单曲目': counts.any((v) => v == null)
            ? null
            : counts.fold<int>(0, (sum, v) => sum + v!),
        '收藏的歌单': data[1].where(UserApi.isFavoritePlaylist).length,
        '播放历史': data[2].length,
      };
      if (sync) {
        UserPlaylistLibrary.instance.markChanged();
        _saved = {
          ..._remote,
          'time': DateTime.now().toLocal().toString().substring(0, 16)
        };
        if (widget.user != null) {
          await prefs.setString(_key, jsonEncode(_saved));
        }
      }
    } catch (_) {
      if (_current) _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final current = _saved['time'] != null &&
        _remote.isNotEmpty &&
        _remote.keys.every((key) => _saved[key] == _remote[key]);
    Widget row(String label, String local, String remote) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Expanded(
              flex: 2,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(local, textAlign: TextAlign.end)),
          Expanded(child: Text(remote, textAlign: TextAlign.end))
        ]));
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      SettingsGroup(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(_failed ? Icons.cloud_off_outlined : CupertinoIcons.cloud,
                  size: 30, color: desktopAccent),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                        _busy
                            ? '正在读取云端资料库'
                            : _failed
                                ? '无法连接云端'
                                : current
                                    ? '资料库数量与上次同步一致'
                                    : '云端资料库',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 5),
                    Text('上次同步时间  ${_saved['time'] ?? '—'}',
                        style: TextStyle(color: muted, fontSize: 12))
                  ])),
              TextButton(
                  onPressed: _busy ? null : () => _check(sync: true),
                  child: Text(_failed ? '重试' : '立即同步')),
            ]))
      ]),
      const SettingsSection('同步明细'),
      SettingsGroup(children: [
        row('资源类型', '上次同步', '云端'),
        for (final name in ['喜欢的歌曲', '自建歌单', '歌单曲目', '收藏的歌单', '播放历史'])
          row(name, '${_saved[name] ?? '—'}',
              _failed || _busy ? '—' : '${_remote[name] ?? '—'}')
      ]),
      Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
              '收藏、歌单与播放历史直接写入云端。立即同步会刷新资料库并记录本次数量。播放队列、缓存、下载文件与设备偏好保留在本机。',
              style: TextStyle(fontSize: 12, color: muted))),
    ]);
  }
}
