import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

@immutable
class VirtualPortfolio extends Equatable {
  final double cashBalance;
  final double initialBalance;
  final DateTime updatedAt;

  const VirtualPortfolio({
    required this.cashBalance,
    this.initialBalance = 10000.00,
    required this.updatedAt,
  });

  @override
  List<Object?> get props => [cashBalance, initialBalance, updatedAt];
}
