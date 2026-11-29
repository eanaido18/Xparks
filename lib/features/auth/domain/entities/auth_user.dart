import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

@immutable
class AuthUser extends Equatable {
  final String id;
  final String? email;
  final String? displayName;
  final bool isGuest;

  const AuthUser({
    required this.id,
    this.email,
    this.displayName,
    required this.isGuest,
  });

  static const AuthUser guest = AuthUser(id: 'guest', isGuest: true);

  @override
  List<Object?> get props => [id, email, displayName, isGuest];
}
