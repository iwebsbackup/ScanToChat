class AppAd {
  final String title;
  final String description;
  final String imageUrl;
  final String redirectUrl;
  final bool enabled;

  const AppAd({
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.redirectUrl,
    required this.enabled,
  });

  factory AppAd.fromMap(Map<dynamic, dynamic> map) {
    return AppAd(
      title: (map['title'] ?? '').toString().trim(),
      description: (map['description'] ?? '').toString().trim(),
      imageUrl: (map['imageUrl'] ?? '').toString().trim(),
      redirectUrl: (map['redirectUrl'] ?? '').toString().trim(),
      enabled: map['enabled'] == true,
    );
  }

  bool get isValid => enabled && (title.isNotEmpty || imageUrl.isNotEmpty);
}
