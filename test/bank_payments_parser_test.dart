import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgp_admin/bank_payments_parser.dart';

void main() {
  test('swedish amounts', () {
    expect(parseSwedishAmount('200 000,00'), 20000000);
    expect(parseSwedishAmount('3 734,91'), 373491);
    expect(parseSwedishAmount('16,00'), 1600);
    expect(parseSwedishAmount('1 042,5'), 104250);
    expect(parseSwedishAmount('-57,18'), -5718);
    expect(parseSwedishAmount('abc'), isNull);
    expect(formatOre(11101100), '111 011,00');
  });

  final path = Platform.environment['BANK_FILE'];
  test('real bank file', () {
    final r = parseBankPayments(decodeBankFile(File(path!).readAsBytesSync()));
    expect(r.errors, isEmpty);
    expect(r.payments.length, 77);
    expect(r.payments.map((p) => p.id).toSet().length, 77);
    final total = r.payments.fold<int>(0, (s, p) => s + p.amountOre);
    // ignore: avoid_print
    print('rows=${r.payments.length} total=${formatOre(total)} salary=${r.payments.where((p) => p.isSalary).length}');
    // ignore: avoid_print
    print(r.payments[33].toFirestore()..['id'] = r.payments[33].id);
    expect(r.payments.any((p) => p.category == 'Löner'), isTrue);
    expect(r.payments.any((p) => p.recipient == 'Huvudkontor Kungsträdgården Handels'), isTrue);
  }, skip: path == null);
}
