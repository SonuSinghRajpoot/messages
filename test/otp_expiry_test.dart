import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/engine.dart';

Conversation conv({String? otp, int? valid, required DateTime at}) => Conversation({
      'threadId': 1, 'date': at.millisecondsSinceEpoch, 'category': 'OTP', 'otpDisplay': otp, 'otpValidMin': valid,
    });

void main() {
  final t = DateTime(2026, 12, 14, 10);
  test('uses the validity the OTP states', () {
    expect(conv(otp: '521 598', valid: 2, at: t).otpExpiresAt, t.add(const Duration(minutes: 2)));
  });
  test('defaults to 10 minutes and caps at 30', () {
    expect(conv(otp: '521 598', at: t).otpExpiresAt, t.add(const Duration(minutes: 10)));
    expect(conv(otp: '521 598', valid: 180, at: t).otpExpiresAt, t.add(const Duration(minutes: 30)));
  });
  test('no OTP, no expiry', () => expect(conv(at: t).otpExpiresAt, isNull));
}
