import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/services/app_update_service.dart';
import '../../core/services/auto_update_prompt.dart';
import '../../core/services/shorebird_service.dart';
import '../../widgets/glass.dart';
import '../profile/legal_document_view.dart';
import 'settings_components.dart';

enum AboutSection { all, about, service, update, feedback, changes }

class AboutView extends StatefulWidget {
  const AboutView(
      {super.key, this.embedded = false, this.section = AboutSection.all});
  final bool embedded;
  final AboutSection section;

  static Future<void> showLicenses(BuildContext context) async {
    final full = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withAlpha(125),
      builder: (_) => const _LicenseSheet(),
    );
    if (full == true && context.mounted) {
      showLicensePage(context: context, applicationName: 'DuckMusic');
    }
  }

  @override
  State<AboutView> createState() => _AboutViewState();
}

class _AboutViewState extends State<AboutView> {
  Future<UpdateCheckResult>? _latestNotes;
  bool _checkingUpdate = false;
  bool? _backgroundUpdates;
  double? _downloadProgress;
  UpdateDownloadPhase _downloadPhase = UpdateDownloadPhase.connecting;
  String _updateText = '点击检查新版本';
  String _serviceStatus = '检查中';
  AppInstallIdentity? _identity;
  bool _identityLoaded = false;
  bool _checkingService = false;
  final _events = <String>[];

  // Only record local labels and numbers, never response bodies or errors.
  void _record(String event) {
    if (_events.length >= 30) _events.removeAt(0);
    _events.add('${DateTime.now().toIso8601String()}  $event');
  }

  /// 当前正在进行更新的服务实例，取消下载必须作用于同一个实例。
  AppUpdateService? _activeUpdateService;

  @override
  void dispose() {
    // 离开页面时若仍在下载，主动取消，避免后台长期挂起等待网络。
    _activeUpdateService?.cancelDownload();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.section == AboutSection.changes) {
      _latestNotes = AppUpdateService().checkLatest();
    }
    if (widget.section == AboutSection.feedback ||
        widget.section == AboutSection.all ||
        widget.section == AboutSection.service) {
      _checkService();
    }
    if (Platform.isAndroid) {
      BackgroundUpdateSettings.enabled().then((value) {
        if (mounted) setState(() => _backgroundUpdates = value);
      });
    }
    AppUpdateService.androidIdentity().then((value) {
      if (!mounted) return;
      setState(() {
        _identity = value;
        _identityLoaded = true;
      });
    });
  }

  Future<void> _checkService() async {
    if (_checkingService) return;
    _checkingService = true;
    final timer = Stopwatch()..start();
    if (mounted) setState(() => _serviceStatus = '检查中');
    try {
      final response = await http
          .get(Uri.parse(AppConfig.apiBaseUrl))
          .timeout(const Duration(seconds: 6));
      if (!mounted) return;
      setState(() {
        final code = response.statusCode;
        _serviceStatus = code >= 200 && code < 300 ? '运行正常' : 'HTTP $code';
        _record('服务检测 HTTP $code · ${timer.elapsedMilliseconds} ms');
      });
    } catch (_) {
      _record('服务连接失败 · ${timer.elapsedMilliseconds} ms');
      if (mounted) setState(() => _serviceStatus = '暂时无法连接');
    } finally {
      _checkingService = false;
    }
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate || _downloadProgress != null) return;
    setState(() {
      _checkingUpdate = true;
      _updateText = '正在检查更新';
    });
    final service = AppUpdateService();
    final result = await service.checkLatest();
    if (!mounted) return;
    _record('检查更新 ${result.status.name}');
    setState(() => _checkingUpdate = false);
    if (result.status == UpdateCheckStatus.failed) {
      setState(() => _updateText = result.message ?? '检查更新失败');
      _message(_updateText);
      return;
    }
    final release = result.release!;
    if (result.status == UpdateCheckStatus.upToDate) {
      setState(() => _updateText = '当前暂无可用更新');
      _message('已是最新版本（${release.version}）');
      return;
    }
    setState(() => _updateText = '发现新版本 ${release.version}');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('发现新版本 ${release.version}'),
        content: Text(
          release.assetUrl == null || Platform.isIOS
              ? '当前平台将打开官方发布页面继续更新。'
              : '安装包已准备好，是否立即下载？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              release.assetUrl == null || Platform.isIOS ? '打开' : '下载',
            ),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    if (release.assetUrl == null || Platform.isIOS) {
      final opened = await service.openReleaseDestination(release);
      if (!opened) _message('无法打开更新地址');
      return;
    }
    setState(() {
      _downloadProgress = 0;
      _downloadPhase = UpdateDownloadPhase.connecting;
    });
    _activeUpdateService = service;
    final path = await service.downloadUpdate(
      release.assetUrl!,
      version: release.version,
      onProgress: (progress) {
        if (mounted && _activeUpdateService == service) {
          setState(() => _downloadProgress = progress);
        }
      },
      onPhase: (phase) {
        if (_activeUpdateService != service) return;
        if (mounted) setState(() => _downloadPhase = phase);
        _record('下载 ${phase.name}');
      },
    );
    if (!mounted) return;
    if (_activeUpdateService != service) return;
    _record(path == null ? '下载失败' : '下载完成');
    setState(() => _downloadProgress = null);
    _activeUpdateService = null;
    if (path == null) {
      _message('更新包下载失败');
      return;
    }
    if (!await service.installUpdate(path)) {
      _message(service.installError ?? '无法打开系统安装器');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isAndroid && !widget.embedded) return _androidPage(context);
    final scheme = Theme.of(context).colorScheme;
    final section = widget.section;
    final about = section == AboutSection.all || section == AboutSection.about;
    final update =
        section == AboutSection.all || section == AboutSection.update;
    final service =
        section == AboutSection.all || section == AboutSection.service;
    return Scaffold(
      backgroundColor: widget.embedded ? Colors.transparent : null,
      appBar: widget.embedded
          ? null
          : GAppBar(
              title: '关于 ${AppConfig.appName}',
              onBack: () => Navigator.of(context).maybePop(),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
        children: [
          if (about) ...[
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  'assets/branding/app_icon.png',
                  width: 100,
                  height: 100,
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              AppConfig.appName,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: TypeScale.heavy),
            ),
            const SizedBox(height: 5),
            Text(
              '版本 ${_identity?.description ?? AppConfig.appVersion}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5),
            ),
          ],
          if (section == AboutSection.feedback) ...[
            const SettingsSection('支持与诊断', first: true),
            SettingsGroup(children: [
              SettingsRow(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: '意见反馈',
                  subtitle: '前往 GitHub Issues 描述问题，请勿提交账号或个人信息',
                  onTap: () => _open(
                      'https://github.com/${AppConfig.updateRepository}/issues/new')),
              SettingsRow(
                  icon: Icons.forum_outlined,
                  title: '查看已有反馈',
                  onTap: () => _open(
                      'https://github.com/${AppConfig.updateRepository}/issues')),
              SettingsRow(
                  icon: Icons.cloud_outlined,
                  title: '服务状态',
                  value: _serviceStatus,
                  onTap: _checkService),
              SettingsRow(
                  icon: Icons.ios_share_rounded,
                  title: '导出诊断日志',
                  subtitle: '预览并复制版本、系统和本次检查结果',
                  onTap: _diagnostics),
            ]),
          ],
          if (section == AboutSection.changes) ...[
            const SettingsSection('最新版本', first: true),
            FutureBuilder<UpdateCheckResult>(
                future: _latestNotes,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  final release = snapshot.data?.release;
                  final notes = release?.notes?.trim();
                  return SettingsGroup(children: [
                    SettingsRow(
                        icon: Icons.history_rounded,
                        title: release == null
                            ? '无法读取更新日志'
                            : 'DuckMusic ${release.version}',
                        value: '刷新',
                        onTap: () => setState(() =>
                            _latestNotes = AppUpdateService().checkLatest())),
                    if (release != null)
                      Padding(
                          padding: const EdgeInsets.all(16),
                          child: Align(
                              alignment: Alignment.centerLeft,
                              child: SelectableText(
                                  notes == null || notes.isEmpty
                                      ? '该版本没有附带更新说明。'
                                      : notes,
                                  style: const TextStyle(
                                      fontSize: 14, height: 1.5)))),
                    SettingsRow(
                        icon: Icons.open_in_new,
                        title: '查看全部发布记录',
                        onTap: () => _open(
                            'https://github.com/${AppConfig.updateRepository}/releases')),
                  ]);
                }),
          ],
          if (update || service) ...[
            if (section == AboutSection.all) const SettingsSection('版本与服务'),
            SettingsGroup(
              children: [
                if (update)
                  SettingsRow(
                    icon: Icons.system_update_alt_rounded,
                    title: '检查更新',
                    subtitle: _downloadProgress == null
                        ? _updateText
                        : _downloadPhase ==
                                UpdateDownloadPhase.waitingForNetwork
                            ? '网络已断开，等待联网后自动继续…'
                            : '正在下载 ${(_downloadProgress! * 100).round()}%',
                    trailing: _checkingUpdate || _downloadProgress != null
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: _downloadPhase ==
                                    UpdateDownloadPhase.waitingForNetwork
                                ? const Icon(Icons.cloud_off_outlined, size: 20)
                                : CircularProgressIndicator(
                                    strokeWidth: 2,
                                    value: _downloadProgress,
                                  ),
                          )
                        : null,
                    onTap: _downloadProgress != null &&
                            _downloadPhase ==
                                UpdateDownloadPhase.waitingForNetwork
                        ? () {
                            // 等待网络时允许用户主动取消，避免长期挂起。
                            _activeUpdateService?.cancelDownload();
                            if (mounted) {
                              setState(() => _downloadProgress = null);
                            }
                          }
                        : _checkUpdate,
                  ),
                if (service)
                  SettingsRow(
                    icon: Icons.cloud_rounded,
                    title: '服务状态',
                    value: _serviceStatus,
                    onTap: _checkService,
                  ),
                if (update)
                  SettingsRow(
                    icon: Icons.bolt_rounded,
                    title: '热更新补丁',
                    value:
                        context.watch<ShorebirdService?>()?.patchLabel ?? '未启用',
                    onTap: () =>
                        context.read<ShorebirdService?>()?.checkAndDownload(),
                  ),
              ],
            ),
          ],
          if (about) ...[
            const SettingsSection('开源软件'),
            SettingsGroup(children: [
              SettingsRow(
                  icon: Icons.code_rounded,
                  title: '对应版本源码',
                  subtitle: 'DuckMusic 与 Folia · AGPL-3.0',
                  onTap: () => launchUrl(
                      Uri.parse(
                          'https://api.751152.xyz/updates/DuckMusic-Flutter-v${AppConfig.appVersion}-source.tar.gz'),
                      mode: LaunchMode.externalApplication)),
              SettingsRow(
                  icon: Icons.description_outlined,
                  title: '开源许可证',
                  subtitle: 'Folia · AnimCJK · 第三方依赖',
                  onTap: () => showLicensePage(
                      context: context, applicationName: AppConfig.appName)),
            ]),
            const SizedBox(height: 28),
            Text(
              '${AppConfig.appName} 是独立开发的跨平台音乐客户端。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  String? get _version {
    final version =
        _identity?.version ?? const String.fromEnvironment('APP_VERSION');
    return version.isEmpty ? null : version;
  }

  Future<void> _open(String address) async {
    try {
      if (await launchUrl(Uri.parse(address),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // The system may have no external browser.
    }
    _message('无法打开链接');
  }

  Future<void> _diagnostics() async {
    final report = [
      'DuckMusic · ${_identity?.description ?? _version ?? AppConfig.appVersion}',
      Platform.operatingSystem,
      '服务状态：$_serviceStatus',
      ..._events,
    ].join('\n');
    final copy = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('本次诊断日志'),
              content: SingleChildScrollView(child: SelectableText(report)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('关闭')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('复制日志')),
              ],
            ));
    if (copy != true) return;
    try {
      await Clipboard.setData(ClipboardData(text: report));
      _message('已复制诊断日志');
    } catch (_) {
      _message('复制失败');
    }
  }

  Widget _androidPage(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final background = dark ? const Color(0xff1a1a1c) : const Color(0xfff2f2f7);
    final secondary = dark ? const Color(0xffb5b5ba) : const Color(0xff626269);
    final accent = dark ? const Color(0xffff375f) : const Color(0xffcb2049);
    final identity = _identity;
    final version = identity != null
        ? '版本 ${identity.version}（构建 ${identity.buildNumber}）'
        : !_identityLoaded
            ? '正在读取版本'
            : _version == null
                ? '版本信息不可用'
                : '版本 $_version';
    const repo = 'https://github.com/${AppConfig.updateRepository}';
    final waiting = _downloadProgress != null &&
        _downloadPhase == UpdateDownloadPhase.waitingForNetwork;
    final progress = _downloadProgress;
    void legal(LegalDocumentType type) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => LegalDocumentView(type: type)));

    Widget card(List<Widget> children) => Material(
          color: dark ? const Color(0xff272729) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children),
        );
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 19, 16, 9),
          child: Text(text,
              style: TextStyle(color: secondary, fontSize: 14, height: 1.4)),
        );
    Widget row(IconData icon, String title, VoidCallback onTap,
            {String? value, String? detail, bool first = false}) =>
        InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: detail == null ? 53 : 64),
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: Row(children: [
                  SizedBox(
                      width: 30, child: Icon(icon, size: 23, color: accent)),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Container(
                    constraints:
                        BoxConstraints(minHeight: detail == null ? 53 : 64),
                    decoration: first
                        ? null
                        : BoxDecoration(
                            border: Border(
                                top: BorderSide(
                                    color: scheme.onSurface.withAlpha(28),
                                    width: 0.5))),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(title, style: const TextStyle(fontSize: 17)),
                            if (detail != null)
                              Text(detail,
                                  style: TextStyle(
                                      fontSize: 14, color: secondary)),
                          ])),
                      if (value != null)
                        Flexible(
                            flex: 2,
                            fit: FlexFit.tight,
                            child: Text(value,
                                textAlign: TextAlign.end,
                                style:
                                    TextStyle(color: secondary, fontSize: 16))),
                      Icon(Icons.chevron_right_rounded,
                          size: 21, color: secondary),
                    ]),
                  )),
                ])),
          ),
        );
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
          backgroundColor: background,
          scrolledUnderElevation: 0,
          centerTitle: true,
          leadingWidth: 80,
          leading: BackButton(color: accent),
          title: const Text('关于 DuckMusic',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
      body: SafeArea(
          top: false,
          child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 145),
              children: [
                card([
                  const SizedBox(height: 22),
                  Center(
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(19),
                          child: Image.asset('assets/branding/app_icon.png',
                              width: 82, height: 82))),
                  const SizedBox(height: 13),
                  const Text('DuckMusic',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 21)),
                  const SizedBox(height: 4),
                  Text(version,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: secondary, fontSize: 14)),
                  const SizedBox(height: 22),
                ]),
                heading('版本与服务'),
                card([
                  row(
                      Icons.system_update_alt_rounded,
                      '检查更新',
                      waiting
                          ? () {
                              _activeUpdateService?.cancelDownload();
                              _activeUpdateService = null;
                              _record('取消下载');
                              setState(() {
                                _downloadProgress = null;
                                _updateText = '已取消下载';
                              });
                            }
                          : _checkUpdate,
                      first: true,
                      value: progress == null
                          ? _updateText
                          : waiting
                              ? '等待联网，点按取消'
                              : '正在下载 ${(progress * 100).round()}%'),
                  SwitchListTile.adaptive(
                    title: const Text('后台自动下载更新'),
                    subtitle: const Text('仅限 Wi-Fi，下载完成后提示安装'),
                    value: _backgroundUpdates ?? true,
                    onChanged: _backgroundUpdates == null
                        ? null
                        : (value) async {
                            setState(() => _backgroundUpdates = value);
                            await BackgroundUpdateSettings.setEnabled(value);
                          },
                  ),
                  row(Icons.history_rounded, '更新日志',
                      () => _open('$repo/releases')),
                  row(Icons.sensors_rounded, '服务状态', _checkService,
                      value: _serviceStatus),
                  row(
                      Icons.bolt_rounded,
                      '热更新补丁',
                      () =>
                          context.read<ShorebirdService?>()?.checkAndDownload(),
                      value: context.watch<ShorebirdService?>()?.patchLabel ??
                          '未启用'),
                ]),
                heading('支持与诊断'),
                card([
                  row(Icons.chat_bubble_outline_rounded, '意见反馈',
                      () => _open('$repo/issues'),
                      first: true, value: 'GitHub Issues'),
                  row(Icons.ios_share_rounded, '导出诊断日志', _diagnostics,
                      detail: '仅含版本、系统及本次服务与更新状态'),
                ]),
                heading('法律与许可'),
                card([
                  row(Icons.article_outlined, '用户协议',
                      () => legal(LegalDocumentType.agreement),
                      first: true),
                  row(Icons.privacy_tip_outlined, '隐私政策',
                      () => legal(LegalDocumentType.privacy)),
                  row(Icons.code_rounded, '开源组件许可',
                      () => AboutView.showLicenses(context)),
                  row(Icons.source_outlined, '对应版本源码', () {
                    if (_version == null) {
                      _message('无法确定安装版本');
                      return;
                    }
                    _open(
                        'https://api.751152.xyz/updates/DuckMusic-Flutter-v$_version-source.tar.gz');
                  }, value: 'AGPL-3.0'),
                ]),
              ])),
    );
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _LicenseSheet extends StatelessWidget {
  const _LicenseSheet();

  // Summary from the SDK and package LICENSE files. The full notices are
  // provided by Flutter's LicenseRegistry, including the assets in main.dart.
  static const _licenses = {
    'Flutter': 'BSD-3-Clause',
    'provider': 'MIT',
    'http': 'BSD-3-Clause',
    'shared_preferences': 'BSD-3-Clause',
    'path_provider': 'BSD-3-Clause',
    'just_audio': 'MIT',
    'media_kit': 'MIT',
    'url_launcher': 'BSD-3-Clause',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 12, 14, 18),
        child: Material(
          color: dark ? const Color(0xff27262b) : Colors.white,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('开源组件许可',
                        style: TextStyle(
                            fontSize: 21, fontWeight: FontWeight.bold)),
                    Text('DuckMusic 基于以下开源项目构建',
                        style: TextStyle(
                            color: scheme.onSurfaceVariant, fontSize: 13)),
                    const SizedBox(height: 16),
                    for (final entry in _licenses.entries)
                      Container(
                        constraints: const BoxConstraints(minHeight: 46),
                        decoration: BoxDecoration(
                            border: Border(
                                bottom: BorderSide(
                                    color: scheme.onSurface.withAlpha(28),
                                    width: 0.5))),
                        child: Row(children: [
                          Expanded(
                              child: Text(entry.key,
                                  style: const TextStyle(fontSize: 15))),
                          Flexible(
                              child: Text(entry.value,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                      fontSize: 15,
                                      color: scheme.onSurfaceVariant)))
                        ]),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: dark
                                ? const Color(0xffff375f)
                                : const Color(0xffcb2049),
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15))),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('查看完整开源许可列表',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600))),
                  ])),
        ));
  }
}
