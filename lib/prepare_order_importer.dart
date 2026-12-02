import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

FirebaseFirestore get _lpsDb => FirebaseFirestore.instanceFor(
      app: Firebase.app('paygopay'),
      databaseId: 'lpsintranet',
    );

const _kCollection = 'prepare_order_ro';

class PrepareOrderImportButton extends StatefulWidget {
  final VoidCallback onImported;
  const PrepareOrderImportButton({super.key, required this.onImported});

  @override
  State<PrepareOrderImportButton> createState() => _PrepareOrderImportButtonState();
}

class _PrepareOrderImportButtonState extends State<PrepareOrderImportButton> {
  bool _importing = false;
  String? _result;

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv']);
    if (files.isEmpty) return;
    final file = files.first;
    final bytes = await file.readAsBytes();
    final text = utf8.decode(bytes);
    final rows = _parse(text);
    if (rows.isEmpty || !mounted) return;

    // Bekräftelsedialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Importera CSV', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        content: Text(
          '${rows.length} rader hittades i "${file.name}".\n\nAlla befintliga poster i Terminaler-köp raderas och ersätts med filens innehåll.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Avbryt')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF185FA5), foregroundColor: Colors.white),
            child: const Text('Importera'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() { _importing = true; _result = null; });
    try {
      await _deleteAll();
      await _writeAll(rows, file.name);
      if (mounted) setState(() { _result = '${rows.length} rader importerade'; });
      widget.onImported();
    } catch (e) {
      if (mounted) setState(() { _result = 'Fel: $e'; });
    } finally {
      if (mounted) setState(() { _importing = false; });
    }
  }

  List<Map<String, dynamic>> _parse(String text) {
    final lines = const LineSplitter().convert(text);
    if (lines.length < 2) return [];
    final headers = lines.first.split(',').map((h) => h.trim()).toList();
    final rows = <Map<String, dynamic>>[];
    for (final line in lines.skip(1)) {
      if (line.trim().isEmpty) continue;
      final values = line.split(',');
      final Map<String, dynamic> doc = {};
      for (int i = 0; i < headers.length; i++) {
        final val = i < values.length ? values[i].trim() : '';
        doc[headers[i]] = (val == '?' || val.isEmpty) ? null : val;
      }
      rows.add(doc);
    }
    return rows;
  }

  Future<void> _deleteAll() async {
    final col = _lpsDb.collection(_kCollection);
    QuerySnapshot snap;
    do {
      snap = await col.limit(400).get();
      if (snap.docs.isEmpty) break;
      final batch = _lpsDb.batch();
      for (final d in snap.docs) batch.delete(d.reference);
      await batch.commit();
    } while (snap.docs.length == 400);
  }

  Future<void> _writeAll(List<Map<String, dynamic>> rows, String fileName) async {
    final col = _lpsDb.collection(_kCollection);
    for (int i = 0; i < rows.length; i += 400) {
      final batch = _lpsDb.batch();
      for (final row in rows.skip(i).take(400)) {
        final storeNum = row['store_num']?.toString() ?? '';
        final ref = storeNum.isNotEmpty ? col.doc(storeNum) : col.doc();
        batch.set(ref, {
          ...row,
          'sourceFile': fileName,
          'importedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (_result != null) ...[
        Text(
          _result!,
          style: TextStyle(fontSize: 12, color: _result!.startsWith('Fel') ? Colors.red : const Color(0xFF388E3C)),
        ),
        const SizedBox(width: 12),
      ],
      ElevatedButton.icon(
        onPressed: _importing ? null : _pick,
        icon: _importing
            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.upload_file, size: 16),
        label: const Text('Importera CSV'),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF185FA5),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
    ]);
  }
}
