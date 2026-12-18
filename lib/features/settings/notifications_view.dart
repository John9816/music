import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/notification_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../widgets/glass.dart';

class NotificationsView extends StatefulWidget {
  const NotificationsView({super.key, this.api});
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

  Future<void> _load([int page = 0]) => _run((token) async {
        final result = await _api.getPage(token, page: page);
        return () {
          if (page == 0) _items.clear();
          for (final item in result.items) {
            _items[item.id] = item;
          }
          _next = result.hasMore ? result.page + 1 : null;
        };
      });

  Future<void> _mark([String? id]) => _run((token) async {
        if (id == null) {
          await _api.markAllRead(token);
        } else {
          await _api.markRead(token, id);
        }
        return () => _items.updateAll(
            (key, item) => id == null || id == key ? item.asRead() : item);
      });

  @override
  Widget build(BuildContext context) {
    final items = _items.values.toList();
    return Scaffold(
      appBar: GAppBar(
        title: '通知',
        onBack: () => Navigator.of(context).maybePop(),
        actions: [
          GToolbarButton(
            icon: Icons.done_all_rounded,
            tooltip: '全部已读',
            disabled: _busy ||
                !_loggedIn ||
                (_next == null && items.every((n) => n.read)),
            onTap: () => _mark(),
          ),
          GToolbarButton(
            icon: Icons.refresh_rounded,
            tooltip: '刷新通知',
            disabled: _busy || !_loggedIn,
            onTap: () => _load(),
          ),
        ],
      ),
      body: !_loggedIn
          ? const GEmptyState(
              icon: Icons.lock_outline,
              title: '请先登录后查看通知',
              text: '',
            )
          : _body(items),
    );
  }

  Widget _body(List<AppNotification> items) {
    if (items.isEmpty) {
      if (_busy) {
        return const Center(child: CircularProgressIndicator(strokeWidth: 2));
      }
      if (_error != null) {
        return GEmptyState(
            icon: Icons.notifications_off_outlined,
            title: '通知加载失败',
            text: _error!,
            onRetry: () => _load());
      }
      return const GEmptyState(
          icon: Icons.notifications_none_rounded,
          title: '暂无通知',
          text: '新的服务通知会显示在这里');
    }
    return Column(children: [
      if (_busy) const LinearProgressIndicator(),
      if (_error != null)
        Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_error!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error))),
      Expanded(
          child: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          itemCount: items.length + (_next == null ? 0 : 1),
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            if (index == items.length) {
              final page = _next!;
              return TextButton(
                  onPressed: _busy ? null : () => _load(page),
                  child: const Text('加载更多'));
            }
            final item = items[index];
            return InkWell(
                onTap: _busy || item.read ? null : () => _mark(item.id),
                child: _NotificationCard(notification: item));
          },
        ),
      )),
    ]);
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.notification});
  final AppNotification notification;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final date = notification.createdAt?.toLocal();
    final dateText = date == null
        ? ''
        : '${date.year}.${date.month.toString().padLeft(2, '0')}.'
            '${date.day.toString().padLeft(2, '0')} '
            '${date.hour.toString().padLeft(2, '0')}:'
            '${date.minute.toString().padLeft(2, '0')}';
    return GSurface(
      radius: 8,
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(
            notification.urgent
                ? Icons.warning_amber_rounded
                : Icons.notifications_rounded,
            color: notification.urgent ? scheme.error : scheme.primary),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(notification.title,
              style: const TextStyle(fontSize: 15, fontWeight: TypeScale.bold)),
          if (notification.content.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(notification.content,
                style:
                    TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
          ],
          if (dateText.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${notification.urgent ? '紧急 · ' : ''}$dateText',
                style: TextStyle(
                    fontSize: 11.5,
                    color: notification.urgent
                        ? scheme.error
                        : scheme.onSurfaceVariant)),
          ],
        ])),
        if (!notification.read)
          Icon(Icons.circle,
              size: 8, color: scheme.primary, semanticLabel: '未读，点击标为已读'),
      ]),
    );
  }
}
