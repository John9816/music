import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/player/player_controller.dart';
import '../../core/services/sleep_timer.dart';
import '../../widgets/glass.dart' show GlassSheetSurface;

Future<void> showReferenceSleepTimer(BuildContext context) async {
  final timer = context.read<SleepTimer>();
  final player = context.read<PlayerController>();
  final value = await showModalBottomSheet<int>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => _TimerSheet(timer: timer),
  );
  if (!context.mounted || value == null) return;
  if (value == -2) {
    timer.stop();
    return;
  }
  if (value == -1) {
    await timer.startAtTrackEnd(configure: player.setStopAtTrackEnd);
    return;
  }
  final minutes = value == 0
      ? await showDialog<int>(
          context: context, builder: (_) => const _CustomSleepTime())
      : value;
  if (minutes != null && context.mounted) {
    timer.start(Duration(minutes: minutes), onTimeout: player.pause);
  }
}

class _TimerSheet extends StatefulWidget {
  const _TimerSheet({required this.timer});
  final SleepTimer timer;

  @override
  State<_TimerSheet> createState() => _TimerSheetState();
}

class _TimerSheetState extends State<_TimerSheet> {
  int minutes = 30;
  late bool trackEnd = widget.timer.atTrackEnd;

  @override
  Widget build(BuildContext context) {
    final timer = widget.timer;
    const muted = TextStyle(color: Colors.white54, fontSize: 13);
    const label = TextStyle(
        color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600);
    return SafeArea(
        top: false,
        minimum: const EdgeInsets.all(14),
        child: GlassSheetSurface(
          radius: BorderRadius.circular(28),
          tint: const Color(0xff27272b),
          brightness: Brightness.dark,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('定时关闭',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.bold)),
                          SizedBox(height: 3),
                          Text('设置自动暂停播放的时间', style: muted),
                        ])),
                    IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.cancel, color: Colors.white60)),
                  ]),
                  const SizedBox(height: 16),
                  ListenableBuilder(
                      listenable: timer,
                      builder: (_, child) => Row(children: [
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(timer.isActive ? '已开启' : '未开启',
                                      style: label),
                                  Text(
                                      timer.isActive
                                          ? timer.displayText
                                          : '点击开关开启定时',
                                      style: muted),
                                ])),
                            Switch.adaptive(
                                value: timer.isActive,
                                onChanged: (enabled) => Navigator.pop(context,
                                    enabled ? (trackEnd ? -1 : minutes) : -2)),
                          ])),
                  const SizedBox(height: 18),
                  DecoratedBox(
                      decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        for (final end in [false, true])
                          Expanded(
                              child: TextButton(
                                  style: TextButton.styleFrom(
                                      backgroundColor: end == trackEnd
                                          ? Colors.white12
                                          : Colors.transparent,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12))),
                                  onPressed: () =>
                                      setState(() => trackEnd = end),
                                  child: Text(end ? '按歌曲数' : '按时间'))),
                      ])),
                  const SizedBox(height: 16),
                  if (!trackEnd) ...[
                    Row(children: [
                      const Expanded(child: Text('倒计时', style: label)),
                      PopupMenuButton<int>(
                        tooltip: '选择时长',
                        onSelected: (value) => Navigator.pop(context, value),
                        itemBuilder: (_) => [
                          for (final preset in [5, 15, 30, 45, 60])
                            PopupMenuItem(
                                value: preset, child: Text('$preset 分钟后暂停')),
                          const PopupMenuItem(
                              value: -1, child: Text('本曲结束后暂停')),
                          const PopupMenuItem(value: 0, child: Text('自定义')),
                        ],
                        child: Row(children: [
                          Text('$minutes 分钟',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 20)),
                          const Icon(Icons.expand_more, color: Colors.white54)
                        ]),
                      )
                    ]),
                    Slider(
                        min: 1,
                        max: 240,
                        value: minutes.toDouble(),
                        activeColor: Colors.white,
                        inactiveColor: Colors.white24,
                        onChanged: (value) =>
                            setState(() => minutes = value.round())),
                    const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('1 分钟', style: muted),
                          Text('4 小时', style: muted)
                        ]),
                  ],
                  const SizedBox(height: 16),
                  Material(
                      color: Colors.white10,
                      borderRadius: BorderRadius.circular(16),
                      child: SwitchListTile.adaptive(
                          title: const Text('播完当前歌曲再暂停', style: label),
                          value: trackEnd,
                          onChanged: (value) =>
                              setState(() => trackEnd = value))),
                  const SizedBox(height: 12),
                  Text(trackEnd ? '本曲结束后暂停' : '倒计时结束后自动暂停播放', style: muted),
                  const SizedBox(height: 16),
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: Colors.white12,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48)),
                      onPressed: () =>
                          Navigator.pop(context, trackEnd ? -1 : minutes),
                      child:
                          Text(timer.isActive ? '更新定时' : '开启定时', style: label)),
                ]),
          ),
        ));
  }
}

class _CustomSleepTime extends StatefulWidget {
  const _CustomSleepTime();
  @override
  State<_CustomSleepTime> createState() => _CustomSleepTimeState();
}

class _CustomSleepTimeState extends State<_CustomSleepTime> {
  final _input = TextEditingController(text: '20');
  String? _error;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    final minutes = int.tryParse(_input.text.trim());
    if (minutes == null || minutes < 1 || minutes > 1440) {
      setState(() => _error = '请输入 1–1440 分钟');
      return;
    }
    Navigator.pop(context, minutes);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('自定义睡眠时间'),
          content: TextField(
              controller: _input,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: '分钟', errorText: _error),
              onSubmitted: (_) => _submit()),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消')),
            FilledButton(onPressed: _submit, child: const Text('开始计时'))
          ]);
}
