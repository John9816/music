enum PlayerSkin {
  classic('经典', '大封面与柔和的专辑色背景'),
  poster('大字海报', '放大当前歌词，留下鲜明的笔触'),
  mist('雾笺', '柔雾中浮现的手写歌词'),
  light('绘光', '让歌词沿着光束缓缓流动'),
  fireworks('花火', '彩色文字与光点交织'),
  // TuneFreeNext 4.3.7 同款皮肤（内置渲染资源，逐字对齐其协议）。
  lumiere('流光', '铺满屏幕的光束与逐字歌词'),
  hanabi('花火剧场', '彩色拼贴与跃动的逐字歌词'),
  nebbia('氤氲', '雨雾玻璃上的手写歌词');

  const PlayerSkin(this.label, this.description);
  final String label, description;

  /// 是否走 TuneFreeNext 原版渲染引擎。
  bool get isTfn =>
      this == PlayerSkin.lumiere ||
      this == PlayerSkin.hanabi ||
      this == PlayerSkin.nebbia;

  static PlayerSkin fromStored(String? value) =>
      values.firstWhere((skin) => skin.name == value, orElse: () => classic);
}

/// Tfn 引擎的皮肤分类，与 [PlayerSkin] 中的原版皮肤一一对应。
enum TfnSkin { lumiere, hanabi, nebbia }

extension TfnSkinX on PlayerSkin {
  TfnSkin? get tfnSkin => switch (this) {
        PlayerSkin.lumiere => TfnSkin.lumiere,
        PlayerSkin.hanabi => TfnSkin.hanabi,
        PlayerSkin.nebbia => TfnSkin.nebbia,
        _ => null,
      };
}

/// 原版渲染引擎的帧率档位，对应对方 `player_skin_frame_rate`。
enum SkinFrameRate {
  powerSave('省电', 24, 1.0),
  balanced('均衡', 30, 1.5),
  smooth('流畅', 60, 2.0);

  const SkinFrameRate(this.label, this.maxFps, this.pixelRatioCap);
  final String label;
  final int maxFps;
  final double pixelRatioCap;

  static SkinFrameRate fromStored(String? value) =>
      values.firstWhere((v) => v.name == value, orElse: () => balanced);
}
