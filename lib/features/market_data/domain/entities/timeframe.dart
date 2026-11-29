enum Timeframe {
  m1('1m', '1m', 60),
  m5('5m', '5m', 300),
  m15('15m', '15m', 900),
  h1('1H', '1h', 3600),
  h4('4H', '4h', 14400),
  d1('1D', '1d', 86400),
  w1('1W', '1w', 604800);

  const Timeframe(this.label, this.binanceCode, this.seconds);
  final String label;
  final String binanceCode;
  final int seconds;

  static Timeframe fromLabel(String label) => values.firstWhere(
        (e) => e.label == label || e.binanceCode == label,
        orElse: () => Timeframe.h1,
      );
}
