import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/user_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../widgets/glass.dart';
import '../profile/login_view.dart';
import '../../core/config/app_config.dart';
import '../player/share_song_view.dart';
import '../home/desktop_navigation.dart';
import 'create_playlist_dialog.dart';

Future<void> showDesktopPlaylistImport(BuildContext context,
    {UserApi? api}) async {
  final token = await showDialog<String>(
    context: context,
    barrierColor: const Color(0x5210101a),
    builder: (_) => PlaylistImportView._desktop(api),
  );
  if (token != null && context.mounted) {
    await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => ShareSongView(token: token)));
  }
}

/// 从网易云、QQ 音乐等平台的歌单链接导入用户歌单。
class PlaylistImportView extends StatefulWidget {
  const PlaylistImportView({super.key, this.onImported})
      : _sheet = false,
        _api = null;
  const PlaylistImportView._desktop(this._api)
      : _sheet = true,
        onImported = null;
  final bool _sheet;
  final UserApi? _api;

  final VoidCallback? onImported;

  @override
  State<PlaylistImportView> createState() => _PlaylistImportViewState();
}

class _PlaylistImportViewState extends State<PlaylistImportView> {
  final TextEditingController _urlController = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final url = _urlController.text.trim();
    final auth = context.read<AuthController>();
    if (_loading) return;
    if (!auth.isLoggedIn || auth.token == null) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const LoginView()),
      );
      return;
    }
    final parsed = Uri.tryParse(url);
    if (parsed == null ||
        !['https', 'http'].contains(parsed.scheme) ||
        parsed.host.isEmpty) {
      setState(() {
        _error = '请输入有效的歌单链接';
        _success = null;
      });
      return;
    }

    if (widget._sheet &&
        parsed.host == Uri.parse(AppConfig.userContentBaseUrl).host &&
        parsed.pathSegments.length == 3 &&
        parsed.path.startsWith('/share/music/') &&
        parsed.pathSegments.last.isNotEmpty) {
      Navigator.of(context).pop(parsed.pathSegments.last);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _success = null;
    });
    try {
      final result =
          await (widget._api ?? UserApi()).importPlaylist(url, auth.token!);
      if (!mounted) return;
      final name = result['name'] as String?;
      final count = (result['trackCount'] as num?)?.toInt();
      final suffix = count == null ? '' : '，共 $count 首歌曲';
      widget.onImported?.call();
      setState(() {
        _success = '导入成功${name == null || name.isEmpty ? '' : '：$name'}$suffix';
        _urlController.clear();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget._sheet) return _desktopSheet(context);
    final auth = context.watch<AuthController>();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: GAppBar(
        title: '导入歌单',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
            children: [
              GSurface(
                padding: const EdgeInsets.all(20),
                alpha: 0.06,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.playlist_add_rounded,
                            color: scheme.primary, size: 24),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            '导入外部歌单',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: TypeScale.semibold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '粘贴网易云音乐、QQ 音乐或其他支持平台的歌单分享链接。',
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _urlController,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _import(),
                      enabled: !_loading,
                      decoration: const InputDecoration(
                        labelText: '歌单链接',
                        hintText: 'https://music.163.com/playlist?id=...',
                        prefixIcon: Icon(Icons.link_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    GButton(
                      label: _loading ? '导入中…' : '开始导入',
                      icon: Icons.file_download_outlined,
                      expand: true,
                      loading: _loading,
                      onTap: _loading ? null : _import,
                    ),
                    if (!auth.isLoggedIn) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: TextButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => const LoginView()),
                          ),
                          icon: const Icon(Icons.login, size: 16),
                          label: const Text('登录后导入到你的歌单'),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!,
                          style: TextStyle(color: scheme.error, fontSize: 13)),
                    ],
                    if (_success != null) ...[
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.check_circle,
                              color: scheme.primary, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(_success!,
                                style: TextStyle(
                                    color: scheme.primary, fontSize: 13)),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '导入后的歌单会同步到“我的歌单”，歌曲列表由服务端从原平台重新获取。',
                style: TextStyle(fontSize: 12, color: scheme.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _paste() async {
    final value = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted || _loading || value == null || value.isEmpty) return;
    setState(() {
      _urlController.value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length));
      _error = null;
      _success = null;
    });
  }

  Widget _desktopSheet(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final fill = scheme.onSurface.withValues(alpha: .06);
    return Dialog(
      alignment: Alignment.bottomCenter,
      insetPadding: const EdgeInsets.all(8),
      backgroundColor: scheme.brightness == Brightness.dark
          ? const Color(0xff303034)
          : const Color(0xfff1f2f7),
      constraints: const BoxConstraints(maxWidth: 560),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(34)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('通过链接导入',
                      style: TextStyle(
                          fontSize: 18,
                          height: 1.25,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 5),
                  Text('支持外部歌单链接和 DuckMusic 单曲分享链接',
                      style:
                          TextStyle(fontSize: 13, height: 1.3, color: muted)),
                ])),
            DesktopActionButton(
                icon: CupertinoIcons.xmark,
                size: 34,
                iconSize: 15,
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop()),
            const SizedBox(width: 5),
          ]),
          Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 0, 9),
              child: Text('分享链接',
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: muted,
                      fontWeight: FontWeight.w600))),
          DesktopPlaylistField(
            controller: _urlController,
            hint: '输入歌单或单曲分享链接',
            enabled: !_loading,
            prefix: Icon(CupertinoIcons.link, size: 17, color: muted),
            suffix: Padding(
                padding: const EdgeInsets.all(10),
                child: TextButton(
                    onPressed: _loading ? null : _paste,
                    style: TextButton.styleFrom(
                        minimumSize: const Size(46, 28),
                        foregroundColor: scheme.onSurface,
                        backgroundColor: fill,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: EdgeInsets.zero),
                    child: const Text('粘贴',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)))),
            onSubmitted: (_) {
              if (_urlController.text.trim().isNotEmpty) _import();
            },
            onChanged: (_) => setState(() {
              _error = null;
              _success = null;
            }),
          ),
          Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 0, 16),
              child: Wrap(spacing: 6, runSpacing: 4, children: [
                for (final label in ['歌单', 'DuckMusic 单曲'])
                  Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                          color: fill, borderRadius: BorderRadius.circular(16)),
                      child: Text(label,
                          style: TextStyle(
                              fontSize: 11,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: muted))),
              ])),
          if (_error != null || _success != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error ?? _success!,
                    style: TextStyle(
                        color:
                            _error != null ? scheme.error : scheme.onSurface))),
          FilledButton(
              onPressed: _loading || _urlController.text.trim().isEmpty
                  ? null
                  : _import,
              style: FilledButton.styleFrom(
                  backgroundColor: scheme.onSurface,
                  foregroundColor: scheme.surface,
                  minimumSize: const Size(0, 44),
                  visualDensity: VisualDensity.standard,
                  disabledBackgroundColor: fill,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: Text(_loading ? '导入中…' : '打开链接',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }
}
