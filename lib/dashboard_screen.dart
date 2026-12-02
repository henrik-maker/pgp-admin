import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

FirebaseFirestore get _lpsintranet => FirebaseFirestore.instanceFor(
      app: Firebase.app('paygopay'),
      databaseId: 'lpsintranet',
    );

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Dashboard', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
          const SizedBox(height: 24),
          const Wrap(spacing: 16, runSpacing: 16, children: [
            _LatestInvoiceImportKpi(),
          ]),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// KPI: Senaste fakturaimport
// ---------------------------------------------------------------------------
class _LatestInvoiceImportKpi extends StatelessWidget {
  const _LatestInvoiceImportKpi();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: _lpsintranet
          .collection('invoices1')
          .orderBy('faktura', descending: true)
          .limit(1)
          .snapshots(),
      builder: (context, snap) {
        String value = '—';
        String sub = '';

        if (snap.hasData && snap.data!.docs.isNotEmpty) {
          final d = snap.data!.docs.first.data() as Map<String, dynamic>;
          final faktura = d['faktura']?.toString() ?? '';
          final period = d['period']?.toString() ?? '';
          value = faktura.isNotEmpty ? faktura : '—';
          sub = period.isNotEmpty ? period : '';
        }

        return _KpiCard(
          icon: Icons.cloud_download_outlined,
          label: 'Senaste fakturaimport',
          value: snap.connectionState == ConnectionState.waiting ? '...' : value,
          sub: sub,
          color: const Color(0xFF185FA5),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Generisk KPI-kort
// ---------------------------------------------------------------------------
class _KpiCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String sub;
  final Color color;

  const _KpiCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8E8E8)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 18, color: color),
          ),
          const Spacer(),
        ]),
        const SizedBox(height: 16),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF888888), fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Color(0xFF1A1A1A))),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(sub, style: const TextStyle(fontSize: 11, color: Color(0xFF888888))),
        ],
      ]),
    );
  }
}
