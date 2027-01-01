import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/music_social_api.dart';
import '../../core/api/user_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../widgets/glass.dart';
import 'listening_report_view.dart';

class ProfileSummaryCard extends StatefulWidget {
  const ProfileSummaryCard(
      {super.key,
      required this.onTap,
      this.compact = false,
      this.userApi,
      this.socialApi,
      this.onReport});
  final VoidCallback onTap;
  final bool compact;
  final ValueChanged<Future<ListeningReport>>? onReport;
  final UserApi? userApi;
  final MusicSocialApi? socialApi;
  @override
  State<ProfileSummaryCard> createState() => _ProfileSummaryCardState();
}

class _ProfileSummaryCardState extends State<ProfileSummaryCard>
    with SingleTickerProviderStateMixin {
  AnimationController? _animation;
  Offset _tilt = Offset.zero;

  @override
  void dispose() {
    _animation?.dispose();
    super.dispose();
  }

  late final _userApi = widget.userApi ?? UserApi();
  late final _socialApi = widget.socialApi ?? MusicSocialApi();
  AuthController? _auth;
  String? _token;
  int? _session;
  int _version = 0;
  int? _songCount, _seconds;
  Future<ListeningReport>? _report;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthController>();
    if (identical(_auth, auth) &&
        _token == auth.token &&
        _session == auth.sessionGeneration) {
      return;
    }
    _auth = auth;
    _token = auth.token;
    _session = auth.sessionGeneration;
    _load();
  }

  void _load() {
    final auth = _auth!;
    final token = _token;
    final session = _session;
    final version = ++_version;
    _songCount = null;
    _seconds = null;
    _failed = false;
    _report = null;
    if (token == null) return;
    bool current() =>
        mounted &&
        identical(_auth, auth) &&
        identical(context.read<AuthController>(), auth) &&
        _token == token &&
        auth.token == token &&
        auth.sessionGeneration == session &&
        _version == version;
    final history = _userApi.getHistory(token);
    final time = _socialApi.getMyListenTime(token);
    _report =
        (history, time).wait.then((pair) => ListeningReport(pair.$1, pair.$2));
    // The card handles failures even when the report has not been opened.
    _report!.ignore();
    history.then((items) {
      if (!current()) return;
      final keys = items
          .map((item) => '${item['source']}:${item['songId'] ?? item['id']}')
          .toSet();
      setState(() => _songCount = keys.length);
    }, onError: (Object _, StackTrace __) {
      if (current()) setState(() => _failed = true);
    });
    time.then((data) {
      if (current()) setState(() => _seconds = data.totalSec);
    }, onError: (Object _, StackTrace __) {
      if (current()) setState(() => _failed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final loggedIn = context.watch<AuthController>().isLoggedIn;
    final onTap = _failed
        ? () {
            if (_failed) setState(_load);
          }
        : () {
            if (loggedIn && _report != null && widget.onReport != null) {
              widget.onReport!(_report!);
            } else {
              widget.onTap();
            }
          };
    if (widget.compact) {
      final hours = _seconds == null ? '—' : (_seconds! ~/ 3600).toString();
      final tracks = _songCount?.toString() ?? '—';
      return TextButton(
        style: TextButton.styleFrom(
          backgroundColor: scheme.onSurface.withValues(alpha: .05),
          foregroundColor: scheme.onSurface,
          visualDensity: VisualDensity.standard,
          minimumSize: const Size(0,30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        ),
        onPressed: onTap,
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(_failed ? '获取失败，点击重试' : '累计收听 $hours 小时 · $tracks 首',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            if (!_failed) ...[
              SizedBox(height: 11, child: VerticalDivider(width: 1, thickness: .5, color: scheme.outlineVariant)),
              const Text('听歌报告',style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const Icon(Icons.chevron_right, size: 13),
            ],
          ],
        ),
      );
    }
    final dark = scheme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final flow = _animation ??= AnimationController(
        vsync: this, duration: const Duration(seconds: 3))
      ..forward();
    return AnimatedBuilder(
      animation: flow,
      builder: (context, child) {
        final t = reduceMotion ? .5 : flow.value;
        final begin = Alignment(-1 + 2 * t + _tilt.dx, -1 + _tilt.dy);
        final end = Alignment(1 - 2 * t - _tilt.dx, 1 - _tilt.dy);
        return Listener(
          onPointerMove: (d) => setState(() {
            _tilt = Offset(
              (_tilt.dx + d.delta.dx / 160).clamp(-.6, .6),
              (_tilt.dy + d.delta.dy / 160).clamp(-.6, .6),
            );
          }),
          onPointerUp: (_) => setState(() => _tilt = Offset.zero),
          onPointerCancel: (_) => setState(() => _tilt = Offset.zero),
          child: Container(
            key: const ValueKey('profile-flow-card'),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(begin: begin, end: end, colors: [
                dark ? const Color(0xFF22332A) : const Color(0xFFDCE9DE),
                dark ? const Color(0xFF2E4A3C) : const Color(0xFFF3EAD2),
                dark ? const Color(0xFF1C2A33) : const Color(0xFFD9E6E4),
              ]),
              border: Border.all(
                  color: (dark
                          ? const Color(0xFF9DB8A4)
                          : const Color(0xFF5F7A68))
                      .withValues(alpha: .45),
                  width: .7),
            ),
            child: child,
          ),
        );
      },
      child: MusicGlassSurface(
      key: const ValueKey('profile-summary-card'),
      radius: BorderRadius.circular(16),
      tint: scheme.surfaceContainer.withValues(alpha: .55),
      child: Semantics(
        button: true,
        label: _failed ? '听歌数据获取失败，点击重试' : '查看听歌数据报告',
        child: GPressScale(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 78.6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
              child: loggedIn
                  ? IntrinsicHeight(
                      child: Row(children: [
                      Expanded(
                          child: _stat(context, _songCount?.toString() ?? '—',
                              ' 首', '听过的歌曲')),
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: VerticalDivider(
                              width: .5,
                              thickness: .5,
                              color: scheme.onSurfaceVariant
                                  .withValues(alpha: .5))),
                      Expanded(
                          child: _stat(
                              context,
                              _seconds == null
                                  ? '—'
                                  : (_seconds! ~/ 3600).toString(),
                              _seconds == null
                                  ? ' 小时'
                                  : ' 小时 ${_seconds! ~/ 60 % 60} 分',
                              '累计收听')),
                    ]))
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('查看听歌数据报告', style: TextStyle(fontSize: 14)),
                      const SizedBox(height: 5),
                      Text('登录后查看听歌时长与排名',
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant)),
                    ]),
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _stat(BuildContext context, String number, String unit, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text.rich(TextSpan(children: [
        TextSpan(
            text: number,
            style: const TextStyle(
                fontSize: 24, height: 1.2, fontWeight: FontWeight.w700)),
        TextSpan(
            text: unit,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
      ])),
      const SizedBox(height: 8),
      Text(_failed && number == '—' ? '获取失败，点击重试' : label,
          style: TextStyle(
              fontSize: 11, height: 1.3, color: scheme.onSurfaceVariant),
          textAlign: TextAlign.center),
    ]);
  }
}
