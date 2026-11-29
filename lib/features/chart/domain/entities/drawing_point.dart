import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

@immutable
class DrawingPoint extends Equatable {
  final int timeSec;
  final double price;

  const DrawingPoint(this.timeSec, this.price);

  @override
  List<Object?> get props => [timeSec, price];
}
