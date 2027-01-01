part of 'desktop_settings_workspace.dart';

String _validity(Membership? membership, bool loading, bool failed) {
  if (loading) return '正在读取会员状态';
  if (failed) return '会员状态获取失败';
  if (membership == null) return '登录后查看会员状态';
  if (membership.active && membership.lifetime) return '永久有效';
  final date = membership.expiresAt?.toLocal();
  if (date == null) return membership.active ? '会员有效' : '暂未开通';
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${membership.active ? '有效至' : '已到期'}  ${date.year}.${pad(date.month)}.${pad(date.day)}';
}

String _tierTitle(Membership? membership) {
  if (membership?.active != true) return '会员权益';
  if (membership!.lifetime) return '畅听会员';
  final name = membership.typeName?.trim();
  return name == null || name.isEmpty ? '畅听会员' : name;
}

class _MembershipCard extends StatelessWidget {
  const _MembershipCard(
      {required this.membership,
      required this.loading,
      required this.failed,
      required this.onTap});
  final Membership? membership;
  final bool loading, failed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = membership?.active == true;
    return Semantics(
        button: true,
        child: DecoratedBox(
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                      color: active
                          ? const Color(0xff765326)
                          : const Color(0xff797264),
                      offset: const Offset(0, 1.25)),
                  const BoxShadow(
                      color: Color(0x23765224),
                      offset: Offset(0, 6),
                      blurRadius: 13),
                ]),
            child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                    key: const ValueKey('account-membership'),
                    onTap: onTap,
                    child: CustomPaint(
                        painter: _MetalCard(active: active, large: false),
                        child: Container(
                            constraints: const BoxConstraints(minHeight: 75),
                            padding: const EdgeInsets.fromLTRB(18, 10, 16, 10),
                            child: Row(children: [
                              const CustomPaint(
                                  size: Size(30, 23), painter: _ChipPainter()),
                              const SizedBox(width: 15),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                    Row(children: [
                                      Flexible(
                                          child: Text(_tierTitle(membership),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 16,
                                                  height: 1.3,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xff362606)))),
                                      if (active)
                                        const Padding(
                                            padding: EdgeInsets.only(left: 10),
                                            child: _GoldLabel(size: 11))
                                    ]),
                                    const SizedBox(height: 4),
                                    Text(_validity(membership, loading, failed),
                                        style: const TextStyle(
                                            fontSize: 12.5,
                                            height: 1.35,
                                            fontWeight: FontWeight.w400,
                                            color: Color(0xff564426)))
                                  ])),
                              const Icon(CupertinoIcons.chevron_right,
                                  size: 15, color: Color(0x9853380a))
                            ])))))));
  }
}

class _GoldLabel extends StatelessWidget {
  const _GoldLabel({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Text('GOLD',
      style: TextStyle(
          fontSize: size,
          color: const Color(0xff684913),
          letterSpacing: size * .22,
          fontWeight: FontWeight.w800,
          fontStyle: FontStyle.italic));
}

class _MetalCard extends CustomPainter {
  const _MetalCard({required this.active, required this.large});
  final bool active, large;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final brush = Paint()
      ..shader = LinearGradient(
              begin: const Alignment(-1, -.6),
              end: const Alignment(1, .52),
              stops: const [0, .22, .35, .66, .76, 1],
              colors: active
                  ? const [
                      Color(0xfff8e4ac),
                      Color(0xffdbae6b),
                      Color(0xffd3a562),
                      Color(0xfffff6c9),
                      Color(0xfffff8ce),
                      Color(0xffd9af69)
                    ]
                  : const [
                      Color(0xfff5f2eb),
                      Color(0xffdedbd3),
                      Color(0xffc5bfb0),
                      Color(0xfff5f1e8),
                      Color(0xffe6e0d3),
                      Color(0xffcdc4b0)
                    ])
          .createShader(rect);
    canvas.drawRect(rect, brush);
    brush
      ..shader = null
      ..strokeWidth = .45;
    final random = math.Random(18);
    for (double y = .25; y < size.height; y += .5) {
      brush.color = (random.nextBool() ? Colors.white : const Color(0xff704716))
          .withValues(alpha: random.nextDouble() * .092);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), brush);
    }
    // Softly debossed soundwave with two connected central stems.
    final w = large ? 136.0 : 78.0;
    final h = large ? 112.0 : 65.0;
    canvas.translate(size.width - w - (large ? 32 : 46), size.height / 2);
    final bars = Path();
    for (final (index, ratio) in [.18, .42, 1.0, .71, .29, .09].indexed) {
      bars.addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(w * (.045 + .182 * index), 0),
              width: w * .089,
              height: h * ratio),
          Radius.circular(w * .033)));
    }
    for (final y in [-.168, .168]) {
      bars.addRect(Rect.fromCenter(
          center: Offset(w * .5, y * h), width: w * .16, height: h * .112));
    }
    canvas.drawPath(
        bars.shift(const Offset(0, 1)), brush..color = const Color(0x43fff5c4));
    canvas.drawPath(bars, brush..color = const Color(0x3b77511c));
  }

  @override
  bool shouldRepaint(_MetalCard old) =>
      old.active != active || old.large != large;
}

class _ChipPainter extends CustomPainter {
  const _ChipPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 60, size.height / 46);
    final chip = RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 60, 46), const Radius.circular(8));
    final brush = Paint()
      ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xffaf883c),
            Color(0xffffedac),
            Color(0xffc49e4f),
            Color(0xffffe698)
          ]).createShader(chip.outerRect);
    canvas.drawRRect(chip, brush);
    brush
      ..shader = null
      ..color = const Color(0xff977027)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRRect(chip, brush);
    final lines = Path()
      ..addRRect(RRect.fromRectAndRadius(
          const Rect.fromLTWH(18, 10, 24, 26), const Radius.circular(6)))
      ..moveTo(18, 0)
      ..lineTo(22, 10)
      ..moveTo(42, 0)
      ..lineTo(38, 10)
      ..moveTo(18, 46)
      ..lineTo(22, 36)
      ..moveTo(42, 46)
      ..lineTo(38, 36);
    for (final y in [15.0, 30.0]) {
      lines
        ..moveTo(0, y)
        ..lineTo(18, y)
        ..moveTo(42, y)
        ..lineTo(60, y);
    }
    canvas.drawPath(lines, brush);
  }

  @override
  bool shouldRepaint(_ChipPainter old) => false;
}

class _MembershipPane extends StatefulWidget {
  const _MembershipPane();
  @override
  State<_MembershipPane> createState() => _MembershipPaneState();
}

class _MembershipPaneState extends State<_MembershipPane> {
  Future<Membership>? _data;
  (AuthController?, int?, String?)? _session;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.watch<AuthController?>();
    final current = (auth, auth?.sessionGeneration, auth?.token);
    if (_session == current) return;
    _session = current;
    _load();
  }

  void _load() {
    final token = _session?.$3;
    _data = token == null || token.isEmpty
        ? null
        : MembershipApi().getMembership(token);
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    const features = [
      (CupertinoIcons.waveform, '播放音质', '自由选择'),
      (CupertinoIcons.music_note_list, '逐字歌词', '同步显示'),
      (CupertinoIcons.heart, '喜欢的音乐', '云端收藏'),
      (CupertinoIcons.chart_bar, '听歌报告', '收听统计')
    ];
    return FutureBuilder<Membership>(
        key: ObjectKey(_data),
        future: _data,
        builder: (_, snapshot) {
          final membership = snapshot.data;
          final loading = snapshot.connectionState == ConnectionState.waiting;
          return ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 32),
              children: [
                _MembershipPass(
                    membership: membership,
                    loading: loading,
                    failed: snapshot.hasError),
                const SizedBox(height: 28),
                Text('账户功能',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: c.onSurface)),
                const SizedBox(height: 20),
                LayoutBuilder(builder: (_, box) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final cols = box.maxWidth > 360 * scale ? 4 : 2;
                  return Wrap(runSpacing: 20, children: [
                    for (final (icon, title, detail) in features)
                      SizedBox(
                          width: box.maxWidth / cols,
                          child: Column(children: [
                            Icon(icon,
                                size: 31, color: const Color(0xffbc933c)),
                            const SizedBox(height: 9),
                            Text(title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.w600)),
                            Text(detail,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 12, color: c.onSurfaceVariant))
                          ]))
                  ]);
                }),
                const SizedBox(height: 28),
                Center(
                    child: TextButton(
                        onPressed: loading
                            ? null
                            : _data == null
                                ? () => _open(context, const LoginView())
                                : () => setState(_load),
                        child: Text(_data == null
                            ? '登录 DuckMusic'
                            : snapshot.hasError
                                ? '点击重试'
                                : '刷新会员状态')))
              ]);
        });
  }
}

class _MembershipPass extends StatelessWidget {
  const _MembershipPass(
      {required this.membership, required this.loading, required this.failed});
  final Membership? membership;
  final bool loading, failed;
  @override
  Widget build(BuildContext context) {
    final active = membership?.active == true;
    final face = DefaultTextStyle.merge(
        style: const TextStyle(
            fontWeight: FontWeight.w700, color: Color(0xff493412)),
        child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 25),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('DuckMusic',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 23)),
                if (active) const _GoldLabel(size: 15)
              ]),
              const Spacer(),
              const CustomPaint(size: Size(60, 46), painter: _ChipPainter()),
              const Spacer(),
              Row(children: [
                Expanded(
                    child: Text(_tierTitle(membership),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 19))),
                Text(_validity(membership, loading, failed),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600))
              ])
            ])));
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 454),
            child: AspectRatio(
                aspectRatio: 454 / 288,
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: FittedBox(
                        child: CustomPaint(
                            painter: _MetalCard(active: active, large: true),
                            child: SizedBox(
                                width: 454,
                                height: 288,
                                child: MediaQuery.withNoTextScaling(
                                    child: face))))))));
  }
}
