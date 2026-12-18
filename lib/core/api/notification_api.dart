import 'api_client.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.urgent,
    required this.read,
    this.type,
    this.link,
  });

  final String id;
  final String title;
  final String content;
  final DateTime? createdAt;
  final bool urgent;
  final bool read;
  final String? type;
  final String? link;

  AppNotification asRead() => AppNotification(
        id: id,
        title: title,
        content: content,
        createdAt: createdAt,
        urgent: urgent,
        read: true,
        type: type,
        link: link,
      );

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final type = json['type']?.toString().toLowerCase();
    return AppNotification(
      type: json['type']?.toString(),
      link: json['link']?.toString(),
      id: (json['id'] ?? json['notificationId'] ?? '').toString(),
      title: (json['title'] ?? json['subject'] ?? '通知').toString(),
      content: (json['content'] ?? json['message'] ?? '').toString(),
      createdAt: DateTime.tryParse(
        (json['createdAt'] ?? json['created_at'] ?? '').toString(),
      ),
      urgent: json['urgent'] == true || type == 'urgent',
      read: json['read'] == true || json['isRead'] == true,
    );
  }
}

class NotificationPage {
  const NotificationPage(this.items, this.page, this.size, this.total);

  final List<AppNotification> items;
  final int page;
  final int size;
  final int total;
  bool get hasMore => items.isNotEmpty && (page + 1) * size < total;
}

class NotificationApi {
  NotificationApi({ApiClient? client}) : _client = client ?? ApiClient.instance;

  static const _path = 'api/user/notifications';
  final ApiClient _client;

  // ApiClient prioritizes the current bearer on every attempt. Never replay
  // a request (especially read-all) with a different session's credentials.
  Map<String, String> _headers(String token) {
    final active = _client.bearerToken;
    if (token.trim().isEmpty || (active != null && active != token)) {
      throw ApiException('登录状态已变化，请刷新后重试');
    }
    return {'Authorization': 'Bearer $token'};
  }

  int _number(Object? value) {
    final n = int.tryParse('$value');
    if (n == null || n < 0) throw ApiException('通知数据异常');
    return n;
  }

  Future<List<AppNotification>> getNotifications(String token) async =>
      (await getPage(token, size: 50)).items;

  Future<NotificationPage> getPage(
    String token, {
    int page = 0,
    int size = 20,
    bool unreadOnly = false,
  }) async {
    final data = await _client.getJson(
      _path,
      params: {'page': '$page', 'size': '$size', 'unreadOnly': '$unreadOnly'},
      headers: _headers(token),
      retry: false,
      retryUnauthorized: false,
    );
    final raw = data['items'];
    final actualSize = _number(data['size']);
    if (raw is! List || _number(data['page']) != page || actualSize == 0) {
      throw ApiException('通知分页数据异常');
    }
    final items = raw.map((item) {
      if (item is! Map<String, dynamic> ||
          _number(item['id']) == 0 ||
          item['read'] is! bool) {
        throw ApiException('通知数据异常');
      }
      return AppNotification.fromJson(item);
    }).toList();
    return NotificationPage(items, page, actualSize, _number(data['total']));
  }

  Future<int> getUnreadCount(String token) async {
    final data = await _client.getJson('$_path/unread-count',
        headers: _headers(token), retry: false, retryUnauthorized: false);
    return _number(data['count']);
  }

  Future<void> markRead(String token, String id) async {
    final number = _number(id);
    if (number == 0) throw ApiException('通知编号异常');
    await _client.postJson('$_path/$number/read',
        headers: _headers(token), retryUnauthorized: false);
  }

  Future<int> markAllRead(String token) async {
    final data = await _client.postJson('$_path/read-all',
        headers: _headers(token), retryUnauthorized: false);
    return _number(data['updated']);
  }
}
