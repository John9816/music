import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import '../../core/models/song.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';

List<Song> visibleCollectionSongs(List<Song> songs, String query, String sort) {
  final key = query.trim().toLowerCase();
  final visible = songs
      .where((s) =>
          key.isEmpty ||
          s.name.toLowerCase().contains(key) ||
          s.artistNames.toLowerCase().contains(key))
      .toList();
  if (sort == 'name') visible.sort((a, b) => a.name.compareTo(b.name));
  if (sort == 'artist') {
    visible.sort((a, b) => a.artistNames.compareTo(b.artistNames));
  }
  return visible;
}

Future<String?> showCollectionSort(BuildContext context) {
  final top = MediaQuery.paddingOf(context).top + GToolbar.height;
  return showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
          MediaQuery.sizeOf(context).width - 120, top, 16, 0),
      items: const [
        PopupMenuItem(value: 'default', child: Text('按添加顺序')),
        PopupMenuItem(value: 'name', child: Text('按歌曲名')),
        PopupMenuItem(value: 'artist', child: Text('按歌手'))
      ]);
}

class CollectionHeader extends StatelessWidget {
  const CollectionHeader(
      {super.key,
      required this.title,
      required this.detail,
      this.cover,
      this.history = false,
      this.loading = false});
  final bool history;
  final String title, detail;
  final String? cover;
  final bool loading;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final viewport = MediaQuery.sizeOf(context);
    final hasArt = cover?.trim().isNotEmpty == true;
    final android = Theme.of(context).platform == TargetPlatform.android;
    final height = (viewport.width * (android ? (history ? .65 : .75) : (hasArt ? .86 : .75)))
        .clamp(110.0, (viewport.height * .41).clamp(110.0, 400.0));
    final base = android && scheme.brightness == Brightness.dark
        ? const Color(0xff1b1b1f)
        : scheme.surfaceContainerLowest;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
          key: const ValueKey('user-library-hero-artwork'),
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            if (hasArt)
              AsyncCover(url: cover, size: double.infinity, radius: 0)
            else if (loading)
              const GSkeleton(radius: 0)
            else
              ColoredBox(
                  color: scheme.brightness == Brightness.dark
                      ? const Color(0xff46454a)
                      : scheme.surfaceContainerHighest,
                  child: Align(
                      alignment: android ? const Alignment(0, .67) : const Alignment(0, .41),
                      child: Icon(CupertinoIcons.music_note_2,
                          size: height * (android ? .50 : .48),
                          color: scheme.onSurface.withValues(alpha: .67)))),
            IgnorePointer(
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: android ? const [.65, 1] : const [.52, 1],
                            colors: [base.withValues(alpha: 0), base])))),
          ])),
      Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
          child: Semantics(
              header: true,
              child: Text(title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: android ? 20 : 22,
                      height: 1.16,
                      fontWeight: FontWeight.w700)))),
      if (detail.isNotEmpty)
        Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: Text(detail,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)))
      else
        SizedBox(height: android ? 21 : 24),
    ]);
  }
}

class CollectionPlaybackButtons extends StatelessWidget {
  const CollectionPlaybackButtons(
      {super.key, this.onPlay, this.onShuffle, this.extra = const []});
  final VoidCallback? onPlay, onShuffle;
  final List<Widget> extra;
  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final android = Theme.of(context).platform == TargetPlatform.android;
    final screen = MediaQuery.sizeOf(context).width;
    final diameter = android ? 41.5 : 48.0;
    final gap = screen < 360 ? 6.0 : (android ? 10.9 : 12.0);
    final width = (screen - 24 - (diameter + gap) * (1 + extra.length))
        .clamp(96.0, android ? 144.5 : 160.0);
    Widget round(Widget child) => Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ink.withValues(alpha: .13),
            border: Border.all(color: ink.withValues(alpha: .18))),
        child: child);
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: gap,
            runSpacing: 6,
            children: [
              round(IconButton(
                  tooltip: '随机播放',
                  icon: const Icon(CupertinoIcons.shuffle),
                  onPressed: onShuffle)),
              Tooltip(
                  message: '播放全部',
                  child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          minimumSize: Size(width, diameter),
                          tapTargetSize: android ? MaterialTapTargetSize.shrinkWrap : null,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          foregroundColor: ink,
                          backgroundColor: ink.withValues(alpha: .28),
                          disabledBackgroundColor: ink.withValues(alpha: .26),
                          side: BorderSide(color: ink.withValues(alpha: .32))),
                      onPressed: onPlay,
                      icon: const Icon(CupertinoIcons.play_fill, size: 15),
                      label: const Text('播放',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)))),
              ...extra.map(round),
            ]));
  }
}

class CollectionEmpty extends StatelessWidget {
  const CollectionEmpty(
      {super.key, required this.icon, required this.text, this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final content = Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon,
          size: 29, color: Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(height: 14),
      Text(text,
          textAlign: TextAlign.center,
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w600))
    ]);
    final target = onTap == null
        ? content
        : TextButton(onPressed: onTap, child: content);
    if (Theme.of(context).platform == TargetPlatform.android &&
        MediaQuery.sizeOf(context).width < GBreakpoints.sidebar) {
      return Align(
          alignment: Alignment.topCenter,
          child: Padding(
              padding: EdgeInsets.only(top: onTap == null ? 77 : 69),
              child: target));
    }
    return Center(child: target);
  }
}

class CollectionHint extends StatelessWidget {
  const CollectionHint(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Text(text,
          textAlign: TextAlign.center,
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12)));
}
