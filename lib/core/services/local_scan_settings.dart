class LocalScanSettings {
  static const durations = {0: '关闭', 15: '15 秒', 30: '30 秒', 60: '60 秒'};
  static const sizes = {0: '关闭', 100: '100 KB', 500: '500 KB', 1024: '1 MB'};
  static const defaults = [
    '铃声',
    'ringtone',
    '录音',
    'recordings',
    'voicemail',
    'notification',
    'alarm',
    'cache'
  ];

  LocalScanSettings(
      {this.seconds = 30,
      this.kilobytes = 100,
      this.skipHidden = true,
      Iterable<String> keywords = defaults})
      : keywords = _normalize(keywords);

  static List<String> _normalize(Iterable<String> words) {
    final seen = <String>{};
    return List.unmodifiable(words
        .map((word) => word.trim())
        .where((word) => word.isNotEmpty && seen.add(word.toLowerCase())));
  }

  final int seconds, kilobytes;
  final bool skipHidden;
  final List<String> keywords;
  late final _lower = keywords.map((word) => word.toLowerCase()).toList();

  LocalScanSettings copyWith(
          {int? seconds,
          int? kilobytes,
          bool? skipHidden,
          Iterable<String>? keywords}) =>
      LocalScanSettings(
          seconds: seconds ?? this.seconds,
          kilobytes: kilobytes ?? this.kilobytes,
          skipHidden: skipHidden ?? this.skipHidden,
          keywords: keywords ?? this.keywords);

  Map<String, dynamic> toJson() => {
        'seconds': seconds,
        'kilobytes': kilobytes,
        'skipHidden': skipHidden,
        'keywords': keywords
      };
  factory LocalScanSettings.fromJson(Map json) => LocalScanSettings(
        seconds:
            durations.containsKey(json['seconds']) && json['seconds'] is int
                ? json['seconds']
                : 30,
        kilobytes:
            sizes.containsKey(json['kilobytes']) && json['kilobytes'] is int
                ? json['kilobytes']
                : 100,
        skipHidden: json['skipHidden'] != false,
        keywords: json['keywords'] is List
            ? (json['keywords'] as List).whereType<String>()
            : defaults,
      );

  bool accepts(Map<String, dynamic> track) => exclusionReason(track) == null;

  String? exclusionReason(Map<String, dynamic> track) {
    final duration = track['durationMs'], size = track['sizeBytes'];
    if (duration is num && duration < seconds * 1000) return '时长过短';
    if (size is num && size < kilobytes * 1024) return '文件过小';
    // MediaStore content URIs carry only an ID. Fall back to title when
    // the device provider supplies neither a path nor a display name.
    final parts = [
      for (final key in [
        'path',
        'filePath',
        'relativePath',
        'displayName',
        'fileName'
      ])
        if (track[key] is String && track[key].isNotEmpty) track[key] as String
    ];
    if (parts.isEmpty ||
        (parts.length == 1 && parts.first == track['relativePath'])) {
      parts.add(track['title']?.toString() ?? '');
    }
    final path = parts.join('/').replaceAll('\\', '/').toLowerCase();
    if (skipHidden &&
        (track['isHidden'] == true ||
            track['hidden'] == true ||
            path.split('/').any((part) =>
                part.startsWith('.') && part != '.' && part != '..'))) {
      return '隐藏文件';
    }
    return _lower.any(path.contains) ? '命中关键词' : null;
  }
}
