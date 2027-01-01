import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/api/music_social_api.dart';
import '../../core/api/user_api.dart';
import '../../core/services/user_playlist_library.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/membership_api.dart';
import '../../core/api/notification_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/config/app_config.dart';
import '../../core/models/membership.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/user_avatar.dart';
import '../home/desktop_navigation.dart';
import '../player/share_song_view.dart';
import '../profile/edit_profile_view.dart';
import '../profile/login_view.dart';
import '../profile/listening_report_view.dart';
import 'about_view.dart';
import 'account_security_view.dart';
import 'appearance_settings_view.dart';
import 'desktop_settings_view.dart';
import 'desktop_appearance.dart';
import 'library_order_view.dart';
import 'ios_sideload_view.dart';
import 'listening_ranking_view.dart';
import 'local_scan_settings_view.dart';
import 'notifications_view.dart';
import 'playback_settings_view.dart';
import 'qishui_account_view.dart';
import 'settings_components.dart';
import 'storage_settings_view.dart';

part 'desktop_library_settings.dart';
part 'desktop_account_overview.dart';
part 'desktop_membership.dart';

enum _Section {
  account('账户概览', CupertinoIcons.person_crop_circle),
  playback('播放与音质', CupertinoIcons.slider_horizontal_3),
  appearance('外观与显示', CupertinoIcons.paintbrush),
  localScan('本地音乐扫描', CupertinoIcons.folder),
  desktop('桌面体验', CupertinoIcons.keyboard),
  membership('会员权益', CupertinoIcons.star),
  notifications('通知', CupertinoIcons.bell),
  security('账号安全', CupertinoIcons.shield),
  shares('我的分享', CupertinoIcons.share),
  sourceAccount('黑源账号', CupertinoIcons.headphones),
  storage('存储与缓存', CupertinoIcons.archivebox),
  sync('云端同步', CupertinoIcons.cloud),
  service('服务状态', CupertinoIcons.waveform_path),
  about('关于 DuckMusic', CupertinoIcons.info_circle),
  update('软件更新', CupertinoIcons.arrow_down_circle),
  feedback('反馈与申诉', CupertinoIcons.bubble_left),
  changes('更新日志', CupertinoIcons.clock),
  tools('通用', CupertinoIcons.gear),
  extras('更多外观选项', CupertinoIcons.paintbrush_fill);

  const _Section(this.title, this.icon);
  final String title;
  final IconData icon;
}

class DesktopSettingsWorkspace extends StatefulWidget {
  const DesktopSettingsWorkspace(
      {super.key, this.onOpenHistory, this.onOpenFavorites});
  final VoidCallback? onOpenHistory;
  final VoidCallback? onOpenFavorites;

  @override
  State<DesktopSettingsWorkspace> createState() =>
      DesktopSettingsWorkspaceState();
}

class DesktopSettingsWorkspaceState extends State<DesktopSettingsWorkspace> {
  static const _groups = {
    '': [_Section.account],
    '偏好与播放': [
      _Section.playback,
      _Section.appearance,
      _Section.localScan,
      _Section.desktop
    ],
    '账户与服务': [
      _Section.membership,
      _Section.notifications,
      _Section.security,
      _Section.shares,
      _Section.sourceAccount
    ],
    '数据与设备': [_Section.storage, _Section.sync, _Section.service],
    '关于': [
      _Section.about,
      _Section.update,
      _Section.feedback,
      _Section.changes,
    ],
    'DuckMusic': [_Section.tools, _Section.extras],
  };
  _Section _selected = _Section.account;
  final _storage = PageStorageBucket();
  final _accountKey = GlobalKey<_AccountOverviewState>();

  void refreshAccount() => _accountKey.currentState?.refresh();
  void showMembership() => _select(_Section.membership);

  bool _ordering = false;
  _AccountDetail? _detail;

  void showAccount() => _select(_Section.account);

  bool closeDetail() {
    if (_detail == null && !_ordering && _selected == _Section.account) {
      return false;
    }
    _select(_ordering ? _Section.appearance : _Section.account);
    return true;
  }

  void showDesktopPreferences() => _select(_Section.desktop);

  void _select(_Section section) => setState(() {
        _detail = null;
        _selected = section;
        _ordering = false;
      });

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController?>();
    final detail = _detail;
    if (detail != null &&
        (detail.session != auth?.sessionGeneration ||
            !identical(detail.auth, auth) ||
            auth?.isLoggedIn != true)) {
      _detail = null;
    }
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final background = scheme.brightness == Brightness.dark
        ? desktopPageColor(context)
        : const Color(0xfff5f5f7);
    return Material(
      color: background,
      child: LayoutBuilder(builder: (context, box) {
        final compact = box.maxWidth < 845;
        final padding = compact ? 12.0 : 40.0;
        final title = _detail?.title ??
            (_ordering
                ? '资料库分类顺序'
                : _selected == _Section.playback
                    ? '播放设置'
                    : _selected == _Section.sync
                        ? '云同步状态'
                        : _selected.title);
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: compact ? 182 : 303,
            child: ListView(
              key: const PageStorageKey('desktop-settings-category-scroll'),
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 30),
              children: [
                const SizedBox(
                    height: 65,
                    child: Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text('设置',
                                style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800))))),
                for (final group in _groups.entries) ...[
                  if (group.key.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 14, 8, 2),
                      child: Text(group.key,
                          style: TextStyle(
                              height: 15 / 11,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: muted)),
                    ),
                  for (final section in group.value)
                    ListTile(
                      dense: true,
                      minTileHeight: 37,
                      minVerticalPadding: 3,
                      horizontalTitleGap: 10,
                      minLeadingWidth: 17,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      visualDensity: VisualDensity.standard,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      leading: _categoryIcon(section,
                          section == _selected ? desktopAccent : muted),
                      title: Text(section.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: section == _selected
                                  ? FontWeight.w600
                                  : FontWeight.w400)),
                      trailing: Icon(CupertinoIcons.chevron_right,
                          size: 11,
                          color: scheme.onSurface.withValues(alpha: .3)),
                      selected: section == _selected,
                      selectedTileColor:
                          scheme.onSurface.withValues(alpha: .07),
                      selectedColor: scheme.onSurface,
                      onTap: () => _select(section),
                    ),
                ],
              ],
            ),
          ),
          VerticalDivider(
              width: 1,
              thickness: .5,
              color: scheme.onSurface.withValues(alpha: .085)),
          Expanded(
              child: Padding(
            padding: _detail?.child is EditProfileView && !compact
                ? const EdgeInsets.symmetric(horizontal: 20)
                : EdgeInsets.only(
                    left: _selected == _Section.account && !compact
                        ? 39
                        : padding,
                    right: compact ? 12 : 31),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_selected != _Section.account || _detail != null)
                    SizedBox(
                        height: 52,
                        child: Row(children: [
                          DesktopChromeButton(
                              icon: CupertinoIcons.chevron_left,
                              tooltip: '返回',
                              onPressed: closeDetail),
                          const SizedBox(width: 4),
                          Expanded(
                              child: Semantics(
                                  header: true,
                                  child: Text(title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: muted,
                                          fontSize: 19,
                                          fontWeight: FontWeight.w700)))),
                          if (_ordering)
                            TextButton(
                                style: TextButton.styleFrom(
                                    foregroundColor: desktopAccent,
                                    backgroundColor: scheme.onSurface
                                        .withValues(alpha: .065),
                                    minimumSize: const Size(64, 44),
                                    visualDensity: VisualDensity.standard),
                                onPressed: context
                                    .read<SettingsController>()
                                    .resetLibraryOrder,
                                child: const Text('还原')),
                        ])),
                  Expanded(
                      child: PageStorage(
                          bucket: _storage,
                          child: KeyedSubtree(
                              key: PageStorageKey(
                                  (_selected, _ordering, _detail?.title)),
                              child: _ordering
                                  ? const LibraryOrderView(embedded: true)
                                  : _pane(context)))),
                ]),
          )),
        ]);
      }),
    );
  }

  Widget _categoryIcon(_Section section, Color color) {
    final symbol = switch (section) {
      _Section.membership => _AccountSymbol.crown,
      _Section.account => _AccountSymbol.person,
      _ => null,
    };
    if (symbol == null) return Icon(section.icon, size: 16, color: color);
    return CustomPaint(
        size: const Size.square(16), painter: _SymbolPainter(symbol, color));
  }

  Widget _pane(BuildContext context) => switch (_selected) {
        _Section.account => _detail?.child ??
            _AccountOverview(
              key: _accountKey,
              onOpenHistory: widget.onOpenHistory,
              onOpenFavorites: widget.onOpenFavorites,
              onMembership: showMembership,
              onEdit: (auth) => setState(() => _detail = _AccountDetail(
                  '编辑资料', auth, EditProfileView(onDesktopSaved: showAccount))),
              onReport: (auth, future) => setState(() => _detail =
                  _AccountDetail(
                      '听歌数据报告',
                      auth,
                      ListeningReportView(
                          initial: future,
                          owner: auth,
                          session: auth.sessionGeneration,
                          embedded: true))),
            ),
        _Section.tools => const _GeneralPane(),
        _Section.playback => const PlaybackSettingsView(embedded: true),
        _Section.appearance =>
          DesktopAppearance(onOrder: () => setState(() => _ordering = true)),
        _Section.extras => const AppearanceSettingsView(embedded: true),
        _Section.localScan => const LocalScanSettingsView(embedded: true),
        _Section.desktop => const DesktopSettingsView(embedded: true),
        _Section.membership => const _MembershipPane(),
        _Section.notifications => const NotificationsView(embedded: true),
        _Section.security => const AccountSecurityView(embedded: true),
        _Section.sourceAccount => const QishuiAccountView(embedded: true),
        _Section.storage => const StorageSettingsView(embedded: true),
        _Section.about =>
          const AboutView(embedded: true, section: AboutSection.about),
        _Section.service =>
          const AboutView(embedded: true, section: AboutSection.service),
        _Section.update =>
          const AboutView(embedded: true, section: AboutSection.update),
        _Section.feedback =>
          const AboutView(embedded: true, section: AboutSection.feedback),
        _Section.changes =>
          const AboutView(embedded: true, section: AboutSection.changes),
        _Section.shares => const _LibrarySettings(shares: true),
        _Section.sync => const _LibrarySettings(shares: false),
      };
}

class _SettingsPaneList extends StatelessWidget {
  const _SettingsPaneList({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 36),
        children: children,
      );
}

class _AccountDetail {
  _AccountDetail(this.title, this.auth, this.child)
      : session = auth.sessionGeneration;
  final String title;
  final AuthController auth;
  final int session;
  final Widget child;
}

class _GeneralPane extends StatelessWidget {
  const _GeneralPane();
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SettingsGroup(children: [
            SettingsRow(
                icon: Icons.language,
                title: '音乐源',
                subtitle: '用于首页和发现，搜索音源可单独选择',
                value: AppConfig.browsingMusicSources[settings.source] ??
                    settings.source,
                onTap: () async {
                  final source = await showSettingsPicker<String>(
                    context,
                    title: '音乐源',
                    current: settings.source,
                    options: [
                      for (final source
                          in AppConfig.browsingMusicSources.entries)
                        (value: source.key, label: source.value, detail: null),
                    ],
                  );
                  if (source != null) await settings.setSource(source);
                }),
            SettingsRow(
                icon: CupertinoIcons.chart_bar,
                title: '听歌排行榜',
                onTap: () => _open(context, const ListeningRankingView())),
            if (Theme.of(context).platform == TargetPlatform.macOS ||
                Theme.of(context).platform == TargetPlatform.windows)
              SettingsRow(
                  icon: Icons.phone_iphone,
                  title: 'iOS 安装中心',
                  onTap: () => _open(context, const IosSideloadView())),
          ]),
        ]);
  }
}

void _open(BuildContext context, Widget page) {
  Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
}
