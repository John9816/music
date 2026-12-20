import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/membership_api.dart';
import '../../core/api/notification_api.dart';
import '../../core/api/user_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/membership.dart';
import '../../core/models/song.dart';
import '../../core/config/audio_quality_policy.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import '../../widgets/mobile_page_toolbar.dart';
import '../../widgets/system_chrome.dart';
import '../../widgets/tunefree_glyphs.dart';
import '../../widgets/user_avatar.dart';
import '../library/downloads_view.dart';
import '../library/library_view.dart';
import '../settings/account_security_view.dart';
import '../settings/appearance_settings_view.dart';
import '../settings/playback_settings_view.dart';
import '../settings/about_view.dart';
import '../settings/local_scan_settings_view.dart';
import '../settings/floating_lyrics_view.dart';
import 'listening_report_view.dart';
import '../settings/notifications_view.dart';
import '../settings/qishui_account_view.dart';
import '../settings/storage_settings_view.dart';
import '../settings/settings_components.dart';
import '../settings/settings_view.dart';
import '../tools/tools_view.dart';
import 'edit_profile_view.dart';
import 'login_view.dart';
import 'user_library_view.dart';
import 'user_playlists_view.dart';
import 'profile_summary_card.dart';

/// 个人中心。嵌入主框架时保留侧栏和全局播放栏。
class ProfileView extends StatefulWidget {
  const ProfileView({
    super.key,
    this.embedded = false,
    this.onOpenFavorites,
    this.onOpenHistory,
    this.onOpenLibrary,
    this.onReportVisibility,
  });

  final bool embedded;
  final VoidCallback? onOpenFavorites;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onOpenLibrary;
  final ValueChanged<bool>? onReportVisibility;

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  AuthController? _membershipAuth;
  String? _membershipToken;
  int? _membershipGeneration;
  int _membershipRequestVersion = 0;
  int _notificationRequestVersion = 0;
  Membership? _membership;
  bool _membershipLoading = false;
  bool _membershipError = false;
  int _unreadNotifications = 0;

  @override
  Widget build(BuildContext context) {
    final glassHeader = widget.embedded && PlatformMotion.isAndroid(context);
    final header = _ProfileHeader(onSettings: () => _openSettings(context));
    final content = MusicPageBackground(
      child: glassHeader
          ? _buildContent(context, pinnedHeader: header)
          : Column(
              children: [
                if (widget.embedded)
                  header
                else
                  GAppBar(
                    title: '我的',
                    onBack: () => Navigator.of(context).maybePop(),
                    transparent: true,
                    actions: [
                      GToolbarButton(
                        icon: Icons.settings_outlined,
                        tooltip: '设置',
                        onTap: () => _openSettings(context),
                      ),
                    ],
                  ),
                Expanded(child: _buildContent(context)),
              ],
            ),
    );
    return GStatusBarRegion(
      child: widget.embedded
          ? Material(type: MaterialType.transparency, child: content)
          : Scaffold(body: content),
    );
  }

  Widget _buildContent(BuildContext context, {Widget? pinnedHeader}) {
    final auth = context.watch<AuthController>();
    final name = auth.username ?? '未登录';
    final token = auth.token;
    final generation = auth.sessionGeneration;
    if (!identical(_membershipAuth, auth) ||
        _membershipToken != token ||
        _membershipGeneration != generation) {
      _membershipAuth = auth;
      _membershipToken = token;
      _membershipGeneration = generation;
      final requestVersion = ++_membershipRequestVersion;
      final notifVersion = ++_notificationRequestVersion;
      _membership = null;
      _membershipLoading = false;
      _membershipError = false;
      _unreadNotifications = 0;
      if (token != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_isCurrentMembershipRequest(
            auth,
            token,
            generation,
            requestVersion,
          )) {
            _loadMembership();
          }
          if (_isCurrentNotificationRequest(
            auth,
            token,
            generation,
            notifVersion,
          )) {
            _loadUnreadNotifications();
          }
        });
      }
    }

    final platform = Theme.of(context).platform;
    final mobile = (platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS) &&
        MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    final padding = EdgeInsets.fromLTRB(mobile ? 18 : 20, mobile ? 19.7 : 4,
        mobile ? 18 : 20, 40 + FloatingDockInsets.bottomOf(context));
    final rows = mobile
        ? _mobileRows(context, auth, name)
        : <Widget>[
            _AccountCard(
              name: name,
              email: auth.email,
              avatarUrl: auth.avatarUrl,
              loggedIn: auth.isLoggedIn,
              membershipLoading: _membershipLoading,
              membershipText: _membershipText(),
              membershipActive: _membership?.active == true,
              onAccountTap: auth.isLoggedIn
                  ? () => _openPage(context, const EditProfileView())
                  : () => _openLogin(context),
              onMembershipTap: auth.isLoggedIn
                  ? (_membershipError ? _loadMembership : null)
                  : () => _openLogin(context),
            ),
            const SettingsSection('我的音乐'),
            if (Theme.of(context).platform == TargetPlatform.android)
              SettingsGroup(children: [
                SettingsRow(
                  icon: Icons.library_music_rounded,
                  iconColor: Theme.of(context).colorScheme.primary,
                  title: '打开资料库',
                  subtitle: '歌单、收藏与离线音乐',
                  onTap: widget.onOpenLibrary ?? () => _openLibrary(context),
                ),
              ])
            else
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: Icons.favorite_rounded,
                    iconColor: AppBrand.favoriteRed,
                    fixedIconColor: AppBrand.favoriteRed,
                    title: '喜欢的音乐',
                    onTap: widget.onOpenFavorites ??
                        () => _openSongLibrary(context, favorites: true),
                  ),
                  SettingsRow(
                    icon: Icons.queue_music_rounded,
                    iconColor: const Color(0xFF625BE8),
                    title: '我的歌单',
                    onTap: () => _openPlaylists(
                      context,
                      filter: UserPlaylistFilter.owned,
                    ),
                  ),
                  SettingsRow(
                    icon: Icons.bookmark_rounded,
                    iconColor: AppBrand.favoriteRed,
                    fixedIconColor: AppBrand.favoriteRed,
                    title: '收藏的歌单',
                    onTap: () => _openPlaylists(
                      context,
                      filter: UserPlaylistFilter.favorites,
                    ),
                  ),
                  SettingsRow(
                    icon: Icons.history_rounded,
                    iconColor: const Color(0xFF5C78D3),
                    title: '播放历史',
                    onTap: widget.onOpenHistory ??
                        () => _openSongLibrary(context, favorites: false),
                  ),
                  SettingsRow(
                    icon: Icons.download_for_offline_rounded,
                    iconColor: const Color(0xFF30A9D8),
                    title: '下载管理',
                    onTap: () => _openPage(context, const DownloadsView()),
                  ),
                ],
              ),
            const SettingsSection('更多'),
            SettingsGroup(
              children: [
                SettingsRow(
                  icon: Icons.handyman_rounded,
                  iconColor: const Color(0xFFAD54D8),
                  title: '工具箱',
                  subtitle: 'AI 绘画、视频解析与歌单导入',
                  onTap: () => _openPage(context, const ToolsView()),
                ),
                SettingsRow(
                  icon: Icons.shield_outlined,
                  iconColor: const Color(0xFF31BF5A),
                  title: '账号安全',
                  subtitle: '登录设备、密码与账号管理',
                  onTap: auth.isLoggedIn
                      ? () => _openPage(context, const AccountSecurityView())
                      : () => _openLogin(context),
                ),
              ],
            ),
          ];
    if (pinnedHeader == null) return ListView(padding: padding, children: rows);
    final headerHeight =
        topSystemInset(context) + MobilePageToolbar.heightOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: headerHeight)),
            SliverPadding(
              padding: padding,
              sliver: SliverList.list(children: rows),
            ),
          ],
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: pinnedHeader,
        ),
      ],
    );
  }

  List<Widget> _mobileRows(
      BuildContext context, AuthController auth, String name) {
    return [
      _AccountCard(
        name: name,
        email: auth.email,
        avatarUrl: auth.avatarUrl,
        loggedIn: auth.isLoggedIn,
        membershipLoading: _membershipLoading,
        membershipText: _membershipText(),
        membershipActive: _membership?.active == true,
        compact: true,
        onAccountTap: auth.isLoggedIn
            ? () => _openPage(context, const EditProfileView())
            : () => _openLogin(context),
        onMembershipTap: null,
      ),
      const SizedBox(height: 18),
      ProfileSummaryCard(
        onTap: () => _openLogin(context),
        onReport: (report) => _openPage(
            context,
            ListeningReportView(
                initial: report, session: auth.sessionGeneration, owner: auth)),
      ),
      const _ProfileSection('账户'),
      _ProfileGroup(children: [
        _ProfileRow(
          icon: Icons.workspace_premium_rounded,
          iconWidget: const VipBadgeGlyph(color: Colors.white, fontSize: 7.4),
          iconColor: const Color(0xFFFF375F),
          title: '会员权益',
          value: _membershipLoading
              ? '正在读取会员状态'
              : auth.isLoggedIn
                  ? _membershipDisplayName()
                  : '登录后查看会员状态',
          onTap: auth.isLoggedIn
              ? (_membershipError ? _loadMembership : null)
              : () => _openLogin(context),
        ),
        const _ProfileRow(
          icon: Icons.card_giftcard_outlined,
          iconColor: Color(0xFFFF6849),
          title: '推荐有礼',
          value: '暂不可用',
        ),
        _ProfileRow(
          icon: Icons.notifications_rounded,
          iconColor: const Color(0xFFFF3B30),
          title: '通知',
          badgeCount: _unreadNotifications,
          onTap: auth.isLoggedIn
              ? () async {
                  await _openPage(context, const NotificationsView());
                  if (mounted) _loadUnreadNotifications();
                }
              : () => _openLogin(context),
        ),
        _ProfileRow(
          icon: Icons.music_note_rounded,
          iconColor: const Color(0xFFFF2D63),
          title: '黑源账号',
          onTap: auth.isLoggedIn
              ? () => _openPage(context, const QishuiAccountView())
              : () => _openLogin(context),
        ),
        _ProfileRow(
          icon: Icons.lock_rounded,
          iconColor: const Color(0xFF2FC559),
          title: '账号安全',
          onTap: auth.isLoggedIn
              ? () => _openPage(context, const AccountSecurityView())
              : () => _openLogin(context),
        ),
        const _ProfileRow(
          icon: Icons.ios_share_rounded,
          iconColor: Color(0xFFFF2D63),
          title: '我的分享',
          value: '暂不可用',
        ),
      ]),
      const _ProfileSection('设置'),
      _ProfileGroup(children: [
        _ProfilePreferenceRows(onOpen: (page) => _openPage(context, page)),
        _ProfileRow(
          icon: Icons.inventory_2_outlined,
          iconColor: const Color(0xFF8E8E93),
          title: '存储与缓存',
          onTap: () => _openPage(context, const StorageSettingsView()),
        ),
        _ProfileRow(
            icon: Icons.folder_open_rounded,
            iconColor: const Color(0xff3086ed),
            title: '本地音乐扫描',
            onTap: () => _openPage(context, const LocalScanSettingsView())),
        if (PlatformMotion.isAndroid(context))
          _ProfileRow(
              icon: Icons.subtitles_outlined,
              iconColor: const Color(0xffff375f),
              title: '悬浮歌词',
              onTap: () => _openPage(context, const FloatingLyricsView())),
        _ProfileRow(
            icon: Icons.info_outline_rounded,
            iconColor: const Color(0xff8e8e93),
            title: '关于 DuckMusic',
            onTap: () => _openPage(context, const AboutView())),
      ]),
      const _ProfileSection('我的音乐'),
      _ProfileGroup(children: [
        _ProfileRow(
          icon: Icons.library_music_rounded,
          iconColor: const Color(0xFFFF2D63),
          title: '打开资料库',
          onTap: widget.onOpenLibrary ?? () => _openLibrary(context),
        ),
        _ProfileRow(
          icon: Icons.handyman_outlined,
          iconColor: const Color(0xFF625BE8),
          title: '工具箱',
          onTap: () => _openPage(context, const ToolsView()),
        ),
      ]),
    ];
  }

  void _openLibrary(BuildContext context) {
    _openPage(
        context,
        LibraryView(
          onOpenFavorites: widget.onOpenFavorites ??
              () => _openSongLibrary(context, favorites: true),
          onOpenHistory: widget.onOpenHistory ??
              () => _openSongLibrary(context, favorites: false),
        ));
  }

  void _openLogin(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginView()),
    );
  }

  Future<void> _openSongLibrary(
    BuildContext context, {
    required bool favorites,
  }) async {
    final token = context.read<AuthController>().token;
    if (token == null) {
      _openLogin(context);
      return;
    }
    await _openPage(
      context,
      UserLibraryView(
        title: favorites ? '喜欢的音乐' : '播放历史',
        kind: favorites ? UserLibraryKind.favorites : UserLibraryKind.history,
        loader: () async {
          final items = favorites
              ? await UserApi().getFavorites(token)
              : await UserApi().getHistory(token);
          return items.map(itemToSong).toList();
        },
        onRemove: (song) => _removeLibrarySong(
          song,
          token: token,
          favorites: favorites,
        ),
        onClear: favorites
            ? null
            : (songs) async {
                for (final song in songs) {
                  final recordId = song.libraryId;
                  if (recordId != null) {
                    await UserApi().deleteHistory(recordId, token);
                  }
                }
              },
      ),
    );
  }

  Future<void> _removeLibrarySong(
    Song song, {
    required String token,
    required bool favorites,
  }) async {
    if (favorites) {
      await UserApi().removeFavorite(song.id, song.source, token);
      return;
    }
    final recordId = song.libraryId;
    if (recordId != null) await UserApi().deleteHistory(recordId, token);
  }

  void _openPlaylists(
    BuildContext context, {
    required UserPlaylistFilter filter,
  }) {
    if (context.read<AuthController>().token == null) {
      _openLogin(context);
      return;
    }
    _openPage(context, UserPlaylistsView(filter: filter));
  }

  Future<void> _openPage(BuildContext context, Widget page) async {
    final keepDock = page is ListeningReportView ||
        page is NotificationsView ||
        page is StorageSettingsView ||
        page is LocalScanSettingsView ||
        page is FloatingLyricsView ||
        page is AboutView;
    final visibility = keepDock ? widget.onReportVisibility : null;
    visibility?.call(true);
    try {
      await Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => page));
    } finally {
      visibility?.call(false);
    }
  }

  void _openSettings(BuildContext context) {
    _openPage(context, const SettingsView());
  }

  bool _isCurrentMembershipRequest(
    AuthController auth,
    String token,
    int generation,
    int requestVersion,
  ) {
    return mounted &&
        identical(_membershipAuth, auth) &&
        _membershipToken == token &&
        _membershipGeneration == generation &&
        auth.token == token &&
        auth.sessionGeneration == generation &&
        _membershipRequestVersion == requestVersion;
  }

  Future<void> _loadMembership() async {
    final auth = _membershipAuth;
    final token = _membershipToken;
    final generation = _membershipGeneration;
    if (_membershipLoading ||
        auth == null ||
        token == null ||
        generation == null ||
        !_isCurrentMembershipRequest(
          auth,
          token,
          generation,
          _membershipRequestVersion,
        )) {
      return;
    }
    final requestVersion = ++_membershipRequestVersion;
    bool isCurrent() =>
        _isCurrentMembershipRequest(auth, token, generation, requestVersion);
    setState(() {
      _membershipLoading = true;
      _membershipError = false;
    });
    try {
      final membership = await MembershipApi().getMembership(token);
      if (isCurrent()) {
        setState(() {
          _membership = membership;
          _membershipError = false;
        });
      }
    } catch (_) {
      if (isCurrent()) {
        setState(() => _membershipError = true);
      }
    } finally {
      if (isCurrent()) setState(() => _membershipLoading = false);
    }
  }

  bool _isCurrentNotificationRequest(
    AuthController auth,
    String token,
    int generation,
    int requestVersion,
  ) {
    return mounted &&
        identical(_membershipAuth, auth) &&
        _membershipToken == token &&
        _membershipGeneration == generation &&
        auth.token == token &&
        auth.sessionGeneration == generation &&
        _notificationRequestVersion == requestVersion;
  }

  Future<void> _loadUnreadNotifications() async {
    final auth = _membershipAuth;
    final token = _membershipToken;
    final generation = _membershipGeneration;
    if (auth == null || token == null || generation == null) return;
    final requestVersion = ++_notificationRequestVersion;
    try {
      final unread = await NotificationApi().getUnreadCount(token);
      if (_isCurrentNotificationRequest(
          auth, token, generation, requestVersion)) {
        if (unread != _unreadNotifications) {
          setState(() => _unreadNotifications = unread);
        }
      }
    } catch (_) {
      // Unread count is advisory; never fabricate numbers or disrupt profile.
    }
  }

  String _membershipText() {
    if (_membershipLoading) return '加载中...';
    if (_membershipError) return '状态获取失败，点击重试';
    final membership = _membership;
    if (membership == null) return '加载中...';
    if (!membership.active) return '尚未开通会员';
    if (membership.lifetime) return '${membership.typeName ?? '永久'} · 长期有效';
    final expiresAt = membership.expiresAt;
    if (expiresAt == null) return membership.typeName ?? '有效会员';
    final date =
        '${expiresAt.year}-${expiresAt.month.toString().padLeft(2, '0')}'
        '-${expiresAt.day.toString().padLeft(2, '0')}';
    return '${membership.typeName ?? '会员'} · 有效期至 $date';
  }

  String _membershipDisplayName() {
    final text = _membershipText();
    if (_membershipLoading || _membershipError || _membership?.active != true) {
      return text;
    }
    final name = _membership?.typeName;
    return name == null || name == '永久' ? '永久会员' : name;
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.name,
    required this.email,
    required this.avatarUrl,
    required this.loggedIn,
    required this.membershipLoading,
    required this.membershipText,
    required this.membershipActive,
    required this.onAccountTap,
    required this.onMembershipTap,
    this.compact = false,
  });

  final String name;
  final String? email;
  final String? avatarUrl;
  final bool loggedIn;
  final bool membershipLoading;
  final String membershipText;
  final bool membershipActive;
  final VoidCallback onAccountTap;
  final VoidCallback? onMembershipTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (compact) {
      return MusicGlassSurface(
        key: const ValueKey('profile-account-card'),
        radius: BorderRadius.circular(16),
        tint: scheme.surfaceContainer,
        child: Semantics(
          label: '编辑资料',
          button: true,
          child: GPressScale(
            onTap: onAccountTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 104.9),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                child: Row(children: [
                  UserAvatar(
                    radius: 32.55,
                    name: name,
                    showInitial: loggedIn,
                    imageUrl: loggedIn ? avatarUrl : null,
                    backgroundColor: scheme.surfaceContainerHighest,
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                      child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 22.6,
                              height: 1.2,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Text(loggedIn ? email ?? name : '登录后同步收藏与歌单',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.3,
                              color: scheme.onSurfaceVariant)),
                      if (loggedIn) ...[
                        const SizedBox(height: 7),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                              color: const Color(0xFFFF375F)
                                  .withValues(alpha: .16),
                              borderRadius: BorderRadius.circular(16)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const VipBadgeGlyph(
                                color: Color(0xFFFF375F), fontSize: 7.5),
                            const SizedBox(width: 6),
                            Flexible(
                                child: Text(
                                    membershipText.contains('状态获取失败')
                                        ? '会员状态暂不可用'
                                        : membershipActive
                                            ? membershipText
                                                        .split(' · ')
                                                        .first ==
                                                    '永久'
                                                ? '永久会员'
                                                : membershipText
                                                    .split(' · ')
                                                    .first
                                            : membershipText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        height: 1.3,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFFF375F)))),
                          ]),
                        ),
                      ],
                    ],
                  )),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded,
                      size: 19, color: scheme.onSurfaceVariant),
                ]),
              ),
            ),
          ),
        ),
      );
    }
    return MusicGlassSurface(
      radius: BorderRadius.circular(24),
      tint: PlatformMotion.isAndroid(context) ? scheme.primaryContainer : null,
      child: Column(
        children: [
          GPressScale(
            onTap: onAccountTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: compact ? 104 : 88),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    UserAvatar(
                      radius: 26,
                      name: name,
                      showInitial: loggedIn,
                      imageUrl: loggedIn ? avatarUrl : null,
                      backgroundColor: membershipActive
                          ? scheme.primaryContainer
                          : scheme.surfaceContainerHighest,
                      foregroundColor: membershipActive
                          ? scheme.onPrimaryContainer
                          : loggedIn
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (compact) ...[
                            Text(
                              '编辑资料',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 7),
                          ],
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 20,
                              height: 1.2,
                              fontWeight: TypeScale.semibold,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            loggedIn && email != null && email!.isNotEmpty
                                ? email!
                                : loggedIn
                                    ? name
                                    : '登录后同步收藏与歌单',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Icon(
                      loggedIn
                          ? Icons.manage_accounts_outlined
                          : Icons.arrow_forward_rounded,
                      size: 19,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!compact)
            Padding(
              padding: const EdgeInsets.only(left: 58, right: 16),
              child: Divider(
                height: 0.5,
                thickness: 0.5,
                color: glassHairline(context),
              ),
            ),
          if (!compact)
            SettingsRow(
              icon: Icons.star_rounded,
              iconColor: const Color(0xFFC8A348),
              title: '会员权益',
              subtitle: membershipLoading
                  ? '正在读取会员状态'
                  : loggedIn
                      ? membershipText
                      : '登录后查看会员状态',
              value: loggedIn ? null : '登录',
              onTap: onMembershipTap,
            ),
        ],
      ),
    );
  }
}

/// Watches settings only when this group is visible; account cards need auth only.
class _ProfilePreferenceRows extends StatelessWidget {
  const _ProfilePreferenceRows({required this.onOpen});
  final ValueChanged<Widget> onOpen;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return Column(children: [
      _ProfileRow(
        icon: Icons.brightness_6_outlined,
        iconColor: const Color(0xFF625BE8),
        title: '外观与显示',
        value: const {
          'system': '跟随系统',
          'dark': '深色',
          'light': '浅色',
        }[settings.themeModeId],
        onTap: () => onOpen(const AppearanceSettingsView()),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 58, right: 16),
        child:
            Divider(height: .5, thickness: .5, color: glassHairline(context)),
      ),
      _ProfileRow(
        icon: Icons.play_circle_outline_rounded,
        iconColor: const Color(0xFF34C759),
        title: '播放设置',
        value: qualityLabelForSource(
            settings.source, settings.qualityForSource(settings.source)),
        onTap: () => onOpen(const PlaybackSettingsView()),
      ),
    ]);
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.icon,
    required this.title,
    this.value,
    this.onTap,
    this.iconColor,
    this.iconWidget,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  final Color? iconColor;
  final Widget? iconWidget;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GPressScale(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 45),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: LayoutBuilder(builder: (context, constraints) {
            const titleStyle = TextStyle(fontSize: 14, height: 1.3);
            final valueStyle =
                TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
            double textWidth(String text, TextStyle style) {
              final painter = TextPainter(
                text: TextSpan(
                    text: text,
                    style: DefaultTextStyle.of(context).style.merge(style)),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              )..layout();
              final width = painter.width;
              painter.dispose();
              return width;
            }

            final stackValue = value != null &&
                textWidth(title, titleStyle) +
                        textWidth(value!, valueStyle) +
                        41 +
                        (onTap != null ? 25 : 0) >
                    constraints.maxWidth;
            return Row(children: [
              Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                      color: iconColor ?? scheme.primary,
                      borderRadius: BorderRadius.circular(7)),
                  child: Center(
                    child:
                        iconWidget ?? Icon(icon, size: 19, color: Colors.white),
                  )),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: titleStyle),
                    if (stackValue) ...[
                      const SizedBox(height: 3),
                      Text(value!, style: valueStyle),
                    ],
                  ],
                ),
              ),
              if (badgeCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  key: const ValueKey('profile-notifications-badge'),
                  constraints:
                      const BoxConstraints(minWidth: 22, minHeight: 20),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF3B30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ] else if (value != null && !stackValue) ...[
                const SizedBox(width: 8),
                Text(value!, style: valueStyle),
              ],
              ...[
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded,
                    size: 19, color: scheme.onSurfaceVariant),
              ],
            ]);
          }),
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.onSettings});

  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    if (PlatformMotion.isAndroid(context)) {
      return const MobilePageToolbar(title: '我的');
    }
    return GPageHeader(
      title: '我的',
      inlineActions: true,
      actions: [
        GToolbarButton(
          icon: Icons.settings_outlined,
          tooltip: '设置',
          backgroundColor: Colors.transparent,
          onTap: onSettings,
        ),
      ],
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 8),
      child: Text(title,
          style: TextStyle(
              fontSize: 12,
              height: 1.3,
              color: Theme.of(context).colorScheme.onSurfaceVariant)));
}

class _ProfileGroup extends StatelessWidget {
  const _ProfileGroup({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => MusicGlassSurface(
      radius: BorderRadius.circular(16),
      tint: Theme.of(context).colorScheme.surfaceContainer,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i < children.length - 1)
            Padding(
                padding: const EdgeInsets.only(left: 52),
                child: Divider(
                    height: .5, thickness: .5, color: glassHairline(context))),
        ],
      ]));
}
