import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/user_api.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/song_action_menu.dart';
import '../../widgets/song_favorite_button.dart';
import '../home/desktop_navigation.dart';
import '../home/desktop_action_menu.dart';
import '../profile/desktop_library_sort.dart';
import '../search/artist_names_link.dart';
import 'android_detail_sort.dart';

Future<void> playDesktopCollection(
  BuildContext context,
  List<Song> songs, {
  bool shuffle = false,
}) async {
  if (songs.isEmpty) return;
  final player = context.read<PlayerController>();
  if (shuffle) {
    await player.setDesktopShuffle(true);
    if (!context.mounted) return;
  }
  await player.playQueue(songs,
      index: shuffle
          ? (List<int>.generate(songs.length, (i) => i)..shuffle()).first
          : 0);
}

class DesktopCollectionToolbar extends StatelessWidget {
  const DesktopCollectionToolbar(
      {super.key,
      required this.order,
      required this.onChanged,
      required this.onToggleSearch,
      this.searchField,
      this.librarySort,
      this.searchLabel = '搜索歌曲',
      this.showBack = true});
  final DetailOrder order;
  final ValueChanged<DetailOrder> onChanged;
  final VoidCallback onToggleSearch;
  final Widget? searchField, librarySort;
  final String searchLabel;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return DesktopPageToolbar(
      showBack: showBack,
      searchField: searchField,
      actions: searchField != null
          ? Padding(
              padding: const EdgeInsets.only(left: 10),
              child: DesktopActionButton(
                  icon: CupertinoIcons.xmark,
                  size: 44,
                  iconSize: 19,
                  tooltip: '关闭搜索',
                  onPressed: onToggleSearch))
          : Row(mainAxisSize: MainAxisSize.min, children: [
              librarySort ??
                  DesktopLibrarySort(
                    playlist: true,
                    history: false,
                    selected: DesktopLibraryOrder.values
                        .firstWhere((entry) => entry.order == order),
                    onChanged: (entry) => onChanged(entry.order!),
                  ),
              const SizedBox(width: 6),
              DesktopActionButton(
                  icon: CupertinoIcons.search,
                  tooltip: searchLabel,
                  onPressed: onToggleSearch),
            ]),
    );
  }
}

class DesktopTrackSearch extends StatefulWidget {
  const DesktopTrackSearch(
      {super.key, required this.query, required this.onChanged});
  final String query;
  final ValueChanged<String> onChanged;

  @override
  State<DesktopTrackSearch> createState() => _DesktopTrackSearchState();
}

class _DesktopTrackSearchState extends State<DesktopTrackSearch> {
  final _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(17);
    return ListenableBuilder(
      listenable: _focus,
      builder: (_, child) => Container(
        key: const ValueKey('desktop-track-search'),
        height: 44,
        decoration: BoxDecoration(
          color: Color.alphaBlend(scheme.onSurface.withValues(alpha: .065),
              desktopPageColor(context)),
          borderRadius: radius,
          boxShadow: _focus.hasFocus
              ? const [
                  BoxShadow(
                      color: Color(0x442181ef), blurRadius: 9, spreadRadius: 5),
                  BoxShadow(color: Color(0xff3789e7), spreadRadius: 3),
                  BoxShadow(color: Color(0xffb0d2fa), spreadRadius: 1.5),
                ]
              : null,
        ),
        child: child,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _focus.requestFocus,
        child: Row(children: [
          SizedBox(
            width: 40,
            child: Icon(CupertinoIcons.search,
                size: 18, color: scheme.onSurfaceVariant),
          ),
          Expanded(
            child: TextFormField(
              focusNode: _focus,
              initialValue: widget.query,
              onChanged: widget.onChanged,
              style: const TextStyle(fontSize: 16, height: 1.3),
              cursorColor: const Color(0xffff2d55),
              decoration: InputDecoration(
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
                filled: false,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: '搜索歌名、歌手或专辑',
                hintStyle:
                    TextStyle(color: scheme.onSurface.withValues(alpha: .38)),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ]),
      ),
    );
  }
}

class DesktopPlaylistBookmark extends StatelessWidget {
  const DesktopPlaylistBookmark(
      {super.key, required this.saved, required this.onPressed});
  final bool saved;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) {
    final ink = saved ? desktopAccent : Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: 40,
      child: IconButton(
        tooltip: saved ? '取消收藏' : '收藏歌单',
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          foregroundColor: ink,
          backgroundColor:
              saved ? ink.withValues(alpha: .1) : Colors.transparent,
          side: BorderSide(
              width: .5, color: ink.withValues(alpha: saved ? .2 : .08)),
        ),
        icon: Icon(
            saved ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
            size: 20),
      ),
    );
  }
}

class DesktopPlaylistActions extends StatefulWidget {
  const DesktopPlaylistActions({
    super.key,
    required this.songs,
    required this.onDownload,
    this.api,
    this.playlistId,
    this.extra = const [],
    this.onExtra,
  });
  final List<Song> songs;
  final UserApi? api;
  final String? playlistId;
  final VoidCallback? onDownload;
  final List<PopupMenuEntry<String>> extra;
  final ValueChanged<String>? onExtra;

  @override
  State<DesktopPlaylistActions> createState() => _DesktopPlaylistActionsState();
}

class _DesktopPlaylistActionsState extends State<DesktopPlaylistActions> {
  bool _saving = false;
  @override
  Widget build(BuildContext context) => DesktopMoreButton<String>(
        tooltip: '更多操作',
        width: 208,
        items: [
          desktopMenuItem('save', '收藏全部到歌单', CupertinoIcons.text_badge_plus,
              enabled: !_saving && widget.songs.isNotEmpty, compact: true),
          desktopMenuItem('download', '全部下载', CupertinoIcons.arrow_down_circle,
              enabled: widget.songs.isNotEmpty && widget.onDownload != null,
              compact: true),
          ...widget.extra,
        ],
        onSelected: (value) async {
          if (value == 'save') {
            if (_saving) return;
            setState(() => _saving = true);
            try {
              await showAddSongsToPlaylist(context,
                  songs: widget.songs,
                  userApi: widget.api,
                  excludePlaylistId: widget.playlistId);
            } finally {
              if (mounted) setState(() => _saving = false);
            }
          } else if (value == 'download') {
            widget.onDownload?.call();
          } else {
            widget.onExtra?.call(value);
          }
        },
      );
}

class DesktopTrackHeading extends StatelessWidget {
  const DesktopTrackHeading({super.key, this.filtered = false, this.onFilter});
  final bool filtered;
  final ValueChanged<bool>? onFilter;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Container(
      constraints: const BoxConstraints(minHeight: 47),
      decoration: BoxDecoration(
          border: Border(
              top: BorderSide(color: ink.withValues(alpha: .09), width: .5))),
      child: Row(children: [
        const Expanded(
            child: Text('歌曲',
                style: TextStyle(
                    fontSize: 16, height: 1.4, fontWeight: FontWeight.w700))),
        if (onFilter != null)
          Semantics(
              selected: filtered,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  foregroundColor: filtered ? desktopAccent : ink,
                  minimumSize: const Size(0, 30),
                  visualDensity: VisualDensity.standard,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  iconSize: 14,
                ),
                onPressed: () => onFilter!(!filtered),
                icon: Icon(
                    filtered ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                    size: 14),
                label: const Text('只看喜欢',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              )),
      ]),
    );
  }
}

class DesktopCollectionHero extends StatelessWidget {
  const DesktopCollectionHero({
    super.key,
    required this.type,
    required this.title,
    required this.coverUrl,
    required this.metadata,
    required this.songs,
    required this.actions,
    this.description,
    this.fallbackIcon,
    this.neutralDot = false,
  });

  final String type, title, metadata;
  final String? description, coverUrl;
  final IconData? fallbackIcon;
  final bool neutralDot;
  final List<Song> songs;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final compact = box.maxWidth < 525;
      final coverSize = compact ? 128.0 : 208.0;
      final ink = scheme.onSurface;
      final hasDescription = description?.trim().isNotEmpty == true;
      return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        DecoratedBox(
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x16000000),
                    offset: Offset(0, 9),
                    blurRadius: 20)
              ]),
          child: (coverUrl == null || coverUrl!.isEmpty) && fallbackIcon != null
              ? Container(
                  width: coverSize,
                  height: coverSize,
                  decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(16)),
                  child: Icon(fallbackIcon,
                      size: coverSize * .35, color: scheme.onPrimaryContainer))
              : AsyncCover(url: coverUrl, size: coverSize, radius: 16),
        ),
        SizedBox(width: compact ? 18 : 30),
        Expanded(
            child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: coverSize),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(children: [
                        CircleAvatar(
                            radius: 3,
                            backgroundColor: neutralDot
                                ? scheme.onSurfaceVariant
                                : const Color(0xffb64a42)),
                        const SizedBox(width: 7),
                        Text(type,
                            style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant)),
                      ]),
                      Text(title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: compact ? 24 : 30,
                              height: 1.2)),
                      Text(metadata,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              height: 1.45,
                              color: scheme.onSurfaceVariant)),
                      if (hasDescription)
                        _DesktopDescription(
                            title: title, description: description!.trim()),
                      Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            FilledButton(
                              style: FilledButton.styleFrom(
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  visualDensity: VisualDensity.standard,
                                  minimumSize: const Size(136, 40),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14),
                                  shape: const StadiumBorder(),
                                  backgroundColor: ink,
                                  foregroundColor:
                                      scheme.brightness == Brightness.dark
                                          ? Colors.black
                                          : Colors.white),
                              onPressed: songs.isEmpty
                                  ? null
                                  : () => playDesktopCollection(context, songs),
                              child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(CupertinoIcons.play_fill, size: 15),
                                    SizedBox(width: 7),
                                    Text('播放全部',
                                        style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600)),
                                  ]),
                            ),
                            SizedBox.square(
                                dimension: 40,
                                child: IconButton(
                                    tooltip: '随机播放',
                                    padding: EdgeInsets.zero,
                                    style: IconButton.styleFrom(
                                        side: BorderSide(
                                            color: ink.withValues(alpha: .08),
                                            width: .5)),
                                    icon: const Icon(CupertinoIcons.shuffle,
                                        size: 18),
                                    onPressed: songs.isEmpty
                                        ? null
                                        : () => playDesktopCollection(
                                            context, songs,
                                            shuffle: true))),
                            ...actions,
                          ]),
                    ]))),
      ]);
    });
  }
}

class _DesktopDescription extends StatelessWidget {
  const _DesktopDescription({required this.title, required this.description});
  final String title, description;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
        fontSize: 14,
        height: 1.45,
        color: Theme.of(context).colorScheme.onSurfaceVariant);
    return LayoutBuilder(builder: (context, box) {
      final measure = TextPainter(
        text: TextSpan(text: description, style: style),
        maxLines: 2,
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout(maxWidth: box.maxWidth);
      final overflow = measure.didExceedMaxLines;
      measure.dispose();
      if (!overflow) return Text(description, style: style);
      return InkWell(
        onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
                  title: Text(title),
                  content: SizedBox(
                      width: 480,
                      child: SingleChildScrollView(
                          child: SelectableText(description))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('关闭'))
                  ],
                )),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
              child: Text(description,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: style)),
          const SizedBox(width: 4),
          const Text('全文',
              style: TextStyle(
                  fontSize: 13, height: 1.55, fontWeight: FontWeight.w600)),
          const SizedBox(width: 3),
          const Padding(
              padding: EdgeInsets.only(bottom: 5),
              child: Icon(CupertinoIcons.chevron_right, size: 10)),
        ]),
      );
    });
  }
}

/// Both the headings and cells use the same tracks. The leading artwork and
/// trailing actions keep their widths when the artist or album column hides.
class _TrackColumns extends StatelessWidget {
  const _TrackColumns(
      {required this.number,
      required this.title,
      required this.artist,
      required this.album,
      required this.duration,
      this.artwork,
      this.actions});
  final Widget number, title, artist, album, duration;
  final Widget? artwork, actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 660;
        final showArtist = box.maxWidth >= 530;
        final header = artwork == null;
        Widget column(int flex, Widget child) => Expanded(
            flex: flex,
            child: Padding(
                padding: const EdgeInsets.only(right: 10), child: child));
        return Row(children: [
          SizedBox(
              width: wide ? 72 : 40,
              child: Padding(
                  padding: EdgeInsets.only(
                      right: header
                          ? 0
                          : wide
                              ? 20
                              : 8),
                  child: Align(
                      alignment:
                          header ? Alignment.center : Alignment.centerRight,
                      child: number))),
          SizedBox(width: 34, child: artwork),
          const SizedBox(width: 10),
          column(41, title),
          if (showArtist) column(28, artist),
          if (wide) column(31, album),
          SizedBox(width: wide ? 64 : 48, child: Center(child: duration)),
          SizedBox(width: 68, child: actions),
        ]);
      });
}

class DesktopTrackTableHeader extends StatelessWidget {
  const DesktopTrackTableHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant);
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      decoration: BoxDecoration(
          border: Border(
              bottom: BorderSide(
                  width: .5, color: scheme.onSurface.withValues(alpha: .09)))),
      child: _TrackColumns(
        number: Text('#', style: style),
        title: Text('歌曲', style: style),
        artist: Text('艺人', style: style),
        album: Text('专辑', style: style),
        duration: Text('时长', style: style),
      ),
    );
  }
}

class DesktopTrackTableRow extends StatefulWidget {
  const DesktopTrackTableRow({
    super.key,
    required this.song,
    required this.index,
    required this.onPlay,
    this.onRemove,
    this.removeLabel = '从歌单移除',
    this.showFavorite = true,
    this.userApi,
    this.playCount,
  });

  final Song song;
  final int index;
  final int? playCount;
  final VoidCallback onPlay;
  final Future<void> Function()? onRemove;
  final String removeLabel;
  final bool showFavorite;
  final UserApi? userApi;

  @override
  State<DesktopTrackTableRow> createState() => _DesktopTrackTableRowState();
}

class _DesktopTrackTableRowState extends State<DesktopTrackTableRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scheme = Theme.of(context).colorScheme;
        final song = widget.song;
        final secondary =
            TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
        final badges = song.availableQualities
            .map((quality) => quality.toLowerCase())
            .toSet();
        final quality = badges.contains('hires')
            ? 'Hi-Res'
            : badges.contains('lossless')
                ? 'SQ'
                : null;
        final seconds = song.durationMs ~/ 1000;
        final duration = seconds <= 0
            ? '—'
            : '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
        final active = _hovered || _focused;
        final radius = BorderRadius.circular(9);
        final rowHeight = (MediaQuery.textScalerOf(context).scale(14) *
                    (box.maxWidth < 530 ? 2.8 : 1.4) +
                10)
            .clamp(48.0, double.infinity);
        return Focus(
          canRequestFocus: false,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: Material(
            borderRadius: radius,
            color: widget.index.isOdd
                ? scheme.onSurface.withValues(alpha: .026)
                : Colors.transparent,
            child: InkWell(
              onHover: (hovered) => setState(() => _hovered = hovered),
              onTap: widget.onPlay,
              borderRadius: radius,
              child: SizedBox(
                  height: rowHeight,
                  child: _TrackColumns(
                    number: active
                        ? const Icon(CupertinoIcons.play_fill, size: 13)
                        : Text('${widget.index + 1}', style: secondary),
                    artwork:
                        AsyncCover(url: song.album.picUrl, size: 34, radius: 5),
                    title: Row(children: [
                      if (widget.playCount != null && box.maxWidth >= 420) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                              color: scheme.onSurface.withValues(alpha: .06),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  width: .5,
                                  color:
                                      scheme.onSurface.withValues(alpha: .06))),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(CupertinoIcons.headphones,
                                size: 11, color: scheme.onSurfaceVariant),
                            const SizedBox(width: 3),
                            Text('${widget.playCount}',
                                style: secondary.copyWith(
                                    fontSize: 11,
                                    height: 1.2,
                                    fontWeight: FontWeight.w600)),
                          ]),
                        ),
                        const SizedBox(width: 7),
                      ],
                      Expanded(
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(song.name,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.fade,
                                style: const TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.w600)),
                            if (box.maxWidth < 530)
                              Text(song.artistNames,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: secondary),
                          ])),
                      if (quality != null &&
                          box.maxWidth >= 420 &&
                          widget.playCount == null)
                        Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                color: quality == 'Hi-Res'
                                    ? const Color(0x1fb99043)
                                    : scheme.onSurface.withValues(alpha: .06)),
                            child: Text(quality,
                                style: TextStyle(
                                    fontSize: 10.5,
                                    height: 1.2,
                                    color: quality == 'Hi-Res'
                                        ? (scheme.brightness == Brightness.dark
                                            ? const Color(0xffdec48e)
                                            : const Color(0xff927037))
                                        : scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w700))),
                    ]),
                    artist: ArtistNamesLink(
                        artists: song.artists,
                        source: song.source,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: secondary),
                    album: Text(song.album.name,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        style: secondary),
                    duration: Text(duration, style: secondary),
                    actions: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (widget.showFavorite)
                            Flexible(
                                child: SongFavoriteButton(
                                    song: song,
                                    api: widget.userApi,
                                    compact: true,
                                    showInactive: active))
                          else if (widget.onRemove != null)
                            Flexible(
                                child: IconButton(
                              padding: EdgeInsets.zero,
                              onPressed: widget.onRemove,
                              tooltip: widget.removeLabel,
                              icon: const Icon(CupertinoIcons.heart_fill,
                                  size: 15, color: Color(0xffff2d55)),
                            )),
                          Flexible(
                              child: Opacity(
                                  opacity: active ? 1 : 0,
                                  alwaysIncludeSemantics: true,
                                  child: SongActionButton(
                                      song: song,
                                      horizontal: true,
                                      onPlay: widget.onPlay,
                                      onRemove: widget.onRemove,
                                      removeLabel: widget.removeLabel,
                                      showFavoriteAction:
                                          widget.showFavorite))),
                        ]),
                  )),
            ),
          ),
        );
      });
}
