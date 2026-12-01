import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

FirebaseFirestore get _db => FirebaseFirestore.instanceFor(app: Firebase.app('paygopay'));

// Articles available for code generation
const List<Map<String, String>> kArticles = [
  {'id': 'PGP_STANDARD', 'label': 'PGP Standard'},
  {'id': 'PGP_PREMIUM', 'label': 'PGP Premium'},
  {'id': 'VERIFONE_STANDARD', 'label': 'Verifone Standard'},
  {'id': 'VERIFONE_PREMIUM', 'label': 'Verifone Premium'},
];

// Charset: uppercase A-Z + 2-9, no 0/O/1/I/L
const String _chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

String _generateCode() {
  final rng = Random.secure();
  String part(int n) => List.generate(n, (_) => _chars[rng.nextInt(_chars.length)]).join();
  return '${part(4)}-${part(4)}';
}

class ActivationCodesScreen extends StatefulWidget {
  const ActivationCodesScreen({super.key});
  @override
  State<ActivationCodesScreen> createState() => _ActivationCodesScreenState();
}

class _ActivationCodesScreenState extends State<ActivationCodesScreen> {
  String _selectedArticle = kArticles.first['id']!;
  int _count = 10;
  bool _isMaster = false;
  final _resellerCtrl = TextEditingController();
  bool _generating = false;
  String? _generateError;
  String _search = '';
  String _filterStatus = 'alla'; // alla | ledig | använd | master

  @override
  void dispose() {
    _resellerCtrl.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() { _generating = true; _generateError = null; });
    try {
      final batch = _db.batch();
      final reseller = _resellerCtrl.text.trim();
      if (_isMaster) {
        // En enda masterkod per körning.
        final ref = _db.collection('activationCodes').doc();
        batch.set(ref, {
          'code': _generateCode(),
          'articleId': _selectedArticle,
          'type': 'master',
          if (reseller.isNotEmpty) 'reseller': reseller,
          'status': 'ledig',
          'activationCount': 0,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        for (int i = 0; i < _count; i++) {
          final ref = _db.collection('activationCodes').doc();
          batch.set(ref, {
            'code': _generateCode(),
            'articleId': _selectedArticle,
            'type': 'single',
            'status': 'ledig',
            'createdAt': FieldValue.serverTimestamp(),
            'activatedAt': null,
            'activatedByUid': null,
          });
        }
      }
      await batch.commit();
    } catch (e) {
      if (mounted) setState(() => _generateError = e.toString());
    }
    if (mounted) setState(() => _generating = false);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Header + generate form
      Container(
        padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
        color: Colors.white,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Aktiveringskoder', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
          const SizedBox(height: 16),
          Row(children: [
            // Article picker
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                value: _selectedArticle,
                decoration: const InputDecoration(labelText: 'Artikel', contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                items: kArticles.map((a) => DropdownMenuItem(value: a['id'], child: Text(a['label']!))).toList(),
                onChanged: (v) => setState(() => _selectedArticle = v!),
              ),
            ),
            const SizedBox(width: 12),
            // Master toggle
            FilterChip(
              label: const Text('Masterkod'),
              selected: _isMaster,
              onSelected: (v) => setState(() => _isMaster = v),
              tooltip: 'Masterkod kan återanvändas av flera kunder (t.ex. Verifone)',
            ),
            const SizedBox(width: 12),
            // Count (only for single codes)
            if (!_isMaster) ...[
              SizedBox(
                width: 100,
                child: TextFormField(
                  initialValue: _count.toString(),
                  decoration: const InputDecoration(labelText: 'Antal'),
                  keyboardType: TextInputType.number,
                  onChanged: (v) => setState(() => _count = int.tryParse(v) ?? _count),
                ),
              ),
              const SizedBox(width: 12),
            ],
            // Reseller (only for master codes)
            if (_isMaster) ...[
              SizedBox(
                width: 160,
                child: TextField(
                  controller: _resellerCtrl,
                  decoration: const InputDecoration(labelText: 'Återförsäljare', hintText: 'verifone'),
                ),
              ),
              const SizedBox(width: 12),
            ],
            ElevatedButton.icon(
              onPressed: _generating ? null : _generate,
              icon: _generating
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.add, size: 16),
              label: Text(_isMaster ? 'Skapa masterkod' : 'Generera'),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF185FA5), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
            ),
            if (_generateError != null) ...[
              const SizedBox(width: 12),
              Flexible(child: Text(_generateError!, style: const TextStyle(fontSize: 12, color: Colors.red))),
            ],
            const Spacer(),
            // Search
            SizedBox(
              width: 220,
              child: TextField(
                onChanged: (v) => setState(() => _search = v.toUpperCase()),
                decoration: InputDecoration(
                  hintText: 'Sök kod...',
                  prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF888888)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  filled: true,
                  fillColor: const Color(0xFFF5F5F5),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Status filter
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'alla', label: Text('Alla')),
                ButtonSegment(value: 'ledig', label: Text('Lediga')),
                ButtonSegment(value: 'använd', label: Text('Använda')),
                ButtonSegment(value: 'master', label: Text('Master')),
              ],
              selected: {_filterStatus},
              onSelectionChanged: (s) => setState(() => _filterStatus = s.first),
              style: ButtonStyle(textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12))),
            ),
          ]),
        ]),
      ),
      const Divider(height: 1, color: Color(0xFFE8E8E8)),

      // Code list
      Expanded(
        child: StreamBuilder<QuerySnapshot>(
          stream: _db
              .collection('activationCodes')
              .orderBy('createdAt', descending: true)
              .limit(500)
              .snapshots(),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('Fel: ${snap.error}', style: const TextStyle(color: Colors.red)));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            var docs = snap.data!.docs;

            // Filter
            if (_filterStatus == 'master') {
              docs = docs.where((d) => (d.data() as Map<String, dynamic>)['type'] == 'master').toList();
            } else if (_filterStatus != 'alla') {
              docs = docs.where((d) => (d.data() as Map<String, dynamic>)['status'] == _filterStatus).toList();
            }
            if (_search.isNotEmpty) {
              docs = docs.where((d) => ((d.data() as Map<String, dynamic>)['code'] ?? '').toString().contains(_search)).toList();
            }

            if (docs.isEmpty) {
              return const Center(child: Text('Inga koder.', style: TextStyle(color: Color(0xFF888888))));
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE8E8E8))),
                child: Column(children: [
                  // Header row
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    decoration: const BoxDecoration(color: Color(0xFFF8F8F8), borderRadius: BorderRadius.only(topLeft: Radius.circular(12), topRight: Radius.circular(12))),
                    child: Row(children: [
                      _th('Kod', flex: 2),
                      _th('Artikel', flex: 3),
                      _th('Status', flex: 2),
                      _th('Skapad', flex: 3),
                      _th('Aktiverad', flex: 3),
                      const SizedBox(width: 32),
                    ]),
                  ),
                  const Divider(height: 1, color: Color(0xFFE8E8E8)),
                  ...docs.asMap().entries.map((entry) {
                    final i = entry.key;
                    final d = entry.value.data() as Map<String, dynamic>;
                    final code = d['code'] ?? '—';
                    final status = d['status'] ?? 'ledig';
                    final isMaster = d['type'] == 'master';
                    final isUsed = !isMaster && status == 'använd';
                    final reseller = (d['reseller'] ?? '').toString();
                    final activationCount = d['activationCount'];
                    final createdAt = (d['createdAt'] as Timestamp?)?.toDate();
                    final activatedAt = isMaster
                        ? (d['lastActivatedAt'] as Timestamp?)?.toDate()
                        : (d['activatedAt'] as Timestamp?)?.toDate();
                    final isLast = i == docs.length - 1;

                    return Column(children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Row(children: [
                          Expanded(flex: 2, child: Text(
                            code,
                            style: TextStyle(fontFamily: 'monospace', fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 1.5, color: isUsed ? const Color(0xFF999999) : const Color(0xFF185FA5)),
                          )),
                          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(d['articleId'] ?? '—', style: const TextStyle(fontSize: 13, color: Color(0xFF555555))),
                            if (reseller.isNotEmpty) Text(reseller, style: const TextStyle(fontSize: 11, color: Color(0xFF888888))),
                          ])),
                          Expanded(flex: 2, child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: isMaster
                                  ? const Color(0xFFE3F2FD)
                                  : (isUsed ? const Color(0xFFF5F5F5) : const Color(0xFFE8F5E9)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              isMaster ? 'master' : status,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: isMaster ? const Color(0xFF1565C0) : (isUsed ? const Color(0xFF999999) : const Color(0xFF388E3C))),
                            ),
                          )),
                          Expanded(flex: 3, child: Text(createdAt != null ? _fmt(createdAt) : '—', style: const TextStyle(fontSize: 12, color: Color(0xFF888888)))),
                          Expanded(flex: 3, child: isMaster
                              ? Text(activationCount != null ? '$activationCount aktiveringar' : '0 aktiveringar', style: const TextStyle(fontSize: 12, color: Color(0xFF888888)))
                              : Text(activatedAt != null ? _fmt(activatedAt) : '—', style: const TextStyle(fontSize: 12, color: Color(0xFF888888)))),
                          Builder(builder: (ctx) => InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: isUsed ? null : () async {
                              await Clipboard.setData(ClipboardData(text: code));
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                                  content: Text('Kod kopierad'),
                                  duration: Duration(seconds: 2),
                                  behavior: SnackBarBehavior.floating,
                                  width: 180,
                                ));
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.copy, size: 15, color: isUsed ? const Color(0xFFCCCCCC) : const Color(0xFF888888)),
                            ),
                          )),
                        ]),
                      ),
                      if (!isLast) const Divider(height: 1, color: Color(0xFFE8E8E8)),
                    ]);
                  }),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _th(String label, {int flex = 1}) => Expanded(
    flex: flex,
    child: Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Color(0xFF888888), letterSpacing: 0.4)),
  );

  String _fmt(DateTime dt) => '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}
