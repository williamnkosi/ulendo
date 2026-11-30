import 'package:flutter_test/flutter_test.dart';
import 'package:rider_app/user_data_form/profile_validation.dart';

void main() {
  test(
    'names permit international letters and reject blank or numeric input',
    () {
      for (final name in ['Jane', 'Élodie', 'O’Neil', 'Anne-Marie', '李']) {
        expect(validateProfileName(name), isNull);
      }
      for (final name in ['', '   ', '123', '---', 'Jane123', 'a' * 101]) {
        expect(validateProfileName(name), isNotNull);
      }
    },
  );

  test('phones require 7–15 digits and permit common formatting', () {
    expect(validateProfilePhone('+265 (991) 234-567'), isNull);
    expect(validateProfilePhone('0991234567'), isNull);
    for (final phone in [
      '',
      '123',
      'call me',
      'abc1234567',
      '++265991234567',
      '1' * 16,
    ]) {
      expect(validateProfilePhone(phone), isNotNull);
    }
  });
}
