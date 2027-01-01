part of 'desktop_settings_workspace.dart';

class _AccountOverview extends StatefulWidget {
  const _AccountOverview(
      {super.key,
      this.onOpenHistory,
      this.onOpenFavorites,
      required this.onMembership,
      required this.onEdit,
      required this.onReport});
  final VoidCallback? onOpenHistory;
  final VoidCallback? onOpenFavorites;
  final VoidCallback onMembership;
  final ValueChanged<AuthController> onEdit;
  final void Function(AuthController, Future<ListeningReport>) onReport;

  @override
  State<_AccountOverview> createState() => _AccountOverviewState();
}

class _AccountOverviewState extends State<_AccountOverview> {
  (AuthController?, int?, String?)? _session;
  Future<Membership>? _membership;
  Future<ListeningReport>? _report;
  Future<int>? _history, _favorites;
  Future<List<AppNotification>>? _events;
  final _user = UserApi();

  @override
  void initState() {
    super.initState();
    UserPlaylistLibrary.instance.addListener(_changed);
  }

  @override
  void dispose() {
    UserPlaylistLibrary.instance.removeListener(_changed);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthController?>();
    final session = (auth, auth?.sessionGeneration, auth?.token);
    if (_session == session) return;
    _session = session;
    _fetch(auth?.token);
  }

  void refresh() {
    final auth = _session?.$1;
    if (auth == null ||
        _session?.$2 != auth.sessionGeneration ||
        auth.token != _session?.$3) {
      return;
    }
    setState(() => _fetch(auth.token));
  }

  void _fetch(String? token) {
    _membership = null;
    _events = null;
    _report = null;
    _history = null;
    _favorites = null;
    if (token == null || token.isEmpty) return;
    _membership = MembershipApi().getMembership(token);
    _membership!.ignore();
    _events = NotificationApi().getNotifications(token).then((items) => items
        .where((n) => const {'activity', 'event', 'campaign', 'promotion'}
            .contains(n.type?.toLowerCase()))
        .toList());
    _events!.ignore();
    _loadLibrary(token);
  }

  void _loadLibrary(String token) {
    final history = _user.getHistory(token);
    // The history row follows the full list. The listening summary counts distinct tracks.
    _history = history.then((rows) => rows.length);
    _history!.ignore();
    _favorites = _user.getFavorites(token).then((rows) => rows.length);
    _favorites!.ignore();
    _report = (history, MusicSocialApi().getMyListenTime(token))
        .wait
        .then((data) => ListeningReport(data.$1, data.$2));
    _report!.ignore();
  }

  void _changed() {
    final auth = _session?.$1;
    final token = auth?.token;
    if (!mounted ||
        token == null ||
        _session?.$2 != auth?.sessionGeneration ||
        token != _session?.$3) {
      return;
    }
    setState(() => _loadLibrary(token));
  }

  Future<void> _logout(AuthController auth) async {
    final session = auth.sessionGeneration;
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('退出登录？'),
                content: const Text('将退出此设备上的 DuckMusic 账号。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  TextButton(
                      style:
                          TextButton.styleFrom(foregroundColor: desktopAccent),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('退出登录'))
                ]));
    if (ok == true &&
        mounted &&
        identical(auth, context.read<AuthController?>()) &&
        auth.sessionGeneration == session &&
        auth.isLoggedIn) {
      await auth.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController?>();
    final loggedIn = auth != null && auth.isLoggedIn && auth.token != null;
    final c = Theme.of(context).colorScheme;
    final card = c.brightness == Brightness.dark
        ? const Color(0xff2c2c2e)
        : Colors.white;
    final muted = c.onSurfaceVariant;
    final name =
        loggedIn ? auth.username ?? auth.email ?? '已登录' : '登录 DuckMusic';
    final mail = loggedIn ? auth.email ?? '' : '登录后可管理收藏和歌单';
    void login() => _open(context, const LoginView());
    void report() {
      final future = _report;
      if (loggedIn && future != null) {
        widget.onReport(auth, future);
      } else {
        login();
      }
    }

    Widget tile(_AccountSymbol icon, String title, VoidCallback onTap,
        {Future<int>? count, bool danger = false}) {
      return InkWell(
          onTap: onTap,
          child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
              child: Row(children: [
                CustomPaint(
                    size: const Size.square(18),
                    painter: _SymbolPainter(icon, c.onSurface)),
                const SizedBox(width: 16),
                Expanded(
                    child: Text(title,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w400,
                            color: danger ? desktopAccent : c.onSurface))),
                if (count != null)
                  FutureBuilder<int>(
                      future: count,
                      builder: (_, value) => Text(
                          value.hasData ? '${value.data} 首' : '—',
                          style: TextStyle(fontSize: 13.5, color: muted))),
                if (!danger) ...[
                  const SizedBox(width: 8),
                  Icon(CupertinoIcons.chevron_right,
                      size: 12, color: c.onSurface.withValues(alpha: .35))
                ]
              ])));
    }

    Widget group(List<Widget> children) => Material(
        color: card,
        borderRadius: BorderRadius.circular(15),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, row) in children.indexed) ...[
            if (i > 0)
              Divider(
                  height: .5,
                  thickness: .5,
                  indent: 52,
                  color: c.onSurface.withValues(alpha: .06)),
            row
          ]
        ]));
    Widget identity(bool active) => Center(
        child: Semantics(
            button: true,
            label: loggedIn ? '编辑资料' : null,
            child: InkWell(
                key: const ValueKey('account-edit'),
                borderRadius: BorderRadius.circular(14),
                onTap: loggedIn ? () => widget.onEdit(auth) : login,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Stack(children: [
                    UserAvatar(
                        key: const ValueKey('account-avatar'),
                        radius: 38,
                        name: name,
                        showInitial: loggedIn,
                        imageUrl: auth?.avatarUrl),
                    if (loggedIn)
                      Positioned(
                          right: 0,
                          bottom: 0,
                          child: Material(
                              color: card,
                              elevation: 2,
                              shape: CircleBorder(
                                  side: BorderSide(
                                      color:
                                          c.onSurface.withValues(alpha: .06))),
                              child: const SizedBox.square(
                                  dimension: 25,
                                  child: Icon(Icons.edit_outlined, size: 13))))
                  ]),
                  const SizedBox(height: 11),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                        child: Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 22,
                                height: 29 / 22,
                                fontWeight: FontWeight.w800))),
                    if (active) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.verified_rounded,
                          key: ValueKey('account-badge'),
                          size: 16,
                          color: Color(0xffb48b34),
                          semanticLabel: '会员')
                    ]
                  ]),
                  Text(mail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13.5, height: 20 / 13.5, color: muted)),
                ]))));
    Widget summary() => Center(
        child: FutureBuilder<ListeningReport>(
            future: _report,
            builder: (_, snap) {
              final data = snap.data;
              final number = TextStyle(
                  fontSize: 12.5,
                  color: c.onSurface,
                  fontWeight: FontWeight.w700);
              return Material(
                  color: c.onSurface.withValues(alpha: .047),
                  borderRadius: BorderRadius.circular(22),
                  child: InkWell(
                      key: const ValueKey('account-summary'),
                      onTap: snap.hasError ? _changed : report,
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                          constraints: const BoxConstraints(minHeight: 30),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 5),
                          child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.center,
                              runSpacing: 5,
                              children: [
                                if (snap.hasError)
                                  const Text('获取失败，点击重试',
                                      style: TextStyle(fontSize: 12))
                                else ...[
                                  Text.rich(TextSpan(
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: muted,
                                          height: 1.3),
                                      children: [
                                        const TextSpan(text: '累计收听 '),
                                        TextSpan(
                                            text: data == null
                                                ? '—'
                                                : '${data.time.totalSec ~/ 3600}',
                                            style: number),
                                        const TextSpan(text: ' 小时 · '),
                                        TextSpan(
                                            text: data == null
                                                ? '—'
                                                : '${data.history.length}',
                                            style: number),
                                        const TextSpan(text: ' 首'),
                                      ])),
                                  SizedBox(
                                      height: 11,
                                      child: VerticalDivider(
                                          width: 20,
                                          thickness: .5,
                                          color: c.onSurface
                                              .withValues(alpha: .16))),
                                  Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text('听歌报告',
                                            style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600)),
                                        const SizedBox(width: 4),
                                        Icon(CupertinoIcons.chevron_right,
                                            size: 10,
                                            color: c.onSurface
                                                .withValues(alpha: .3))
                                      ])
                                ]
                              ]))));
            }));
    Widget tools() => FutureBuilder<List<AppNotification>>(
        future: _events,
        builder: (_, eventData) {
          final events = eventData.data ?? const <AppNotification>[];
          return group([
            InkWell(
                key: const ValueKey('account-activities'),
                onTap: () => _openTools(context, events, report),
                child: Container(
                    constraints: const BoxConstraints(minHeight: 51),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(children: [
                      const _ToolArt(icon: CupertinoIcons.sparkles, size: 28),
                      const SizedBox(width: 11),
                      Expanded(
                          child: Text(
                              events.isEmpty
                                  ? '限时活动 / 小程序'
                                  : events.first.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14.5))),
                      if (events.any((n) => !n.read)) ...[
                        const CircleAvatar(
                            radius: 3, backgroundColor: desktopAccent),
                        const SizedBox(width: 7)
                      ],
                      Text(events.isEmpty ? '3 个工具' : '${events.length} 项活动',
                          style: TextStyle(fontSize: 13.5, color: muted)),
                      const SizedBox(width: 8),
                      Icon(CupertinoIcons.chevron_right,
                          size: 12, color: c.onSurface.withValues(alpha: .35))
                    ])))
          ]);
        });
    return FutureBuilder<Membership>(
        key: ValueKey((auth, auth?.sessionGeneration)),
        future: _membership,
        builder: (context, snapshot) {
          final active = snapshot.data?.active == true;
          return ListView(
              padding: const EdgeInsets.fromLTRB(0, 68, 0, 16),
              children: [
                identity(active),
                if (loggedIn) ...[
                  const SizedBox(height: 26),
                  summary(),
                  const SizedBox(height: 27),
                ] else
                  const SizedBox(height: 30),
                _MembershipCard(
                    membership: snapshot.data,
                    loading: loggedIn &&
                        snapshot.connectionState == ConnectionState.waiting,
                    failed: snapshot.hasError,
                    onTap: loggedIn ? widget.onMembership : login),
                const SizedBox(height: 12),
                tools(),
                Padding(
                    padding: const EdgeInsets.fromLTRB(16, 22, 16, 7),
                    child: Text('听歌报告',
                        style: TextStyle(
                            color: muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            height: 16 / 12))),
                group([
                  tile(_AccountSymbol.report, '听歌回顾', report),
                  if (widget.onOpenHistory != null)
                    tile(_AccountSymbol.history, '最近播放', widget.onOpenHistory!,
                        count: _history),
                  if (widget.onOpenFavorites != null)
                    tile(_AccountSymbol.favorite, '喜欢的音乐',
                        widget.onOpenFavorites!,
                        count: _favorites)
                ]),
                if (loggedIn) ...[
                  const SizedBox(height: 22),
                  group([
                    tile(_AccountSymbol.logout, '退出登录', () => _logout(auth),
                        danger: true)
                  ])
                ]
              ]);
        });
  }
}

class _ToolArt extends StatelessWidget {
  const _ToolArt({required this.icon, required this.size, this.index = 0});
  final IconData icon;
  final double size;
  final int index;
  @override
  Widget build(BuildContext context) {
    const colors = [
      [Color(0xff10142a), Color(0xff60374b), Color(0xffee775a)],
      [Color(0xff584377), Color(0xff9a88c2), Color(0xffffc786)],
      [Color(0xff007378), Color(0xff3caca1), Color(0xffbad877)]
    ];
    return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors[index % colors.length]),
            borderRadius: BorderRadius.circular(size * .24)),
        child: Icon(icon, color: Colors.white, size: size * .58));
  }
}

Future<void> _openTools(BuildContext context, List<AppNotification> events,
    VoidCallback report) async {
  final auth = context.read<AuthController?>();
  final session = auth?.sessionGeneration;
  final tools =
      <({IconData icon, String title, String subtitle, VoidCallback open})>[
    for (final event in events)
      (
        icon: CupertinoIcons.sparkles,
        title: event.title,
        subtitle: '活动通知',
        open: () {
          showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                      title: Text(event.title),
                      content: SingleChildScrollView(
                          child: SelectableText(event.content)),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('关闭'))
                      ]));
        }
      ),
    (
      icon: CupertinoIcons.chart_bar,
      title: '听歌回顾',
      subtitle: '查看听歌时段与常听歌手',
      open: report
    ),
    (
      icon: CupertinoIcons.list_number,
      title: '听歌排行榜',
      subtitle: '查看本周与本月排名',
      open: () => _open(context, const ListeningRankingView())
    ),
    (
      icon: CupertinoIcons.device_phone_portrait,
      title: 'iOS 安装中心',
      subtitle: '管理本机安装',
      open: () => _open(context, const IosSideloadView())
    )
  ];
  final selected = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      elevation: 0,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x520d0c16),
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        final dark = scheme.brightness == Brightness.dark;
        return SafeArea(
            minimum: const EdgeInsets.symmetric(vertical: 8),
            child: Material(
                key: const ValueKey('account-tools-sheet'),
                color: dark ? const Color(0xff1c1c1e) : const Color(0xfff0f0f5),
                borderRadius: BorderRadius.circular(34),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                          height: 44,
                          child: Row(children: [
                            const Expanded(
                                child: Text('限时活动 / 小程序',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700))),
                            IconButton(
                                tooltip: '关闭活动',
                                onPressed: () => Navigator.pop(ctx),
                                style: IconButton.styleFrom(
                                    backgroundColor: scheme.onSurface
                                        .withValues(alpha: .065),
                                    minimumSize: const Size.square(34),
                                    visualDensity: VisualDensity.standard),
                                icon:
                                    const Icon(CupertinoIcons.xmark, size: 14)),
                            const SizedBox(width: 5)
                          ])),
                      const SizedBox(height: 16),
                      Material(
                          color: dark ? const Color(0xff2c2c2e) : Colors.white,
                          clipBehavior: Clip.antiAlias,
                          borderRadius: BorderRadius.circular(20),
                          child: Column(children: [
                            for (final (i, t) in tools.indexed) ...[
                              if (i > 0)
                                Divider(
                                    height: .5,
                                    thickness: .5,
                                    indent: 50,
                                    endIndent: 14,
                                    color: scheme.onSurface
                                        .withValues(alpha: .06)),
                              ListTile(
                                  leading: _ToolArt(
                                      icon: t.icon, size: 42, index: i),
                                  title: Text(t.title,
                                      style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600)),
                                  subtitle: Text(t.subtitle,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.onSurfaceVariant)),
                                  minTileHeight: 78,
                                  horizontalTitleGap: 12,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14),
                                  trailing: Icon(CupertinoIcons.chevron_right,
                                      size: 12,
                                      color: scheme.onSurface
                                          .withValues(alpha: .35)),
                                  onTap: () => Navigator.pop(ctx, i))
                            ]
                          ]))
                    ]))));
      });
  if (selected != null &&
      context.mounted &&
      identical(auth, context.read<AuthController?>()) &&
      auth?.sessionGeneration == session) {
    tools[selected].open();
  }
}

enum _AccountSymbol { crown, report, history, favorite, logout, person }

class _SymbolPainter extends CustomPainter {
  const _SymbolPainter(this.symbol, this.color);
  final _AccountSymbol symbol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 20, size.height / 20);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final path = Path();
    switch (symbol) {
      case _AccountSymbol.crown:
        path
          ..moveTo(1.3, 6)
          ..lineTo(6, 10)
          ..lineTo(10, 2.4)
          ..lineTo(14, 10)
          ..lineTo(18.7, 6)
          ..lineTo(16.4, 16.2)
          ..lineTo(3.6, 16.2)
          ..close();
      case _AccountSymbol.report:
        path
          ..moveTo(1.6, 17.4)
          ..lineTo(18.4, 17.4)
          ..moveTo(3, 17.4)
          ..lineTo(3, 11)
          ..lineTo(7.4, 11)
          ..lineTo(7.4, 7)
          ..lineTo(12, 7)
          ..lineTo(12, 2.7)
          ..lineTo(16.6, 2.7)
          ..lineTo(16.6, 17.4)
          ..moveTo(7.4, 11)
          ..lineTo(7.4, 17.4)
          ..moveTo(12, 7)
          ..lineTo(12, 17.4);
      case _AccountSymbol.history:
        path
          ..addArc(const Rect.fromLTWH(2.6, 2.3, 15.2, 15.2), math.pi * 1.11,
              math.pi * 1.62)
          ..moveTo(1.7, 4.4)
          ..lineTo(1.7, 8.5)
          ..lineTo(5.6, 8.5)
          ..moveTo(10, 6)
          ..lineTo(10, 10)
          ..lineTo(13.6, 12.2);
      case _AccountSymbol.favorite:
        path
          ..moveTo(10, 17.6)
          ..cubicTo(6.2, 14.8, 1.2, 11, 1.2, 7)
          ..cubicTo(1.2, 2, 7, 1.2, 10, 5.5)
          ..cubicTo(13, 1.2, 18.8, 2, 18.8, 7)
          ..cubicTo(18.8, 11, 13.8, 14.8, 10, 17.6)
          ..close();
      case _AccountSymbol.logout:
        path
          ..moveTo(9, 2.4)
          ..lineTo(3.2, 2.4)
          ..lineTo(3.2, 17.6)
          ..lineTo(9, 17.6)
          ..moveTo(8, 10)
          ..lineTo(18, 10)
          ..moveTo(14.6, 6.6)
          ..lineTo(18, 10)
          ..lineTo(14.6, 13.4);
      case _AccountSymbol.person:
        path
          ..addOval(const Rect.fromLTWH(1.4, 1.4, 17.2, 17.2))
          ..addOval(const Rect.fromLTWH(7, 5.2, 6, 6))
          ..moveTo(4.7, 16.4)
          ..cubicTo(5.2, 10.7, 14.8, 10.7, 15.3, 16.4);
    }
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(_SymbolPainter old) =>
      old.symbol != symbol || old.color != color;
}
