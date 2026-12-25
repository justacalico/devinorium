class LinkMetadata {
  final String title;

  const LinkMetadata({this.title = ''});

  factory LinkMetadata.fromJson(Map<String, dynamic> json) =>
      LinkMetadata(title: json['title'] as String? ?? '');
}
