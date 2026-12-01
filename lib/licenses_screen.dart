// ─── Licenser ────────────────────────────────────────────────
// Hanterar licenserna (licenses/{uid}) för PayGoPay-kassan. Licenserna ligger
// i Firebase-projektet paygopay-prod, inte i lpsintranet som resten av
// pgp_admin, så den här skärmen loggar in en gång till mot paygopay-prod
// (en andra Firebase-app) och anropar Cloud Function `licenseAdmin` med den
// inloggningens token. Funktionen kontrollerar själv att det är admin.

import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const _blue = Color(0xFF185FA5);
const _grey = Color(0xFF888888);
const _border = Color(0xFFE8E8E8);
const _red = Color(0xFFA32D2D);
const _green = Color(0xFF2E7D4F);

const _kUrl =
    'https://europe-north1-paygopay-prod.cloudfunctions.net/licenseAdmin';

const FirebaseOptions _paygopayOptions = FirebaseOptions(
  apiKey: 'AIzaSyACm3H-4T5QgBa5PR8Y-44r4pQqAEuwcUs',
  appId: '1:73937581523:android:efae3720a01a501774eb26',
  messagingSenderId: '73937581523',
  projectId: 'paygopay-prod',
  authDomain: 'paygopay-prod.firebaseapp.com',
  storageBucket: 'paygopay-prod.firebasestorage.app',
);

/// Firebase-appen för paygopay-prod. Admin loggar in mot den (huvudinloggningen)
/// och den används också mot Cloud Function `licenseAdmin`.
Future<FirebaseAuth> paygopayAuth() async {
  FirebaseApp app;
  try {
    app = Firebase.app('paygopay');
  } catch (_) {
    app = await Firebase.initializeApp(name: 'paygopay', options: _paygopayOptions);
  }
  return FirebaseAuth.instanceFor(app: app);
}

/// Funktionsnycklar med kort förklaring. Samma som i kassaappen.
const Map<String, String> kFeatures = {
  'pos': 'Kassa: sälj produkter, produktrutor, produkt- och tjänsteregister',
  'cardPayment': 'Kortbetalning: köp, retur, makulering, terminalinställning',
  'fiscalBox': 'Kontrollenhet (ej byggd)',
  'booking': 'Bokning (ej byggd)',
  'webshop': 'Webshop (ej byggd)',
  'customerRegister': 'Kontakter (kundregister)',
  'advancedReports': 'Dagsavslut (X/Z-rapport)',
  'fakturaorder': 'Fakturaorder',
  'verifikat': 'Verifikat (kontantfaktura)',
  'aiAssistent': 'Anslut AI-assistent',
  'talk': 'Prata',
  'users': 'Användarregister (kassörer)',
};

const _kNotBuilt = {'fiscalBox', 'booking', 'webshop'};

const _kStatuses = [
  ('active', 'Aktiv'),
  ('trial', 'Prov'),
  ('suspended', 'Pausad'),
  ('expired', 'Utgången'),
  ('cancelled', 'Avslutad'),
];

// ─── Modell ──────────────────────────────────────────────────
class AdminLicense {
  final String uid;
  final String email;
  final String licenseId;
  final String partnerId;
  final String organizationId;
  final String product;
  final String status;
  final String billingProvider;
  final Map<String, bool> features;
  final String reseller;
  final String terminalSerial;

  const AdminLicense({
    required this.uid,
    required this.email,
    required this.licenseId,
    required this.partnerId,
    required this.organizationId,
    required this.product,
    required this.status,
    required this.billingProvider,
    required this.features,
    this.reseller = '',
    this.terminalSerial = '',
  });

  factory AdminLicense.fromJson(Map<String, dynamic> m, {String? email}) {
    String s(String k) => (m[k] ?? '').toString();
    final f = <String, bool>{};
    final raw = m['features'];
    if (raw is Map) raw.forEach((k, v) => f[k.toString()] = v == true);
    return AdminLicense(
      uid: s('uid'),
      email: email ?? s('email'),
      licenseId: s('licenseId'),
      partnerId: s('partnerId'),
      organizationId: s('organizationId'),
      product: s('product'),
      status: s('status').isEmpty ? 'active' : s('status'),
      billingProvider: s('billingProvider'),
      features: f,
      reseller: s('reseller'),
      terminalSerial: s('terminalSerial'),
    );
  }

  Map<String, dynamic> toBody() => {
        'licenseId': licenseId,
        'partnerId': partnerId,
        'organizationId': organizationId,
        'product': product,
        'status': status,
        'billingProvider': billingProvider,
        'features': features,
      };

  /// Förslag på en ny licens: det som finns i appen på, det som inte är byggt av.
  factory AdminLicense.draft(String uid, String email) => AdminLicense(
        uid: uid,
        email: email,
        licenseId: 'PGP-${uid.substring(0, uid.length < 6 ? uid.length : 6).toUpperCase()}',
        partnerId: '',
        organizationId: '',
        product: 'tiny_pos',
        status: 'active',
        billingProvider: '',
        features: {for (final k in kFeatures.keys) k: !_kNotBuilt.contains(k)},
      );
}

class LicenseAdminException implements Exception {
  final String message;
  LicenseAdminException(this.message);
  @override
  String toString() => message;
}

// ─── API mot Cloud Function ──────────────────────────────────
class LicenseAdminApi {
  Future<Map<String, dynamic>> _call(Map<String, dynamic> body) async {
    final auth = await paygopayAuth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null) throw LicenseAdminException('Inte inloggad mot paygopay-prod.');
    final http.Response res;
    try {
      res = await http.post(
        Uri.parse(_kUrl),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );
    } catch (e) {
      throw LicenseAdminException('Kunde inte nå servern: $e');
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw LicenseAdminException('Oväntat svar (${res.statusCode}).');
    }
    if (res.statusCode == 403) {
      throw LicenseAdminException('Du är inte administratör (eller e-posten är inte verifierad).');
    }
    if (res.statusCode != 200 || json['ok'] != true) {
      throw LicenseAdminException((json['error'] ?? 'Fel ${res.statusCode}').toString());
    }
    return json;
  }

  Future<List<AdminLicense>> list() async {
    final j = await _call({'action': 'list'});
    return [
      for (final l in (j['licenses'] as List? ?? const []))
        AdminLicense.fromJson(Map<String, dynamic>.from(l as Map)),
    ]..sort((a, b) => a.email.compareTo(b.email));
  }

  Future<({String uid, String email, AdminLicense? license})> find(String email) async {
    final j = await _call({'action': 'find', 'email': email});
    final l = j['license'];
    return (
      uid: j['uid'].toString(),
      email: j['email'].toString(),
      license: l is Map ? AdminLicense.fromJson(Map<String, dynamic>.from(l), email: j['email'].toString()) : null,
    );
  }

  Future<void> save(AdminLicense l) => _call({'action': 'set', 'uid': l.uid, 'license': l.toBody()});

  Future<void> delete(String uid) => _call({'action': 'delete', 'uid': uid});
}

// ─── Skärm: inloggning mot paygopay-prod, sedan lista ────────
class LicensesScreen extends StatelessWidget {
  const LicensesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<FirebaseAuth>(
      future: paygopayAuth(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Kunde inte starta paygopay-prod: ${snap.error}', style: const TextStyle(color: _red)));
        }
        final auth = snap.data;
        if (auth == null) return const Center(child: CircularProgressIndicator());
        return StreamBuilder<User?>(
          stream: auth.authStateChanges(),
          builder: (context, s) {
            if (s.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final user = s.data;
            if (user == null) return PaygopayLogin(auth: auth);
            return _LicenseList(auth: auth, email: user.email ?? '');
          },
        );
      },
    );
  }
}

class PaygopayLogin extends StatefulWidget {
  final FirebaseAuth auth;
  const PaygopayLogin({super.key, required this.auth});
  @override
  State<PaygopayLogin> createState() => PaygopayLoginState();
}

class PaygopayLoginState extends State<PaygopayLogin> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() { _busy = true; _error = null; });
    try {
      await f();
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = '${e.code}: ${e.message ?? ''}');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Card(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: _border)),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Logga in', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
              const SizedBox(height: 6),
              const Text(
                'Logga in med administratörskontot (henrik@lupontech.com).',
                style: TextStyle(fontSize: 12, color: _grey, height: 1.4),
              ),
              const SizedBox(height: 18),
              TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(hintText: 'E-post')),
              const SizedBox(height: 10),
              TextField(
                controller: _pass,
                obscureText: true,
                decoration: const InputDecoration(hintText: 'Lösenord'),
                onSubmitted: (_) => _busy ? null : _run(_withPassword),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(fontSize: 12, color: _red)),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _busy ? null : () => _run(_withPassword),
                style: FilledButton.styleFrom(backgroundColor: _blue, padding: const EdgeInsets.symmetric(vertical: 12)),
                child: _busy
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Logga in'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : () => _run(_withGoogle),
                child: const Text('Logga in med Google'),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _withPassword() async {
    await widget.auth.signInWithEmailAndPassword(email: _email.text.trim(), password: _pass.text);
  }

  Future<void> _withGoogle() async {
    await widget.auth.signInWithPopup(GoogleAuthProvider());
  }
}

class _LicenseList extends StatefulWidget {
  final FirebaseAuth auth;
  final String email;
  const _LicenseList({required this.auth, required this.email});
  @override
  State<_LicenseList> createState() => _LicenseListState();
}

class _LicenseListState extends State<_LicenseList> {
  final _api = LicenseAdminApi();
  final _search = TextEditingController();
  List<AdminLicense>? _licenses;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() { _busy = true; _error = null; });
    try {
      final l = await _api.list();
      if (mounted) setState(() => _licenses = l);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _find() async {
    final email = _search.text.trim();
    if (email.isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final r = await _api.find(email);
      if (!mounted) return;
      await _open(r.license ?? AdminLicense.draft(r.uid, r.email), isNew: r.license == null);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(AdminLicense l, {bool isNew = false}) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _LicenseEdit(license: l, isNew: isNew)),
    );
    if (changed == true) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final list = _licenses;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(children: [
            Row(children: [
              const Expanded(child: Text('Licenser', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500))),
              Text(widget.email, style: const TextStyle(fontSize: 12, color: _grey)),
              TextButton(onPressed: () => widget.auth.signOut(), child: const Text('Logga ut', style: TextStyle(fontSize: 12))),
              IconButton(tooltip: 'Uppdatera', icon: const Icon(Icons.refresh, size: 18), onPressed: _busy ? null : _reload),
            ]),
            const SizedBox(height: 14),
            _card(
              title: 'Sök konto',
              description: 'Skriv kundens e-post (den de loggar in med i kassan) för att skapa eller ändra licensen.',
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(hintText: 'E-post'),
                    onSubmitted: (_) => _find(),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _busy ? null : _find,
                  style: FilledButton.styleFrom(backgroundColor: _blue, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
                  child: const Text('Sök'),
                ),
              ]),
            ),
            if (_busy) ...[const SizedBox(height: 12), const LinearProgressIndicator()],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(fontSize: 13, color: _red)),
            ],
            const SizedBox(height: 18),
            if (list != null && list.isEmpty)
              const Padding(padding: EdgeInsets.all(8), child: Text('Inga licenser ännu', style: TextStyle(color: _grey))),
            if (list != null && list.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(left: 2, bottom: 8),
                child: Text('Befintliga licenser', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: _grey)),
              ),
            for (final l in list ?? const <AdminLicense>[]) Padding(padding: const EdgeInsets.only(bottom: 8), child: _row(l)),
          ]),
        ),
      ),
    );
  }

  Widget _row(AdminLicense l) {
    final active = l.status == 'active' || l.status == 'trial';
    final color = active ? _green : _red;
    final on = l.features.values.where((v) => v).length;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _open(l),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: _border)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.email.isEmpty ? l.uid : l.email, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Text('${l.licenseId}  •  $on funktioner på', style: const TextStyle(fontSize: 12, color: _grey)),
                if (l.reseller.isNotEmpty || l.terminalSerial.isNotEmpty)
                  Text(
                    [if (l.reseller.isNotEmpty) l.reseller, if (l.terminalSerial.isNotEmpty) l.terminalSerial].join('  •  '),
                    style: const TextStyle(fontSize: 11, color: _grey),
                  ),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(10)),
              child: Text(l.status, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: color)),
            ),
          ]),
        ),
      ),
    );
  }
}

Widget _card({required String title, String? description, required Widget child}) {
  return Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _border)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
      if (description != null) ...[
        const SizedBox(height: 4),
        Text(description, style: const TextStyle(fontSize: 12, color: _grey, height: 1.4)),
      ],
      const SizedBox(height: 14),
      child,
    ]),
  );
}

// ─── Skapa / ändra en licens ─────────────────────────────────
class _LicenseEdit extends StatefulWidget {
  final AdminLicense license;
  final bool isNew;
  const _LicenseEdit({required this.license, required this.isNew});
  @override
  State<_LicenseEdit> createState() => _LicenseEditState();
}

class _LicenseEditState extends State<_LicenseEdit> {
  final _api = LicenseAdminApi();
  late final TextEditingController _licenseId;
  late final TextEditingController _partnerId;
  late final TextEditingController _organizationId;
  late final TextEditingController _product;
  late final TextEditingController _billing;
  late String _status;
  late Map<String, bool> _features;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final l = widget.license;
    _licenseId = TextEditingController(text: l.licenseId);
    _partnerId = TextEditingController(text: l.partnerId);
    _organizationId = TextEditingController(text: l.organizationId);
    _product = TextEditingController(text: l.product);
    _billing = TextEditingController(text: l.billingProvider);
    _status = l.status;
    // Alla kända funktioner (saknas de i dokumentet är de av) plus okända nycklar.
    _features = {
      for (final k in kFeatures.keys) k: l.features[k] ?? false,
      for (final e in l.features.entries)
        if (!kFeatures.containsKey(e.key)) e.key: e.value,
    };
  }

  @override
  void dispose() {
    for (final c in [_licenseId, _partnerId, _organizationId, _product, _billing]) {
      c.dispose();
    }
    super.dispose();
  }

  AdminLicense _current() => AdminLicense(
        uid: widget.license.uid,
        email: widget.license.email,
        licenseId: _licenseId.text.trim(),
        partnerId: _partnerId.text.trim(),
        organizationId: _organizationId.text.trim(),
        product: _product.text.trim(),
        status: _status,
        billingProvider: _billing.text.trim(),
        features: Map.of(_features),
      );

  Future<void> _run(Future<void> Function() f) async {
    setState(() { _busy = true; _error = null; });
    try {
      await f();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = e.toString(); });
    }
  }

  Future<void> _save() async {
    if (_licenseId.text.trim().isEmpty) {
      setState(() => _error = 'Licens-id måste fyllas i.');
      return;
    }
    await _run(() => _api.save(_current()));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ta bort licensen'),
        content: Text('Ta bort licensen för ${widget.license.email}? Kontot blir "öppet" och får alla funktioner igen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Avbryt')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ta bort')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => _api.delete(widget.license.uid));
  }

  void _setAll(bool v) => setState(() => _features = {for (final k in _features.keys) k: v});

  Widget _field(String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(controller: c, decoration: InputDecoration(labelText: label)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(
        title: Text(widget.isNew ? 'Ny licens' : 'Licens'),
        backgroundColor: const Color(0xFFF5F5F5),
        surfaceTintColor: Colors.transparent,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            _card(
              title: 'Licens',
              description: widget.license.email.isEmpty ? widget.license.uid : '${widget.license.email}\n${widget.license.uid}',
              child: Column(children: [
                _field('Licens-id', _licenseId),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    initialValue: _status,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: [for (final s in _kStatuses) DropdownMenuItem(value: s.$1, child: Text(s.$2))],
                    onChanged: (v) => setState(() => _status = v ?? _status),
                  ),
                ),
                _field('Partner', _partnerId),
                _field('Organisation', _organizationId),
                _field('Produkt', _product),
                _field('Fakturering via', _billing),
              ]),
            ),
            const SizedBox(height: 14),
            _card(
              title: 'Funktioner',
              description: 'Det som är av är dolt och spärrat för kontot.',
              child: Column(children: [
                Row(children: [
                  TextButton(onPressed: () => _setAll(true), child: const Text('Alla på')),
                  TextButton(onPressed: () => _setAll(false), child: const Text('Alla av')),
                ]),
                for (final e in _features.entries)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(e.key, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    subtitle: Text(kFeatures[e.key] ?? 'Egen funktion', style: const TextStyle(fontSize: 12, color: _grey)),
                    value: e.value,
                    onChanged: (v) => setState(() => _features[e.key] = v),
                  ),
              ]),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(_error!, style: const TextStyle(fontSize: 13, color: _red)),
            ],
            if (_busy) ...[const SizedBox(height: 14), const LinearProgressIndicator()],
            const SizedBox(height: 18),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(backgroundColor: _blue),
                child: const Text('Spara licens'),
              ),
            ),
            if (!widget.isNew) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _busy ? null : _delete,
                style: OutlinedButton.styleFrom(foregroundColor: _red),
                child: const Text('Ta bort licensen'),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
