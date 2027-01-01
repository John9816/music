part of 'user_playlists_view.dart';

enum _PlaylistOrder {
  custom('自定义顺序'),
  created('创建时间'),
  updated('更新时间'),
  name('名称'),
  count('歌曲数');

  const _PlaylistOrder(this.label);
  final String label;
}

typedef _Playlist = Map<String, dynamic>;

class _DesktopPlaylistDirectory extends StatefulWidget {
  const _DesktopPlaylistDirectory({
    required this.filter,
    required this.future,
    required this.onRetry,
    required this.onOpen,
    required this.onPlay,
    required this.onDelete,
    required this.onCreate,
    required this.onImport,
  });
  final UserPlaylistFilter filter;
  final Future<List<_Playlist>>? future;
  final VoidCallback onRetry, onImport;
  final VoidCallback? onCreate;
  final ValueChanged<_Playlist> onOpen, onPlay, onDelete;

  @override
  State<_DesktopPlaylistDirectory> createState() =>
      _DesktopPlaylistDirectoryState();
}

class _DesktopPlaylistDirectoryState extends State<_DesktopPlaylistDirectory> {
  _PlaylistOrder _order = _PlaylistOrder.custom;
  bool _ascending = true;
  List<String> _custom = [];
  List<_Playlist>? _editing;
  List<_Playlist> _owned = const [];

  String? get _preference {
    final id = context.read<AuthController>().userId;
    return id == null || id.isEmpty ? null : 'desktop.playlist.order.$id';
  }

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final key = _preference;
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || key != _preference || _editing != null) return;
    setState(() => _custom = prefs.getStringList(key) ?? []);
  }

  void _finishEditing() {
    final keys = _editing!.map(userPlaylistId).whereType<String>().toList();
    setState(() {
      _custom = keys;
      _order = _PlaylistOrder.custom;
      _ascending = true;
      _editing = null;
    });
    final key = _preference;
    if (key != null) _save(key, keys);
  }

  Future<void> _save(String key, List<String> keys) async {
    try {
      final saved = await (await SharedPreferences.getInstance())
          .setStringList(key, keys);
      if (saved) return;
    } catch (_) {
      // Keep the session order even when persistence is unavailable.
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('歌单顺序未能保存到本机')));
    }
  }

  List<_Playlist> _sorted(List<_Playlist> items) {
    final ranks = {for (final (i, id) in _custom.indexed) id: i};
    int number(Object? value) => int.tryParse('$value') ?? 0;
    int time(Object? value) =>
        DateTime.tryParse('$value')?.millisecondsSinceEpoch ?? number(value);
    int rank(_Playlist p) => ranks[userPlaylistId(p)] ?? ranks.length;
    final entries = items.indexed.toList()
      ..sort((a, b) {
        final l = a.$2, r = b.$2;
        final cmp = switch (_order) {
          _PlaylistOrder.custom => rank(l).compareTo(rank(r)),
          _PlaylistOrder.created =>
            time(l['createdAt']).compareTo(time(r['createdAt'])),
          _PlaylistOrder.updated =>
            time(l['updatedAt']).compareTo(time(r['updatedAt'])),
          _PlaylistOrder.name => userPlaylistName(l)
              .toLowerCase()
              .compareTo(userPlaylistName(r).toLowerCase()),
          _PlaylistOrder.count => number(l['trackCount'] ?? l['songCount'])
              .compareTo(number(r['trackCount'] ?? r['songCount'])),
        };
        if (cmp == 0 && _order != _PlaylistOrder.custom) {
          return a.$1.compareTo(b.$1);
        }
        final result = cmp == 0 ? a.$1.compareTo(b.$1) : cmp;
        return _ascending ? result : -result;
      });
    return entries.map((e) => e.$2).toList();
  }

  Future<void> _sort(BuildContext anchor) async {
    final choice = await showDesktopActionMenu<String>(
      anchor: anchor,
      alignEnd: true,
      items: [
        desktopMenuItem('edit', '调整顺序', CupertinoIcons.line_horizontal_3,
            compact: true, enabled: _owned.length > 1),
        const PopupMenuDivider(height: 8),
        for (final option in _PlaylistOrder.values)
          desktopMenuItem(option.name, option.label,
              option == _order ? CupertinoIcons.check_mark : null,
              compact: true, ascending: option == _order ? _ascending : null),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'edit') {
      if (_owned.length < 2) return;
      setState(() => _editing = _sorted(_owned));
      return;
    }
    final selected = _PlaylistOrder.values.byName(choice);
    setState(() {
      _ascending = selected == _order
          ? !_ascending
          : selected == _PlaylistOrder.custom ||
              selected == _PlaylistOrder.name;
      _order = selected;
    });
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.filter == UserPlaylistFilter.favorites;
    final title = saved ? '收藏的歌单' : '创建的歌单';
    return Material(
        color: desktopPageColor(context),
        child: Column(children: [
          DesktopPageToolbar(
              title: title,
              showBack: Navigator.of(context).canPop(),
              actions: _editing != null
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton(
                          onPressed: () => setState(() => _editing = null),
                          child: const Text('取消')),
                      TextButton(
                          onPressed: _finishEditing, child: const Text('完成')),
                    ])
                  : saved
                      ? DesktopActionButton(
                          tooltip: '导入歌单链接',
                          icon: CupertinoIcons.link,
                          size: 48,
                          iconSize: 22,
                          onPressed: widget.onImport)
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          Builder(
                              builder: (anchor) => DesktopActionButton(
                                  icon: CupertinoIcons.arrow_up_arrow_down,
                                  iconSize: 20,
                                  tooltip: '排序或调整歌单顺序',
                                  onPressed: () => _sort(anchor))),
                          const SizedBox(width: 6),
                          DesktopActionButton(
                              tooltip: '新建歌单',
                              icon: CupertinoIcons.plus,
                              iconSize: 18,
                              onPressed: widget.onCreate),
                        ])),
          Expanded(
              child: FutureBuilder<List<_Playlist>>(
            future: widget.future,
            builder: (context, snapshot) {
              _owned = const [];
              if (widget.future == null) {
                return const Center(child: Text('请先登录'));
              }
              if (snapshot.hasError) {
                return GEmptyState(
                    icon: CupertinoIcons.exclamationmark_circle,
                    text: '歌单加载失败',
                    onRetry: widget.onRetry);
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = snapshot.data!
                  .where(saved
                      ? UserApi.isFavoritePlaylist
                      : UserApi.isOwnedPlaylist)
                  .toList();
              if (!saved && snapshot.connectionState == ConnectionState.done) {
                _owned = items;
              }
              if (items.isEmpty && _editing == null) {
                final muted = Theme.of(context).colorScheme.onSurfaceVariant;
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 88, 20, 24),
                  child: Column(children: [
                    Icon(
                        saved
                            ? CupertinoIcons.bookmark
                            : CupertinoIcons.music_albums,
                        size: 30,
                        color: muted),
                    const SizedBox(height: 14),
                    Text(saved ? '还没有收藏的歌单' : '还没有创建歌单',
                        style: const TextStyle(
                            fontSize: 16,
                            height: 1.3,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 7),
                    Text(saved ? '收藏的歌单会出现在这里。' : '使用右上角的加号创建你的第一个歌单。',
                        style: TextStyle(
                            fontSize: 14, height: 1.35, color: muted)),
                  ]),
                );
              }
              final padding = EdgeInsets.fromLTRB(
                  28, 4, 28, 24 + FloatingDockInsets.bottomOf(context));
              final editing = _editing;
              if (editing != null) {
                return ReorderableListView.builder(
                  padding: padding,
                  itemCount: editing.length,
                  itemBuilder: (context, index) => ListTile(
                      key: ObjectKey(editing[index]),
                      title: Text(userPlaylistName(editing[index]))),
                  onReorderItem: (from, to) => setState(
                      () => editing.insert(to, editing.removeAt(from))),
                );
              }
              final visible = saved ? items : _sorted(items);
              return LayoutBuilder(builder: (context, box) {
                final columns = box.maxWidth >= 900 ? 2 : 1;
                return GridView.builder(
                  padding: padding,
                  itemCount: visible.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 16,
                      mainAxisExtent: 72 +
                          (MediaQuery.textScalerOf(context).scale(30) - 30)
                              .clamp(0, double.infinity)),
                  itemBuilder: (context, i) => _tile(visible[i], saved),
                );
              });
            },
          )),
        ]));
  }

  Widget _tile(_Playlist item, bool saved) {
    final title = userPlaylistName(item);
    final count = item['trackCount'] ?? item['songCount'];
    final description = item['description']?.toString().trim() ?? '';
    final subtitle = description.isNotEmpty
        ? description
        : count == null
            ? ''
            : '$count 首歌曲';
    return InkWell(
      onTap: () => widget.onOpen(item),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 16, 8),
        child: Row(children: [
          SizedBox(
              width: 60,
              height: 56,
              child: AsyncCover(
                  url: userPlaylistCoverUrl(item), size: 60, radius: 8)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                        height: 1.3)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 14,
                          height: 1.3)),
                ],
              ])),
          DesktopMoreButton<String>(
            tooltip: '更多：$title',
            size: 36,
            items: [
              desktopMenuItem('play', '播放全部', CupertinoIcons.play_fill),
              desktopMenuItem('remove', saved ? '取消收藏' : '删除歌单',
                  saved ? CupertinoIcons.bookmark_fill : CupertinoIcons.trash,
                  destructive: true),
            ],
            onSelected: (value) =>
                value == 'play' ? widget.onPlay(item) : widget.onDelete(item),
          ),
        ]),
      ),
    );
  }
}
