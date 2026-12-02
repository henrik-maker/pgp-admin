import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

FirebaseFirestore get _lpsDb => FirebaseFirestore.instanceFor(
      app: Firebase.app('paygopay'),
      databaseId: 'lpsintranet',
    );

/// Knapp + logik för att importera prepare_order_ro CSV till Firestore.
/// Används i Terminaler-köp-headern.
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
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv']);
    if (picked.isEmpty) return;

    setState(() { _importing = true; _result = null; });
    try {
      final bytes = await picked.first.readAsBytes();
      final text = utf8.decode(bytes);
      final count = await _importCsv(text);
      setState(() { _result = '$count rader importerade'; });
      widget.onImported();
    } catch (e) {
      setState(() { _result = 'Fel: $e'; });
    } finally {
      setState(() { _importing = false; });
    }
  }

  Future<int> _importCsv(String text) async {
    final lines = const LineSplitter().convert(text);
    if (lines.isEmpty) return 0;

    // Första raden är header
    final headers = lines.first.split(',').map((h) => h.trim()).toList();

    final col = _lpsDb.collection('prepare_order_ro');
    final batch = _lpsDb.batch();
    int count = 0;

    for (final line in lines.skip(1)) {
      if (line.trim().isEmpty) continue;
      final values = line.split(',');
      final Map<String, dynamic> doc = {};
      for (int i = 0; i < headers.length; i++) {
        final val = i < values.length ? values[i].trim() : '';
        doc[headers[i]] = val == '?' ? null : (val.isEmpty ? null : val);
      }

      // Använd store_num som dokument-id så att re-import inte skapar dubbletter
      final storeNum = doc['store_num']?.toString() ?? '';
      final ref = storeNum.isNotEmpty ? col.doc(storeNum) : col.doc();
      batch.set(ref, {
        ...doc,
        'importedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      count++;

      // Firestore batch max 500
      if (count % 400 == 0) {
        await batch.commit();
      }
    }
    await batch.commit();
    return count;
  }

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (_result != null) ...[
        Text(_result!, style: TextStyle(fontSize: 12, color: _result!.startsWith('Fel') ? Colors.red : const Color(0xFF388E3C))),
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
