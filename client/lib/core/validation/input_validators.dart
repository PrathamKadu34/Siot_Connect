/// Client-side input validation for fast feedback.
/// The server applies the same (and additional authoritative) validation.
abstract final class InputValidators {
  static final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your institutional email';
    if (!_email.hasMatch(v) || v.length > 254) return 'Enter a valid email address';
    return null;
  }

  static String? password(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Enter your password';
    if (v.length < 12) return 'Password must be at least 12 characters';
    if (!RegExp(r'[a-z]').hasMatch(v) ||
        !RegExp(r'[A-Z]').hasMatch(v) ||
        !RegExp(r'\d').hasMatch(v) ||
        !RegExp(r'[^A-Za-z0-9]').hasMatch(v)) {
      return 'Include upper, lower, digit and symbol';
    }
    return null;
  }

  static String? loginPassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Enter your password';
    return null;
  }

  static String? required(String? value, String label, {int min = 2, int max = 200}) {
    final v = value?.trim() ?? '';
    if (v.length < min) return '$label is required ($min–$max characters)';
    if (v.length > max) return '$label must be at most $max characters';
    return null;
  }
}
