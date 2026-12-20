import 'package:shared_preferences/shared_preferences.dart';

enum DownloadNaming {
  artistFirst('艺术家 - 歌名'),
  titleFirst('歌名 - 艺术家'),
  title('歌名');

  const DownloadNaming(this.label);
  final String label;
  String format(String artist, String song) => switch (this) {
        artistFirst => '$artist - $song',
        titleFirst => '$song - $artist',
        title => song,
      };
}

enum DownloadFlag {
  wifi('仅 Wi-Fi 下载'),
  cover('嵌入封面'),
  lyrics('嵌入歌词'),
  sidecar('保存同名 .lrc 文件');

  const DownloadFlag(this.label);
  final String label;
}

class DownloadPreferences {
  DownloadPreferences._(this._prefs);
  final SharedPreferences _prefs;
  static Future<DownloadPreferences> load() async =>
      DownloadPreferences._(await SharedPreferences.getInstance());
  bool enabled(DownloadFlag flag) =>
      _prefs.getBool('download.${flag.name}') ?? true;
  DownloadNaming get naming => DownloadNaming.values.firstWhere(
      (n) => n.name == _prefs.getString('download.naming'),
      orElse: () => DownloadNaming.artistFirst);
  Future<bool> toggle(DownloadFlag flag, bool value) =>
      _prefs.setBool('download.${flag.name}', value);
  Future<bool> rename(DownloadNaming naming) =>
      _prefs.setString('download.naming', naming.name);
}
