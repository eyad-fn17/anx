enum SearchDisplayMode {
  popup('popup'),
  fullScreen('fullScreen');

  const SearchDisplayMode(this.code);

  final String code;

  static SearchDisplayMode fromCode(String code) {
    return SearchDisplayMode.values.firstWhere(
      (e) => e.code == code,
      orElse: () => SearchDisplayMode.popup,
    );
  }
}
