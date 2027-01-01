import 'dart:async';
import 'package:flutter/services.dart';
import 'settings_components.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/notification_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../widgets/glass.dart';

class NotificationsView extends StatefulWidget {
  const NotificationsView({super.key, this.embedded = false, this.api});
  final bool embedded;
  final NotificationApi? api;

  @override
  State<NotificationsView> createState() => _NotificationsViewState();
}

typedef _Session = (AuthController, int, String?, String?);

class _NotificationsViewState extends State<NotificationsView> {
  late final _api = widget.api ?? NotificationApi();
  final _items = <String, AppNotification>{};
  _Session? _session;
  bool _busy = false;
  int? _next;
  String? _error;
  int _epoch = 0;

  _Session _identity(AuthController auth) =>
      (auth, auth.sessionGeneration, auth.userId, auth.token);

  bool get _loggedIn => _session?.$4?.trim().isNotEmpty == true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = _identity(Provider.of<AuthController>(context));
    if (session == _session) return;
    _epoch++;
    _filter = false;
    _total = 0;
    _unread = null;
    _session = session;
    _items.clear();
    _busy = false;
    _next = null;
    _error = null;
    if (_loggedIn) _load();
  }

  Future<void> _run(Future<VoidCallback> Function(String) request) async {
    final epoch = _epoch;
    bool current() =>
        mounted &&
        epoch == _epoch &&
        _session == _identity(context.read<AuthController>());
    if (_busy || !_loggedIn || !current()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final apply = await request(_session!.$4!);
      if (current()) setState(apply);
    } catch (e) {
      if (current()) {
        setState(() => _error = e is ApiException ? e.message : '操作失败，请重试');
      }
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  int _total = 0;
  int? _unread;
  bool _filter = false;
  Future<void> _load([int page = 0]) => _run((token) async {
        final result =
            await _api.getPage(token, page: page, unreadOnly: _filter);
        int? count;
        if (!_filter && page == 0 && result.hasMore) {
          try {
            count = await _api.getUnreadCount(token);
          } on Exception {
            count = null;
          }
        }
        return () {
          if (page == 0) _items.clear();
          for (final n in result.items) {
            _items[n.id] = n;
          }
          _next = result.hasMore ? result.page + 1 : null;
          if (_filter) {
            _unread = result.total;
          } else {
            _total = result.total;
            if (!result.hasMore) {
              _unread = _items.values.where((n) => !n.read).length;
            } else if (page == 0) {
              _unread = count;
            }
          }
        };
      });
  Future<void> _mark([String? id]) async {
    bool refill = false;
    await _run((token) async {
      if (id == null) {
        await _api.markAllRead(token);
      } else {
        await _api.markRead(token, id);
      }
      return () {
        if (id == null) {
          _unread = 0;
        } else if ((_unread ?? 0) > 0) {
          _unread = _unread! - 1;
        }
        _items.updateAll((key, n) => id == null || key == id ? n.asRead() : n);
        if (_filter) {
          _items.removeWhere((_, n) => n.read);
          refill = _next != null;
        }
      };
    });
    if (mounted && refill) await _load();
  }

  void _select(bool unread) {
    if (_busy || _filter == unread) return;
    setState(() {
      _filter = unread;
      _items.clear();
      _next = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final phone = PlatformMotion.isAndroid(context) &&
        MediaQuery.sizeOf(context).width < 840;
    Widget segment(bool unread, String label) => Semantics(
        selected: _filter == unread,
        button: true,
        child: InkWell(
            onTap: () => _select(unread),
            child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                decoration: BoxDecoration(
                    color: _filter == unread
                        ? c.onSurface.withValues(alpha: .18)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(5)),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                child: Text(label,
                    style: TextStyle(
                        fontSize: 11,
                        height: 1.25,
                        color: _filter == unread
                            ? c.onSurface
                            : c.onSurfaceVariant,
                        fontWeight: _filter == unread
                            ? FontWeight.w600
                            : FontWeight.w400)))));
    final children = <Widget>[
      if (phone) ...[
        const SettingsSection('每日推荐', first: true),
        const _DailyReminder(),
        const SizedBox(height: 18)
      ],
      if (!_loggedIn)
        const GEmptyState(
            icon: Icons.lock_outline, title: '请先登录后查看通知', text: '')
      else ...[
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 7),
            child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 8,
                children: [
                  Text('服务消息',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.onSurfaceVariant)),
                  Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                          color: c.onSurface.withValues(alpha: .07),
                          border: Border.all(
                              color: c.onSurface.withValues(alpha: .1),
                              width: .5),
                          borderRadius: BorderRadius.circular(8)),
                      child: Wrap(children: [
                        segment(false, '全部 ($_total)'),
                        segment(true, _unread == null ? '未读' : '未读 ($_unread)')
                      ]))
                ])),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          TextButton(
              onPressed: () => _load(),
              child: Text(_error!, style: TextStyle(color: c.error))),
        if (_items.isEmpty && !_busy && _error == null)
          GEmptyState(
              icon: Icons.notifications_none_rounded,
              title: _filter ? '暂无未读通知' : '暂无通知',
              text: ''),
        if (_items.isNotEmpty)
          Material(
              color: c.brightness == Brightness.dark
                  ? const Color(0xff272729)
                  : c.surfaceContainer,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: glassHairline(context), width: .5)),
              child: Column(children: [
                for (final n in _items.values) ...[
                  if (n != _items.values.first)
                    Divider(
                        height: .5,
                        thickness: .5,
                        indent: 51.5,
                        color: glassHairline(context)),
                  InkWell(
                      onTap: _busy ? null : () => _open(n),
                      child: Opacity(
                          opacity: n.read ? .72 : 1,
                          child: _NotificationCard(notification: n)))
                ]
              ])),
        if (_next != null)
          TextButton(
              onPressed: _busy ? null : () => _load(_next!),
              child: const Text('加载更多')),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          IconButton(
              tooltip: '全部已读',
              icon: const Icon(Icons.done_all_rounded),
              onPressed: _busy || _unread == 0 ? null : () => _mark()),
          IconButton(
              tooltip: '刷新通知',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _busy ? null : () => _load())
        ]),
      ]
    ];
    if (phone) return PhoneSettingsPage(title: '通知', children: children);
    return Scaffold(
        backgroundColor: widget.embedded ? Colors.transparent : null,
        appBar: widget.embedded
            ? null
            : GAppBar(title: '通知', onBack: () => Navigator.maybePop(context)),
        body: ListView(padding: const EdgeInsets.all(18), children: children));
  }

  Future<void> _open(AppNotification item) async {
    final session = _session;
    if (session == null ||
        session != _identity(context.read<AuthController>())) {
      return;
    }
    if (!item.read) unawaited(_mark(item.id));
    await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        barrierColor: const Color(0x99000000),
        builder: (sheet) => ListenableBuilder(
            listenable: session.$1,
            builder: (_, __) => _identity(session.$1) == session
                ? _NotificationDetail(item)
                : SafeArea(
                    child: Material(
                        child: TextButton(
                            onPressed: () => Navigator.pop(sheet),
                            child: const Text('登录状态已变化，点击关闭'))))));
  }
}

class _DailyReminder extends StatefulWidget {
  const _DailyReminder();
  @override
  State<_DailyReminder> createState() => _DailyReminderState();
}

class _DailyReminderState extends State<_DailyReminder> {
  static const channel = MethodChannel('com.751152.duckmusic/daily');
  static const permission = MethodChannel('com.751152.duckmusic/notifications');
  bool enabled = false, busy = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final active = await channel.invokeMethod<bool>('get');
      if (mounted) enabled = active == true;
    } on MissingPluginException {
      enabled = false;
    } on PlatformException {
      enabled = false;
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _toggle(bool value) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (value &&
          (await permission.invokeMethod<bool>('requestPermission') != true ||
              await permission.invokeMethod<bool>('areNotificationsEnabled') !=
                  true)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: const Text('请在系统设置中允许通知'),
              action: SnackBarAction(
                  label: '设置',
                  onPressed: () => permission
                      .invokeMethod<void>('openNotificationSettings'))));
        }
        return;
      }
      enabled = await channel.invokeMethod<bool>('set', value) == true;
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('暂时无法设置提醒')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SettingsGroup(children: [
          SettingsRow(
              icon: Icons.alarm,
              title: '每天早上提醒我',
              toggleValue: enabled,
              onToggle: _toggle,
              trailing: SettingsSwitch(value: enabled, onChanged: _toggle))
        ]),
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
            child: Text('每天早上 6 点后提醒你来看今天的推荐，需要允许系统通知。',
                style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)))
      ]);
}

String _date(DateTime? value) {
  if (value == null) return '';
  final d = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}.${two(d.month)}.${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

String _level(AppNotification n) => n.urgent
    ? '紧急'
    : n.type?.toLowerCase() == 'important'
        ? '重要'
        : '通知';

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.notification});
  final AppNotification notification;
  @override
  Widget build(BuildContext context) {
    final n = notification;
    final scheme = Theme.of(context).colorScheme;
    final color = n.urgent
        ? const Color(0xffff453a)
        : _level(n) == '重要'
            ? const Color(0xffffb600)
            : scheme.primary;
    final date = n.createdAt?.toLocal();
    return Container(
        constraints: const BoxConstraints(minHeight: 58.6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(children: [
          Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                  color: color.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(7)),
              child: Icon(
                  n.urgent
                      ? Icons.warning_rounded
                      : _level(n) == '重要'
                          ? Icons.star_rounded
                          : Icons.notifications_rounded,
                  color: color,
                  size: 17)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                Row(children: [
                  if (!n.read) ...[
                    const Icon(Icons.circle,
                        size: 7, color: Color(0xffff375f), semanticLabel: '未读'),
                    const SizedBox(width: 5)
                  ],
                  Expanded(
                      child: Text(n.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight:
                                  n.read ? FontWeight.w500 : FontWeight.w600))),
                  if (date != null)
                    Text(
                        DateUtils.isSameDay(date, DateTime.now())
                            ? '今天 ${_date(date).substring(11)}'
                            : '${date.month}月${date.day}日',
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant))
                ]),
                if (n.content.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(n.content.replaceAll(RegExp(r'\s+'), ' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant))
                ]
              ])),
          Icon(Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant, size: 16)
        ]));
  }
}

class _NotificationDetail extends StatelessWidget {
  const _NotificationDetail(this.item);
  final AppNotification item;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final dark = c.brightness == Brightness.dark;
    final date = _date(item.createdAt);
    final size = MediaQuery.sizeOf(context);

    final compact =
        size.height < 500 || MediaQuery.textScalerOf(context).scale(16) > 23;
    final title = Text(item.title,
        style: TextStyle(
            fontSize: 16.8,
            height: 1.19,
            fontWeight: FontWeight.w700,
            color: dark ? Colors.white : c.onSurface));
    final meta = Text([_level(item), if (date.isNotEmpty) date].join(' · '),
        style: TextStyle(
            fontSize: 11.5,
            height: 1.1,
            color: dark ? const Color(0xff9d9da4) : c.onSurfaceVariant));
    final body = Text(item.content,
        style: TextStyle(
            fontSize: 14,
            height: 1.42,
            color: dark ? const Color(0xff98989d) : c.onSurfaceVariant));
    final header = <Widget>[
      title,
      const SizedBox(height: 3.6),
      meta,
      const SizedBox(height: 14.4)
    ];
    return SafeArea(
        top: false,
        minimum: const EdgeInsets.only(left: 10.85, right: 10.85, bottom: 11),
        child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 540, maxHeight: size.height * (compact ? .94 : .66)),
            child: Material(
                key: const ValueKey('notification-detail'),
                color: dark ? const Color(0xff27272b) : c.surface,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 16.2),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!compact) ...header,
                          Flexible(
                              child: SingleChildScrollView(
                                  key: const ValueKey('notification-content'),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (compact) ...header,
                                        body
                                      ]))),
                          const SizedBox(height: 14.4),
                          FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xffff375f),
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(0, 43.4),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12))),
                              onPressed: () => Navigator.pop(context),
                              child: const Text('知道了',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600)))
                        ])))));
  }
}
