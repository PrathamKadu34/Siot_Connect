import 'package:flutter_test/flutter_test.dart';
import 'package:siot_connect/core/validation/input_validators.dart';

void main() {
  test('email validator rejects empty and malformed addresses', () {
    expect(InputValidators.email(''), isNotNull);
    expect(InputValidators.email('not-an-email'), isNotNull);
    expect(InputValidators.email('student@siot.edu'), isNull);
  });

  test('password validator enforces institutional policy', () {
    expect(InputValidators.password('short'), isNotNull);
    expect(InputValidators.password('alllowercase123!'), isNotNull);
    expect(InputValidators.password('Str0ng!P@ssword2026'), isNull);
  });

  test('loginPassword only requires non-empty input', () {
    expect(InputValidators.loginPassword(''), isNotNull);
    expect(InputValidators.loginPassword('anything'), isNull);
  });
}
