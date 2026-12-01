class AppAd {
  final String title;
  final String description;
  final String imageUrl;
  final String redirectUrl;
  final int skipSeconds;
  final bool enabled;

  const AppAd({
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.redirectUrl,
    this.skipSeconds = 5,
    required this.enabled,
  });

  factory AppAd.fromMap(Map<dynamic, dynamic> map) {
    return AppAd(
      title: (map['title'] ?? '').toString().trim(),
      description: (map['description'] ?? '').toString().trim(),
      imageUrl: (map['imageUrl'] ?? '').toString().trim(),
      redirectUrl: (map['redirectUrl'] ?? '').toString().trim(),
      skipSeconds: _toSkip(map['skipSeconds']),
      enabled: map['enabled'] == true,
    );
  }

  static int _toSkip(dynamic v) {
    final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 5;
    return n.clamp(0, 60);
  }

  bool get isValid => enabled && (title.isNotEmpty || imageUrl.isNotEmpty);
}