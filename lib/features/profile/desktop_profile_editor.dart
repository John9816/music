part of 'edit_profile_view.dart';

class _DesktopProfileEditor extends StatefulWidget {
  const _DesktopProfileEditor(
      {super.key,
      required this.owner,
      required this.onSaved,
      required this.avatar,
      required this.pick,
      required this.onSaving,
      this.error,
      this.bytes,
      this.filename});
  final AuthController owner;
  final VoidCallback onSaved, pick;
  final ValueChanged<bool> onSaving;
  final Widget avatar;
  final Uint8List? bytes;
  final String? filename, error;
  @override
  State<_DesktopProfileEditor> createState() => _DesktopProfileEditorState();
}

class _DesktopProfileEditorState extends State<_DesktopProfileEditor> {
  late final _session = widget.owner.sessionGeneration;
  late final _name = TextEditingController(text: widget.owner.username);
  late final _email = TextEditingController(text: widget.owner.email);
  bool _saving = false, _editingEmail = false;
  String? _error;
  bool get _current =>
      mounted &&
      identical(widget.owner, context.read<AuthController>()) &&
      widget.owner.isLoggedIn &&
      _session == widget.owner.sessionGeneration;
  bool get _canEdit =>
      widget.owner.username?.isNotEmpty == true &&
      widget.owner.email?.isNotEmpty == true;
  bool get _identityChanged =>
      _canEdit &&
      (_name.text.trim() != widget.owner.username ||
          _email.text.trim() != widget.owner.email);

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_current) return;
    final name = _name.text.trim();
    final email = _email.text.trim();
    final changed = _identityChanged;
    final owner = widget.owner;
    final avatar = widget.bytes;
    final filename = widget.filename;
    if (changed && (name.length < 3 || name.length > 50)) {
      setState(() => _error = '用户名长度应为 3 到 50 个字符');
      return;
    }
    if (changed && email != owner.email && !looksLikeSupportedEmail(email)) {
      setState(() => _error = '请输入有效的 QQ 邮箱或 751152.xyz 邮箱');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    widget.onSaving(true);
    try {
      if (changed) {
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('确认更改登录资料？'),
                    content: SingleChildScrollView(
                        child: Text(
                            '保存后请使用新的登录资料。请确认以下信息正确。\n\n用户名　$name\n邮箱　$email')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('确认更改'))
                    ]));
        if (!_current || confirmed != true) return;
        final ok = await owner.updateProfile(username: name, email: email);
        if (!_current) return;
        if (!ok) {
          setState(() => _error = owner.error ?? '资料更新失败');
          return;
        }
      }
      if (avatar != null && filename != null) {
        final ok = await owner.uploadAvatar(bytes: avatar, filename: filename);
        if (!_current) return;
        if (!ok) {
          setState(() => _error =
              '${changed ? '登录资料已更新，' : ''}${owner.error ?? '头像上传失败'}');
          return;
        }
      }
      if (!mounted || !_current) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('资料已更新')));
      widget.onSaved();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        widget.onSaving(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final dark = c.brightness == Brightness.dark;
    final muted = c.onSurfaceVariant;
    final auth = widget.owner;
    final ready = _current && !_saving;
    Widget title(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(15, 23, 15, 8),
        child: Text(label,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: muted)));
    Widget card(List<Widget> items) => Material(
        color: dark ? const Color(0xff2c2c2e) : Colors.white,
        borderRadius: BorderRadius.circular(15),
        clipBehavior: Clip.antiAlias,
        child: Column(children: items));
    Widget line(String label, Widget value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        constraints: const BoxConstraints(minHeight: 50),
        child: Row(children: [
          Text(label,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          const SizedBox(width: 16),
          Expanded(child: value)
        ]));
    Widget field(String label, TextEditingController controller) => TextField(
        controller: controller,
        enabled: ready && _canEdit,
        autofocus: controller == _email,
        keyboardType: controller == _email
            ? TextInputType.emailAddress
            : TextInputType.text,
        textAlign: TextAlign.end,
        style: const TextStyle(fontSize: 14),
        onChanged: (_) => setState(() => _error = null),
        decoration: InputDecoration(
            border: InputBorder.none,
            hintText: label,
            filled: false,
            isDense: true));
    return ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 24),
        children: [
          Material(
              color: dark ? const Color(0xff373045) : const Color(0xffeae5f4),
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                  onTap: ready ? widget.pick : null,
                  child: Padding(
                      padding: const EdgeInsets.all(21),
                      child: Row(children: [
                        SizedBox.square(
                            dimension: 68,
                            child: FittedBox(child: widget.avatar)),
                        const SizedBox(width: 16),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(auth.username ?? '已登录',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 5),
                              Text(widget.filename ?? '已登录',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13, color: muted))
                            ])),
                        const Icon(CupertinoIcons.pencil,
                            size: 21, semanticLabel: '更换头像')
                      ])))),
          title('个人资料'),
          card([
            line('用户名', field('用户名', _name)),
            Divider(
                height: .5,
                thickness: .5,
                indent: 16,
                color: c.onSurface.withValues(alpha: .07)),
            InkWell(
                onTap: ready ? widget.pick : null,
                child: line(
                    '头像',
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Flexible(
                          child: Text(widget.filename ?? '选择本地图片',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, color: muted))),
                      const SizedBox(width: 6),
                      Icon(CupertinoIcons.chevron_right, size: 12, color: muted)
                    ])))
          ]),
          title('登录邮箱'),
          card([
            line(
                '邮箱',
                Row(children: [
                  Expanded(
                      child: _editingEmail
                          ? field('新邮箱', _email)
                          : Text(_email.text.isEmpty ? '未设置' : _email.text,
                              maxLines: 1,
                              textAlign: TextAlign.end,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, color: muted))),
                  if (_canEdit)
                    TextButton(
                        onPressed: ready
                            ? () => setState(() {
                                  _editingEmail = !_editingEmail;
                                  if (!_editingEmail) _email.text = auth.email!;
                                  _error = null;
                                })
                            : null,
                        child: Text(_editingEmail ? '取消' : '换绑',
                            style: const TextStyle(color: desktopAccent)))
                ]))
          ]),
          if (_error != null || widget.error != null)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error ?? widget.error!,
                    style: TextStyle(color: c.error))),
          const SizedBox(height: 26),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: desktopAccent,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: desktopAccent.withValues(alpha: .86),
                  disabledForegroundColor: Colors.white,
                  minimumSize: const Size(0, 50),
                  visualDensity: VisualDensity.standard,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15))),
              onPressed: ready && (_identityChanged || widget.bytes != null)
                  ? _save
                  : null,
              child: Text(_saving ? '正在保存' : '保存资料',
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 15)))
        ]);
  }
}
