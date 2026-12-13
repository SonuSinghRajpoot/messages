import 'package:flutter_test/flutter_test.dart';
import 'package:mysms/widgets/link_text.dart';

void main() {
  List<(String, LinkKind)> f(String s) => [for (final m in Linkifier.find(s)) (m.text, m.kind)];

  test('links, with and without a scheme', () {
    expect(f('Track https://klr.bz/BLUDRT/abc. Thanks'), [('https://klr.bz/BLUDRT/abc', LinkKind.url)]);
    expect(f('Details on Airtel Thanks App i.airtel.in/RMCAAlert'), [('i.airtel.in/RMCAAlert', LinkKind.url)]);
    expect(f('Visit www.hdfcbank.com, or call us'), [('www.hdfcbank.com', LinkKind.url)]);
  });

  test('amounts and balances are not links', () {
    expect(f('Rs.1,250.00 debited. Avl.Bal Rs.23,410.55'), isEmpty);
    expect(f('Cashback of Rs.0.35.to your wallet, Rs 0.net'), isEmpty);
  });

  test('phone numbers, not OTPs, UTRs or card numbers', () {
    expect(f('Call 9876543210 or +91 98765 43210'), [
      ('9876543210', LinkKind.phone),
      ('+91 98765 43210', LinkKind.phone),
    ]);
    expect(f('Toll free 1800-266-4332'), [('1800-266-4332', LinkKind.phone)]);
    expect(f('OTP 482913. UPI Ref 634512789012. Card XX1234'), isEmpty);
  });

  test('UPI IDs versus email addresses', () {
    expect(f('to VPA swiggy@icici on 08-12'), [('swiggy@icici', LinkKind.upi)]);
    expect(f('Write to care@hdfcbank.com today'), [('care@hdfcbank.com', LinkKind.email)]);
  });
}
