import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../widgets/glass.dart';

class MobileFeatureCard extends StatelessWidget {
  const MobileFeatureCard(
      {super.key,
      required this.title,
      required this.subtitle,
      required this.detail,
      required this.onTap,
      this.onPlay,
      this.roaming = false});
  final String title, subtitle, detail;
  final VoidCallback? onTap, onPlay;
  final bool roaming;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.now();
    final dateLabel = roaming
        ? '音乐漫游'
        : '今天 · ${const [
            '周一',
            '周二',
            '周三',
            '周四',
            '周五',
            '周六',
            '周日'
          ][date.weekday - 1]}';
    final large = MediaQuery.textScalerOf(context).scale(28) > 33.6;
    final brand = Wrap(
      spacing: 6.5,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
      Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(5.5)),
          child: const Icon(Icons.graphic_eq_rounded,
              size: 13.5, color: Color(0xFF262629))),
      const Text('DuckMusic',
          style: TextStyle(
              fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700)),
    ]);
    final heading = Text(title,
        style: const TextStyle(
            fontSize: 28, height: 1.18, fontWeight: FontWeight.w800));
    final sub = Text(subtitle,
        maxLines: large ? null : 1,
        overflow: large ? null : TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 12,
            height: 1.3,
            color: Colors.white.withValues(alpha: .90)));
    final detailText = Text(detail,
        style: TextStyle(
            fontSize: 12,
            height: 1.3,
            color: Colors.white.withValues(alpha: .72)));
    final play = Tooltip(
        message: '播放$title',
        excludeFromSemantics: true,
        child: Semantics(
            button: true,
            label: '播放$title',
            child: GPressScale(
                onTap: onPlay ?? onTap,
                child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .20),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: Icon(CupertinoIcons.play_fill,
                          size: 20,
                          color: roaming
                              ? const Color(0xFF154DA8)
                              : const Color(0xFF9E163F)),
                    )))));
    return DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: GPressScale(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              key: ValueKey(
                  roaming ? 'home-roaming-feature' : 'home-daily-feature'),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: .14),
                  width: .6,
                ),
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: const [0, .46, 1],
                    colors: roaming
                        ? const [
                            Color(0xFF1A62EB),
                            Color(0xFF134BC2),
                            Color(0xFF0E348A)
                          ]
                        : const [
                            Color(0xFFDF1350),
                            Color(0xFFF61F62),
                            Color(0xFF9B1239)
                          ]),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: RadialGradient(
                    center: const Alignment(0.15, -0.35),
                    radius: 0.95,
                    colors: [
                      Colors.white.withValues(alpha: .14),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: large
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              brand,
                              const SizedBox(height: 12),
                              Text(dateLabel,
                                  style: const TextStyle(fontSize: 11)),
                              const Spacer(),
                              Row(children: [Expanded(child: heading), play]),
                              const SizedBox(height: 8),
                              sub,
                              const SizedBox(height: 4),
                              detailText,
                            ]))
                    : Stack(children: [
                        Positioned(left: 16, top: 13, child: brand),
                        Positioned(
                            right: 16,
                            top: 15,
                            child: Text(dateLabel,
                                style: TextStyle(
                                    fontSize: 11.5,
                                    color:
                                        Colors.white.withValues(alpha: .84)))),
                        Positioned(left: 16, top: 75, right: 64, child: heading),
                        Positioned(right: 14, top: 69, child: play),
                        Positioned(left: 16, right: 16, bottom: 34, child: sub),
                        Positioned(
                            left: 16, right: 16, bottom: 15, child: detailText),
                      ]),
              ),
            )));
  }
}
