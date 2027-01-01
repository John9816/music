import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/models/song.dart';

import '../../widgets/async_cover.dart';

ButtonStyle desktopBrowseLinkStyle(BuildContext context) =>
    TextButton.styleFrom(
      foregroundColor:
          Theme.of(context).colorScheme.onSurface.withValues(alpha: .5),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      minimumSize: const Size(0, 28),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      textStyle: Theme.of(context)
          .textTheme
          .labelLarge
          ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
    );

class DesktopMoodIcon extends StatelessWidget {
  const DesktopMoodIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: const Size.square(24),
      painter:
          _MoodPainter(scheme.onSurface.withValues(alpha: .87), scheme.surface),
    );
  }
}

class _MoodPainter extends CustomPainter {
  const _MoodPainter(this.ink, this.cutout);
  final Color ink, cutout;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(const Offset(12, 12), 10, Paint()..color = ink);
    final paint = Paint()
      ..color = cutout
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7;
    for (final x in [9.0, 15.0]) {
      canvas.drawLine(Offset(x, 9), Offset(x, 10.5), paint);
    }
    canvas.drawPath(
        Path()
          ..moveTo(8.6, 16)
          ..quadraticBezierTo(12, 12, 15.4, 16),
        paint);
  }

  @override
  bool shouldRepaint(_MoodPainter oldDelegate) =>
      ink != oldDelegate.ink || cutout != oldDelegate.cutout;
}

class DesktopBrowseLink extends StatelessWidget {
  const DesktopBrowseLink(this.label, {super.key, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
        style: desktopBrowseLinkStyle(context),
        onPressed: onPressed,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label),
          const SizedBox(width: 4),
          const Icon(CupertinoIcons.chevron_right, size: 9),
        ]),
      );
}

class DesktopBrowseSectionTitle extends StatelessWidget {
  const DesktopBrowseSectionTitle(
    this.title, {
    super.key,
    this.onOpen,
    this.trailing,
    this.endChevron = false,
  });

  final String title;
  final VoidCallback? onOpen;
  final Widget? trailing;
  final bool endChevron;

  @override
  Widget build(BuildContext context) {
    final label = Text(title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
            fontSize: 21.5, fontWeight: FontWeight.w800, height: 1.3));
    return Padding(
      padding: EdgeInsets.fromLTRB(28, endChevron ? 24 : 31, 28,
          endChevron ? 11 : (onOpen == null ? 14 : 15)),
      child: Row(children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: onOpen == null
                ? Semantics(header: true, child: label)
                : TextButton(
                    onPressed: onOpen,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Row(
                        mainAxisSize:
                            endChevron ? MainAxisSize.max : MainAxisSize.min,
                        children: [
                          if (endChevron)
                            Expanded(child: label)
                          else
                            Flexible(child: label),
                          const SizedBox(width: 7),
                          Icon(CupertinoIcons.chevron_right,
                              size: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: .5)),
                        ]),
                  ),
          ),
        ),
        if (trailing != null)
          TextButtonTheme(
              data: TextButtonThemeData(style: desktopBrowseLinkStyle(context)),
              child: trailing!),
      ]),
    );
  }
}

class DesktopBrowseCoverCard extends StatelessWidget {
  const DesktopBrowseCoverCard({
    super.key,
    required this.title,
    required this.coverUrl,
    required this.onOpen,
    this.subtitle,
    this.onPlay,
  });

  final String title;
  final String? subtitle, coverUrl;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(10),
        child: Semantics(
          label: '打开$title',
          child: AspectRatio(
            aspectRatio: 1,
            child: AsyncCover(url: coverUrl, size: double.infinity, radius: 10),
          ),
        ),
      ),
      const SizedBox(height: 7),
      Row(children: [
        Expanded(
          child: InkWell(
            onTap: onOpen,
            excludeFromSemantics: true,
            child: DesktopBrowseLabels(
              title: title,
              subtitle: subtitle,
              titleLines: onPlay == null ? 2 : 1,
            ),
          ),
        ),
        if (onPlay != null) ...[
          const SizedBox(width: 6),
          DesktopBrowseRoundButton(
            icon: CupertinoIcons.play_fill,
            label: '播放$title',
            onPressed: onPlay,
          ),
        ],
      ]),
    ]);
  }
}

class DesktopBrowseLabels extends StatelessWidget {
  const DesktopBrowseLabels({
    super.key,
    required this.title,
    this.subtitle,
    this.titleLines = 1,
  });

  final String title;
  final String? subtitle;
  final int titleLines;

  @override
  Widget build(BuildContext context) {
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title,
              maxLines: titleLines,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          if (subtitle?.isNotEmpty == true)
            Text(subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]);
  }
}

class DesktopBrowseRoundButton extends StatelessWidget {
  const DesktopBrowseRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.background,
    this.size = 32,
  });
  final Color? background;
  final double size;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        onPressed: onPressed,
        tooltip: label,
        icon: Icon(icon, size: 13),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: background ?? ink.withValues(alpha: .06),
          disabledBackgroundColor: ink.withValues(alpha: .035),
        ),
      ),
    );
  }
}

ButtonStyle desktopPlaybackButtonStyle(BuildContext context) {
  final ink = Theme.of(context).colorScheme.onSurface;
  return FilledButton.styleFrom(
    backgroundColor: ink,
    foregroundColor: Theme.of(context).colorScheme.surface,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: const Size(0, 34),
    visualDensity: VisualDensity.standard,
    padding: const EdgeInsets.symmetric(horizontal: 16),
  );
}

class DesktopChartPreview extends StatelessWidget {
  const DesktopChartPreview({
    super.key,
    required this.title,
    required this.coverUrl,
    required this.tracks,
    required this.onOpen,
    required this.onRetry,
  });

  final String title;
  final String? coverUrl;
  final Future<List<Song>> tracks;
  final VoidCallback onOpen, onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(12);
    return Material(
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      color: scheme.onSurface.withValues(alpha: .045),
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              AsyncCover(url: coverUrl, size: 40, radius: 7),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700))),
              const Icon(CupertinoIcons.chevron_right, size: 10),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<Song>>(
                future: tracks,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('正在加载'),
                    );
                  }
                  if (snapshot.hasError) {
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                          onPressed: onRetry, child: const Text('重试预览')),
                    );
                  }
                  final songs = snapshot.data ?? const <Song>[];
                  if (songs.isEmpty) return const Text('暂无歌曲');
                  return Column(children: [
                    for (final (index, song) in songs.take(3).indexed)
                      Expanded(
                        child: Row(children: [
                          SizedBox(
                              width: 20,
                              child: Text('${index + 1}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant))),
                          Expanded(
                              child: DesktopBrowseLabels(
                            title: song.name,
                            subtitle: song.artistNames,
                          )),
                        ]),
                      ),
                  ]);
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Keep trackpad scrolling available and expose page arrows on mouse hover.
class DesktopBrowseShelf extends StatefulWidget {
  const DesktopBrowseShelf({
    super.key,
    required this.count,
    required this.columns,
    required this.coverSize,
    required this.itemBuilder,
  });
  final int count, columns;
  final double coverSize;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<DesktopBrowseShelf> createState() => _DesktopBrowseShelfState();
}

class _DesktopBrowseShelfState extends State<DesktopBrowseShelf> {
  final _scroll = ScrollController();
  bool _hovered = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _page(int direction) {
    final offset =
        _scroll.offset + direction * (widget.coverSize + 16) * widget.columns;
    final end = _scroll.position.maxScrollExtent;
    final target = offset.clamp(0.0, end);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Stack(fit: StackFit.expand, children: [
          ScrollConfiguration(
            behavior:
                ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: ListView.separated(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 28),
              itemCount: widget.count,
              separatorBuilder: (_, __) => const SizedBox(width: 16),
              itemBuilder: (context, index) => SizedBox(
                  width: widget.coverSize,
                  child: widget.itemBuilder(context, index)),
            ),
          ),
          if (_hovered && widget.count > widget.columns)
            AnimatedBuilder(
                animation: _scroll,
                builder: (context, _) {
                  final ready = _scroll.hasClients &&
                      _scroll.position.hasContentDimensions;
                  final max = ready ? _scroll.position.maxScrollExtent : 0;
                  return Stack(children: [
                    if (ready && _scroll.offset > .5) _arrow(-1),
                    if (ready && _scroll.offset < max - .5) _arrow(1),
                  ]);
                }),
        ]),
      );

  Widget _arrow(int direction) {
    final left = direction < 0;
    return Positioned(
      left: left ? 11 : null,
      right: left ? null : 11,
      top: widget.coverSize / 2 - 17,
      child: Material(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: .93),
        elevation: 4,
        shape: const CircleBorder(),
        child: SizedBox.square(
          dimension: 34,
          child: IconButton(
            tooltip: left ? '向左翻页' : '向右翻页',
            padding: EdgeInsets.zero,
            icon: Icon(
                left
                    ? CupertinoIcons.chevron_left
                    : CupertinoIcons.chevron_right,
                size: 15),
            onPressed: () => _page(direction),
          ),
        ),
      ),
    );
  }
}
