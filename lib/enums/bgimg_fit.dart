enum BgimgFitEnum {
  cover('cover'),
  contain('contain'),
  stretch('stretch');

  const BgimgFitEnum(this.code);

  final String code;

  static BgimgFitEnum fromCode(String code) {
    return BgimgFitEnum.values
        .firstWhere((e) => e.code == code, orElse: () => BgimgFitEnum.cover);
  }
}
