enum DrawingToolType {
  none('none'),
  horizontalLine('hl'),
  trendline('tl'),
  fibonacci('fib');

  const DrawingToolType(this.code);
  final String code;

  static DrawingToolType fromCode(String code) =>
      values.firstWhere((e) => e.code == code, orElse: () => DrawingToolType.none);
}
