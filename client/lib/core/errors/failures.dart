/// Typed failures returned by repositories; UI renders user-safe messages.
abstract class Failure {
  const Failure(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => 'Failure($code): $message';
}

class ValidationFailure extends Failure {
  const ValidationFailure(super.message, {super.code = 'VALIDATION_ERROR'});
}

class AuthFailure extends Failure {
  const AuthFailure(super.message, {super.code = 'AUTHENTICATION_ERROR'});
}

class PermissionFailure extends Failure {
  const PermissionFailure(super.message, {super.code = 'FORBIDDEN'});
}

class ServerFailure extends Failure {
  const ServerFailure(super.message, {super.code, this.statusCode});

  final int? statusCode;
}

class OfflineFailure extends Failure {
  const OfflineFailure([super.message = 'You are offline. Reconnect to continue.', super.code = 'OFFLINE']);
}

class CacheFailure extends Failure {
  const CacheFailure(super.message, {super.code = 'CACHE_ERROR'});
}
