import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/song_action_menu.dart';
import 'android_detail_sort.dart';

class AndroidMusicDetail extends StatefulWidget {
  const AndroidMusicDetail(
      {super.key,
      required this.identity,
      required this.title,
      required this.artwork,
      required this.songs,
      required this.controller,
      required this.refresh,
      required this.loading,
      required this.failed,
      this.album = false,
      this.artist,
      this.description,
      this.count,
      this.partial = false,
      this.footer,
      this.openArtistInfo,
      this.download});
  final String identity, title;
  final String? artwork, artist, description;
  final List<Song> songs;
  final ScrollController controller;
  final VoidCallback refresh;
  final VoidCallback? openArtistInfo;
  final ValueChanged<List<Song>>? download;
  final bool album, loading, failed, partial;
  final int? count;
  final Widget? footer;

  @override
  State<AndroidMusicDetail> createState() => _AndroidMusicDetailState();
}

class _AndroidMusicDetailState extends State<AndroidMusicDetail> {
  DetailOrder order = DetailOrder.original;
  String? query;
  bool marked = false, saving = false;
  String get markKey => 'android.detail.mark.${widget.identity}';

  @override
  void initState() {
    super.initState();
    _readMark();
  }

  Future<void> _readMark() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && !saving) {
        setState(() => marked = prefs.getBool(markKey) ?? false);
      }
    } catch (_) {
      // Reading a device mark must not block the music catalogue.
    }
  }

  Future<void> _toggleMark() async {
    setState(() => saving = true);
    final next = !marked;
    final key = markKey;
    var saved = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      saved = await prefs.setBool(key, next);
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    setState(() {
      saving = false;
      if (saved) marked = next;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(!saved
            ? '本机保存失败'
            : marked
                ? '已在本机标为喜欢'
                : '已取消本机喜欢')));
  }

  void _play(List<Song> songs, [int index = 0]) =>
      context.read<PlayerController>().playQueue(songs, index: index);

  Future<void> _sort() async {
    FocusScope.of(context).unfocus();
    final choice = await showDetailOrder(context, order);
    if (mounted && choice != null) setState(() => order = choice);
  }

  void _search() {
    setState(() => query = query == null ? '' : null);
    if (widget.controller.hasClients) widget.controller.jumpTo(0);
  }

  Widget _toolbar() => SafeArea(
      bottom: false,
      minimum: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            _pill([
              _icon('返回', Icons.arrow_back_rounded,
                  () => Navigator.maybePop(context))
            ]),
            const Spacer(),
            _pill([
              _icon('排序', Icons.sort_rounded, _sort),
              _icon('搜索歌曲', query == null ? Icons.search : Icons.close, _search)
            ]),
          ])));

  Widget _pill(List<Widget> children) => Material(
      color: const Color(0x493f3f42),
      shape: const StadiumBorder(side: BorderSide(color: Colors.white12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: children));

  Widget _icon(String label, IconData icon, VoidCallback? action) =>
      SizedBox.square(
          dimension: 42,
          child: IconButton(
              tooltip: label,
              onPressed: action,
              icon: Icon(icon, size: 21),
              color: Colors.white,
              disabledColor: Colors.white38));

  Widget _actions(List<Song> songs) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 29),
      child: Row(children: [
        _pill([
          _icon('随机播放', Icons.shuffle_rounded,
              songs.isEmpty ? null : () => _play([...songs]..shuffle()))
        ]),
        const SizedBox(width: 8),
        Expanded(
            child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.white30,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 42),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: songs.isEmpty ? null : () => _play(songs),
                icon: const Icon(Icons.play_arrow_rounded, size: 21),
                label: const Text('播放',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w600)))),
        const SizedBox(width: 8),
        _pill([
          _icon(
              marked ? '取消本机喜欢' : '在本机标为喜欢',
              marked ? Icons.favorite : Icons.favorite_border_rounded,
              saving ? null : _toggleMark)
        ]),
        const SizedBox(width: 8),
        _pill([
          SizedBox.square(
              dimension: 42,
              child: PopupMenuButton<String>(
                  tooltip: '更多',
                  icon: const Icon(Icons.more_horiz, color: Colors.white),
                  onSelected: (action) {
                    switch (action) {
                      case 'artist':
                        widget.openArtistInfo!();
                      case 'refresh':
                        widget.refresh();
                      case 'download':
                        widget.download!(songs);
                    }
                  },
                  itemBuilder: (_) => [
                        if (widget.openArtistInfo != null)
                          const PopupMenuItem(
                              value: 'artist', child: Text('歌手主页')),
                        if (widget.download != null && songs.isNotEmpty)
                          const PopupMenuItem(
                              value: 'download', child: Text('下载全部歌曲')),
                        const PopupMenuItem(
                            value: 'refresh', child: Text('刷新详情')),
                      ]))
        ]),
      ]));

  Widget _heading(List<Song> songs, double width) {
    final count = widget.count ?? widget.songs.length;
    final artist = widget.artist;
    final description = widget.description;
    return Column(children: [
      SizedBox(height: (width * .754).clamp(180.0, 330.0)),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 19),
          child: Text(widget.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  height: 1.25,
                  fontWeight: FontWeight.bold,
                  shadows: [Shadow(blurRadius: 8, color: Colors.black54)]))),
      if (widget.album && artist != null && artist.isNotEmpty) ...[
        const SizedBox(height: 5),
        Text(artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 12, height: 1.25)),
      ],
      const SizedBox(height: 5),
      Text(
          widget.loading && widget.count == null
              ? '加载中…'
              : '$count${widget.partial && widget.count == null ? '+' : ''} 首歌曲',
          style: const TextStyle(
              color: Colors.white70, fontSize: 11, height: 1.2)),
      const SizedBox(height: 15),
      _actions(songs),
      if (description != null && description.isNotEmpty)
        Padding(
            padding: const EdgeInsets.fromLTRB(25, 13, 25, 0),
            child: GestureDetector(
                onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                        title: Text(widget.title),
                        scrollable: true,
                        content: Text(description))),
                child: Text(description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 12, height: 1.3)))),
      const SizedBox(height: 18),
    ]);
  }

  Widget _row(List<Song> songs, int index) {
    final song = songs[index];
    void play() => _play(songs, index);
    void more() => showSongActions(context, song: song, onPlay: play);
    return InkWell(
        onTap: play,
        onLongPress: more,
        child: Container(
            constraints: const BoxConstraints(minHeight: 50.5),
            padding: const EdgeInsets.only(left: 12, right: 6),
            child: Row(children: [
              if (widget.album)
                SizedBox(
                    width: 23,
                    child: Center(
                        child: Text('${index + 1}',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 13))))
              else
                AsyncCover(url: song.album.picUrl, size: 39, radius: 6),
              const SizedBox(width: 11),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Text(song.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            height: 1.4,
                            fontWeight: FontWeight.w500)),
                    Text(
                        [song.artistNames, if (!widget.album) song.album.name]
                            .where((s) => s.isNotEmpty)
                            .join(' - '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 11, height: 1.45)),
                  ])),
              _icon('歌曲操作', Icons.more_horiz, more),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final visible = order.apply(widget.songs, query ?? '');
    final width = MediaQuery.sizeOf(context).width;
    final size = width.clamp(240.0, 440.0);
    final cover = AsyncCover(
        url: widget.artwork,
        size: double.infinity,
        radius: 0,
        memCacheWidth: 1272);
    return Scaffold(
        backgroundColor: const Color(0xff1c1d22),
        body: Stack(fit: StackFit.expand, children: [
          ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 60, sigmaY: 60),
              child: cover),
          const ColoredBox(color: Colors.black54),
          CustomScrollView(
              controller: widget.controller,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (query == null)
                  SliverToBoxAdapter(
                      child: Stack(children: [
                    Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: size,
                        child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.black,
                                      Colors.black,
                                      Colors.transparent
                                    ],
                                    stops: [
                                      0,
                                      .5,
                                      1
                                    ]).createShader(rect),
                            child: cover)),
                    Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: size,
                        child: const DecoratedBox(
                            decoration: BoxDecoration(
                                gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                              Colors.transparent,
                              Colors.transparent,
                              Colors.black38,
                              Colors.transparent
                            ],
                                    stops: [
                              0,
                              .45,
                              .78,
                              1
                            ])))),
                    _heading(visible, width),
                  ]))
                else
                  SliverToBoxAdapter(
                      child: Padding(
                          padding: EdgeInsets.fromLTRB(16,
                              MediaQuery.paddingOf(context).top + 60, 16, 12),
                          child: TextField(
                              autofocus: true,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(
                                  hintText: '搜索歌曲、歌手或专辑',
                                  hintStyle: TextStyle(color: Colors.white60)),
                              onChanged: (value) =>
                                  setState(() => query = value)))),
                if (widget.loading)
                  const SliverToBoxAdapter(
                      child: Center(child: CircularProgressIndicator()))
                else if (widget.failed)
                  SliverToBoxAdapter(
                      child: Center(
                          child: TextButton(
                              onPressed: widget.refresh,
                              child: const Text('加载失败，点击重试',
                                  style: TextStyle(color: Colors.white)))))
                else if (visible.isEmpty)
                  SliverToBoxAdapter(
                      child: Center(
                          child: Text(query == null ? '暂无歌曲' : '没有找到相关歌曲',
                              style: const TextStyle(color: Colors.white70))))
                else
                  SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, index) => _row(visible, index)),
                if (widget.footer != null) widget.footer!,
                const SliverToBoxAdapter(child: SizedBox(height: 128)),
              ]),
          Positioned(top: 0, left: 0, right: 0, child: _toolbar()),
        ]));
  }
}
