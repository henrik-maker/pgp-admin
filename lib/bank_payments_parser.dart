// Parser for the bank's "Sök utbetalning" text export (Danske Bank format).
//
// The file is semicolon separated, Windows-1252 encoded, with Swedish
// amounts ("200 000,00") and a trailing semicolon on every line.
//
// Columns: Datum;Avsändarkonto;Avsändare;Kontoform;Mottagare;Mottagarkonto;
// Motvärde enligt fil;Valuta;Belopp;Egen referens;Referens;Via;Registrerad av;
// Betalningskategori;Antal uppdrag;

import 'dart:typed_data';

class SupplierPayment {
  final String id;
  final String date; // yyyy-MM-dd
  final String senderAccount;
  final String sender;
  final String recipient;
  final String recipientAccount;
  final int amountOre;
  final String currency;
  final String ownRef;
  final String reference;
  final String via;
  final String registeredBy;
  final String category;

  SupplierPayment({
    required this.id,
    required this.date,
    required this.senderAccount,
    required this.sender,
    required this.recipient,
    required this.recipientAccount,
    required this.amountOre,
    required this.currency,
    required this.ownRef,
    required this.reference,
    required this.via,
    required this.registeredBy,
    required this.category,
  });

  bool get isSalary => category.toLowerCase().startsWith('lön');

  Map<String, dynamic> toFirestore() => {
        'date': date,
        'senderAccount': senderAccount,
        'sender': sender,
        'recipient': recipient,
        'recipientLower': recipient.toLowerCase(),
        'recipientAccount': recipientAccount,
        'amountOre': amountOre,
        'currency': currency,
        'ownRef': ownRef,
        'reference': reference,
        'via': via,
        'registeredBy': registeredBy,
        'category': category,
      };
}

class ParseResult {
  final List<SupplierPayment> payments;
  final List<String> errors;
  ParseResult(this.payments, this.errors);
}

// Windows-1252 differs from Latin-1 only in 0x80–0x9F.
const Map<int, int> _cp1252 = {
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
  0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
  0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019,
  0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
  0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153,
  0x9E: 0x017E, 0x9F: 0x0178,
};

/// Decodes the file. Uses UTF-8 if the bytes are valid UTF-8 (in case the
/// bank changes format), otherwise Windows-1252.
String decodeBankFile(Uint8List bytes) {
  var start = 0;
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) start = 3;
  final body = bytes.sublist(start);
  if (_isValidUtf8(body)) {
    return String.fromCharCodes(_utf8Runes(body));
  }
  return String.fromCharCodes(body.map((b) => _cp1252[b] ?? b));
}

bool _isValidUtf8(Uint8List b) {
  var i = 0;
  while (i < b.length) {
    final c = b[i];
    int n;
    if (c < 0x80) {
      n = 0;
    } else if (c & 0xE0 == 0xC0) {
      n = 1;
    } else if (c & 0xF0 == 0xE0) {
      n = 2;
    } else if (c & 0xF8 == 0xF0) {
      n = 3;
    } else {
      return false;
    }
    if (i + n >= b.length && n > 0) return false;
    for (var k = 1; k <= n; k++) {
      if (b[i + k] & 0xC0 != 0x80) return false;
    }
    i += n + 1;
  }
  return true;
}

Iterable<int> _utf8Runes(Uint8List b) sync* {
  var i = 0;
  while (i < b.length) {
    final c = b[i];
    if (c < 0x80) {
      yield c;
      i += 1;
    } else if (c & 0xE0 == 0xC0) {
      yield ((c & 0x1F) << 6) | (b[i + 1] & 0x3F);
      i += 2;
    } else if (c & 0xF0 == 0xE0) {
      yield ((c & 0x0F) << 12) | ((b[i + 1] & 0x3F) << 6) | (b[i + 2] & 0x3F);
      i += 3;
    } else {
      yield ((c & 0x07) << 18) | ((b[i + 1] & 0x3F) << 12) | ((b[i + 2] & 0x3F) << 6) | (b[i + 3] & 0x3F);
      i += 4;
    }
  }
}

/// "200 000,00" / "3 734,91" / "-1 042,50" -> öre. Handles normal and
/// non-breaking spaces as thousands separators.
int? parseSwedishAmount(String s) {
  var t = s.replaceAll(RegExp(r'[\s  ]'), '');
  if (t.isEmpty) return null;
  final negative = t.startsWith('-');
  if (negative) t = t.substring(1);
  final m = RegExp(r'^(\d+)(?:,(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final kr = int.parse(m.group(1)!);
  final oreStr = (m.group(2) ?? '0').padRight(2, '0');
  final ore = kr * 100 + int.parse(oreStr);
  return negative ? -ore : ore;
}

String _idPart(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '');

ParseResult parseBankPayments(String text) {
  final lines = text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
  final payments = <SupplierPayment>[];
  final errors = <String>[];
  if (lines.isEmpty) return ParseResult(payments, ['Filen är tom.']);

  final header = lines.first.split(';').map((h) => h.trim().toLowerCase()).toList();
  int col(String name) => header.indexOf(name.toLowerCase());
  final iDate = col('Datum');
  final iSenderAcc = col('Avsändarkonto');
  final iSender = col('Avsändare');
  final iRecipient = col('Mottagare');
  final iRecipientAcc = col('Mottagarkonto');
  final iCurrency = col('Valuta');
  final iAmount = col('Belopp');
  final iOwnRef = col('Egen referens');
  final iRef = col('Referens');
  final iVia = col('Via');
  final iRegBy = col('Registrerad av');
  final iCategory = col('Betalningskategori');

  if (iDate < 0 || iRecipient < 0 || iAmount < 0) {
    return ParseResult(payments, [
      'Hittar inte kolumnerna Datum, Mottagare och Belopp i första raden. Är det rätt fil (textformatet från "Sök utbetalning")?'
    ]);
  }

  final seenIds = <String, int>{};
  for (var n = 1; n < lines.length; n++) {
    final f = lines[n].split(';');
    String at(int i) => (i >= 0 && i < f.length) ? f[i].trim() : '';

    final date = at(iDate);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      errors.add('Rad ${n + 1}: ogiltigt datum "$date"');
      continue;
    }
    final amount = parseSwedishAmount(at(iAmount));
    if (amount == null) {
      errors.add('Rad ${n + 1}: ogiltigt belopp "${at(iAmount)}"');
      continue;
    }

    final recipientAcc = at(iRecipientAcc);
    final ownRef = at(iOwnRef);
    final ref = at(iRef);
    // Readable, deterministic id so a re-upload of an overlapping period
    // overwrites instead of duplicating.
    var id = [date, _idPart(recipientAcc), '$amount', _idPart(ownRef), _idPart(ref)].join('_');
    final dup = seenIds[id] ?? 0;
    seenIds[id] = dup + 1;
    if (dup > 0) id = '${id}_${dup + 1}';

    payments.add(SupplierPayment(
      id: id,
      date: date,
      senderAccount: at(iSenderAcc),
      sender: at(iSender),
      recipient: at(iRecipient).replaceAll(RegExp(r'\s{2,}'), ' '),
      recipientAccount: recipientAcc,
      amountOre: amount,
      currency: at(iCurrency).isEmpty ? 'SEK' : at(iCurrency),
      ownRef: ownRef,
      reference: ref,
      via: at(iVia),
      registeredBy: at(iRegBy),
      category: at(iCategory),
    ));
  }
  return ParseResult(payments, errors);
}

/// 11101100 -> "111 011,00"
String formatOre(int ore) {
  final neg = ore < 0;
  final abs = ore.abs();
  final kr = (abs ~/ 100).toString();
  final buf = StringBuffer();
  for (var i = 0; i < kr.length; i++) {
    if (i > 0 && (kr.length - i) % 3 == 0) buf.write(' ');
    buf.write(kr[i]);
  }
  return '${neg ? '-' : ''}$buf,${(abs % 100).toString().padLeft(2, '0')}';
}
