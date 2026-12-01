// ─── Leverantörsbetalningar ──────────────────────────────────
// Upload of the bank's "Sök utbetalning" text export into
// Firestore (lpsintranet) collection `supplierPayments`, plus search.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'bank_payments_parser.dart';

FirebaseFirestore get _lpsDb => FirebaseFirestore.instanceFor(
      app: Firebase.app('paygopay'),
      databaseId: 'lpsintranet',
    );

const _kCollection = 'supplierPayments';
const _blue = Color(0xFF185FA5);
const _grey = Color(0xFF888888);
const _border = Color(0xFFE8E8E8);

class SupplierPaymentsScreen extends StatefulWidget {
  const SupplierPaymentsScreen({super.key});
  @override
  State<SupplierPaymentsScreen> createState() => _SupplierPaymentsScreenState();
}

class _SupplierPaymentsScreenState extends State<SupplierPaymentsScreen> {
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs = [];
  bool _loading = true;
  bool _importing = false;
  String? _error;
  String _search = '';
  bool _showSalary = false;
  DateTime? _from;
  DateTime? _to;

  CollectionReference<Map<String, dynamic>> get _col => _lpsDb.collection(_kCollection);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final snap = await _col.orderBy('date', descending: true).limit(5000).get();
      setState(() { _docs = snap.docs; _loading = false; });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  // ── Import ─────────────────────────────────────────────────
  Future<void> _pickAndImport() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['txt', 'csv']);
    if (files.isEmpty) return;
    final file = files.first;
    final bytes = await file.readAsBytes();
    final result = parseBankPayments(decodeBankFile(bytes));
    if (!mounted) return;

    if (result.payments.isEmpty) {
      _showMessage('Inga betalningar hittades', result.errors.join('\n'));
      return;
    }

    final existingIds = _docs.map((d) => d.id).toSet();
    final include = await showDialog<_ImportChoice>(
      context: context,
      builder: (_) => _ImportDialog(fileName: file.name, result: result, existingIds: existingIds),
    );
    if (include == null) return;

    final toWrite = result.payments.where((p) => include.salary || !p.isSalary).toList();
    setState(() => _importing = true);
    try {
      final user = FirebaseAuth.instance.currentUser?.email ?? '';
      for (var i = 0; i < toWrite.length; i += 400) {
        final batch = _lpsDb.batch();
        for (final p in toWrite.skip(i).take(400)) {
          batch.set(_col.doc(p.id), {
            ...p.toFirestore(),
            'sourceFile': file.name,
            'importedBy': user,
            'importedAt': FieldValue.serverTimestamp(),
          });
        }
        await batch.commit();
      }
      final added = toWrite.where((p) => !existingIds.contains(p.id)).length;
      await _load();
      _showMessage('Import klar', '${toWrite.length} rader sparade, varav $added nya.');
    } catch (e) {
      _showMessage('Importen misslyckades', e.toString());
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _showMessage(String title, String body) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        content: SingleChildScrollView(child: Text(body, style: const TextStyle(fontSize: 13))),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  // ── Filtering ──────────────────────────────────────────────
  List<Map<String, dynamic>> get _filtered {
    final q = _search.trim().toLowerCase();
    final qDigits = q.replaceAll(RegExp(r'[\s ]'), '');
    final qAmount = parseSwedishAmount(q.replaceAll('.', ','));
    final from = _from == null ? null : _iso(_from!);
    final to = _to == null ? null : _iso(_to!);

    return _docs.map((d) => d.data()).where((d) {
      final cat = (d['category'] ?? '').toString().toLowerCase();
      if (!_showSalary && cat.startsWith('lön')) return false;
      final date = (d['date'] ?? '').toString();
      if (from != null && date.compareTo(from) < 0) return false;
      if (to != null && date.compareTo(to) > 0) return false;
      if (q.isEmpty) return true;
      if (qAmount != null && d['amountOre'] == qAmount) return true;
      bool has(String key) => (d[key] ?? '').toString().toLowerCase().replaceAll(' ', '').contains(qDigits);
      return (d['recipientLower'] ?? '').toString().contains(q) ||
          has('reference') || has('ownRef') || has('recipientAccount');
    }).toList();
  }

  String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate(bool isFrom) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: (isFrom ? _from : _to) ?? DateTime.now(),
      firstDate: DateTime(2015),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => isFrom ? _from = picked : _to = picked);
  }

  // ── UI ─────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    final total = rows.fold<int>(0, (s, d) => s + ((d['amountOre'] ?? 0) as num).toInt());

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
        color: Colors.white,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Leverantörsbetalningar', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text('${_docs.length} betalningar inlästa från banken', style: const TextStyle(fontSize: 13, color: _grey)),
            ])),
            FilledButton.icon(
              onPressed: _importing ? null : _pickAndImport,
              icon: _importing
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.upload_file, size: 16),
              label: const Text('Ladda upp bankfil', style: TextStyle(fontSize: 13)),
              style: FilledButton.styleFrom(backgroundColor: _blue, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14)),
            ),
          ]),
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 340,
              child: TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: InputDecoration(
                  hintText: 'Sök mottagare, OCR/referens, belopp, konto...',
                  prefixIcon: const Icon(Icons.search, size: 18, color: _grey),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  filled: true,
                  fillColor: const Color(0xFFF5F5F5),
                ),
              ),
            ),
            _dateChip('Från', _from, () => _pickDate(true), () => setState(() => _from = null)),
            _dateChip('Till', _to, () => _pickDate(false), () => setState(() => _to = null)),
            FilterChip(
              label: const Text('Visa löner', style: TextStyle(fontSize: 12)),
              selected: _showSalary,
              onSelected: (v) => setState(() => _showSalary = v),
            ),
          ]),
        ]),
      ),
      const Divider(height: 1, color: _border),
      Expanded(
        child: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(32), child: Text('Fel: $_error', style: const TextStyle(color: Color(0xFFA32D2D), fontSize: 13))))
            : _loading
                ? const Center(child: CircularProgressIndicator())
                : _docs.isEmpty
                    ? const Center(child: Text('Inga betalningar ännu. Ladda upp textfilen från "Sök utbetalning" i banken.', style: TextStyle(color: _grey)))
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(32),
                        child: Container(
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
                          child: Column(children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                              decoration: const BoxDecoration(color: Color(0xFFF8F8F8), borderRadius: BorderRadius.only(topLeft: Radius.circular(12), topRight: Radius.circular(12))),
                              child: Row(children: [
                                _th('Datum', flex: 2),
                                _th('Mottagare', flex: 4),
                                _th('Konto', flex: 2),
                                _th('OCR / referens', flex: 3),
                                _th('Egen ref', flex: 1),
                                _th('Belopp', flex: 2, right: true),
                              ]),
                            ),
                            const Divider(height: 1, color: _border),
                            if (rows.isEmpty)
                              const Padding(padding: EdgeInsets.all(24), child: Text('Inga träffar.', style: TextStyle(fontSize: 13, color: _grey))),
                            ...rows.asMap().entries.map((e) => Column(children: [
                                  _row(e.value),
                                  if (e.key != rows.length - 1) const Divider(height: 1, color: _border),
                                ])),
                            const Divider(height: 1, color: _border),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                              child: Row(children: [
                                Expanded(child: Text('${rows.length} betalningar', style: const TextStyle(fontSize: 13, color: _grey))),
                                Text('Summa ${formatOre(total)} kr', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              ]),
                            ),
                          ]),
                        ),
                      ),
      ),
    ]);
  }

  Widget _dateChip(String label, DateTime? value, VoidCallback onTap, VoidCallback onClear) => InputChip(
        label: Text(value == null ? label : '$label ${_iso(value)}', style: const TextStyle(fontSize: 12)),
        avatar: const Icon(Icons.calendar_today, size: 14),
        onPressed: onTap,
        onDeleted: value == null ? null : onClear,
      );

  Widget _row(Map<String, dynamic> d) {
    const s = TextStyle(fontSize: 13, color: Color(0xFF555555));
    return InkWell(
      onTap: () => _showDetail(d),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(children: [
          Expanded(flex: 2, child: Text(d['date'] ?? '—', style: s)),
          Expanded(flex: 4, child: Text(d['recipient'] ?? '—', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis)),
          Expanded(flex: 2, child: Text(d['recipientAccount'] ?? '—', style: s)),
          Expanded(flex: 3, child: Text((d['reference'] ?? '').toString().isEmpty ? '—' : d['reference'], style: s, overflow: TextOverflow.ellipsis)),
          Expanded(flex: 1, child: Text((d['ownRef'] ?? '').toString().isEmpty ? '—' : d['ownRef'], style: s)),
          Expanded(flex: 2, child: Text('${formatOre(((d['amountOre'] ?? 0) as num).toInt())} ${d['currency'] ?? ''}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: _blue))),
        ]),
      ),
    );
  }

  void _showDetail(Map<String, dynamic> d) {
    final ts = d['importedAt'];
    final imported = ts is Timestamp ? ts.toDate().toString().substring(0, 16) : '—';
    Widget r(String l, dynamic v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 130, child: Text(l, style: const TextStyle(fontSize: 13, color: _grey))),
            Expanded(child: SelectableText((v ?? '').toString().isEmpty ? '—' : v.toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
          ]),
        );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(d['recipient'] ?? '—', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            r('Datum', d['date']),
            r('Belopp', '${formatOre(((d['amountOre'] ?? 0) as num).toInt())} ${d['currency'] ?? ''}'),
            r('Mottagarkonto', d['recipientAccount']),
            r('OCR / referens', d['reference']),
            r('Egen referens', d['ownRef']),
            r('Kategori', d['category']),
            r('Via', d['via']),
            r('Från konto', '${d['sender'] ?? ''} ${d['senderAccount'] ?? ''}'),
            r('Registrerad av', d['registeredBy']),
            r('Källfil', d['sourceFile']),
            r('Importerad', '$imported ${d['importedBy'] ?? ''}'),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Stäng'))],
      ),
    );
  }

  Widget _th(String label, {int flex = 1, bool right = false}) => Expanded(
        flex: flex,
        child: Text(label.toUpperCase(), textAlign: right ? TextAlign.right : TextAlign.left, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: _grey, letterSpacing: 0.4)),
      );
}

class _ImportChoice {
  final bool salary;
  _ImportChoice(this.salary);
}

class _ImportDialog extends StatefulWidget {
  final String fileName;
  final ParseResult result;
  final Set<String> existingIds;
  const _ImportDialog({required this.fileName, required this.result, required this.existingIds});
  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  bool _salary = false;

  @override
  Widget build(BuildContext context) {
    final all = widget.result.payments;
    final selected = all.where((p) => _salary || !p.isSalary).toList();
    final salaryCount = all.where((p) => p.isSalary).length;
    final newCount = selected.where((p) => !widget.existingIds.contains(p.id)).length;
    final total = selected.fold<int>(0, (s, p) => s + p.amountOre);
    final dates = all.map((p) => p.date).toList()..sort();
    const s = TextStyle(fontSize: 13);

    return AlertDialog(
      title: const Text('Importera bankfil', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.fileName, style: const TextStyle(fontSize: 12, color: _grey)),
          const SizedBox(height: 12),
          Text('Period: ${dates.first} – ${dates.last}', style: s),
          Text('${selected.length} betalningar, summa ${formatOre(total)} kr', style: s),
          Text('$newCount nya, ${selected.length - newCount} finns redan och skrivs över', style: s),
          if (salaryCount > 0) ...[
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _salary,
              onChanged: (v) => setState(() => _salary = v ?? false),
              title: Text('Ta med $salaryCount lönebetalningar', style: s),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
          if (widget.result.errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${widget.result.errors.length} rader kunde inte läsas och hoppas över:', style: const TextStyle(fontSize: 12, color: Color(0xFFA32D2D))),
            ...widget.result.errors.take(5).map((e) => Text(e, style: const TextStyle(fontSize: 12, color: Color(0xFFA32D2D)))),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Avbryt')),
        FilledButton(
          onPressed: selected.isEmpty ? null : () => Navigator.pop(context, _ImportChoice(_salary)),
          style: FilledButton.styleFrom(backgroundColor: _blue),
          child: Text('Importera ${selected.length}'),
        ),
      ],
    );
  }
}
