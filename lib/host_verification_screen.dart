import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class HostVerificationScreen extends StatefulWidget {
  const HostVerificationScreen({super.key});

  @override
  State<HostVerificationScreen> createState() => _HostVerificationScreenState();
}

class _HostVerificationScreenState extends State<HostVerificationScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _legalName = TextEditingController();

  XFile? _front;
  XFile? _back;
  XFile? _selfie;
  DateTime? _dob;
  String _country = 'United Arab Emirates';
  static const List<String> _countries = [
    'Afghanistan','Albania','Algeria','Argentina','Australia','Austria','Bahrain','Bangladesh','Belgium','Brazil','Canada','China','Denmark','Egypt','Finland','France','Germany','Ghana','Greece','Hong Kong','India','Indonesia','Iraq','Ireland','Italy','Japan','Jordan','Kenya','Kuwait','Malaysia','Mexico','Nepal','Netherlands','New Zealand','Nigeria','Norway','Oman','Pakistan','Philippines','Poland','Portugal','Qatar','Romania','Russia','Saudi Arabia','Singapore','South Africa','South Korea','Spain','Sri Lanka','Sweden','Switzerland','Thailand','Turkey','Ukraine','United Arab Emirates','United Kingdom','United States','Vietnam'
  ];
  bool _consent = false;
  bool _busy = false;
  bool _loadingStatus = true;
  String? _statusLoadError;
  Map<String, dynamic>? _submission;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void dispose() {
    _legalName.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) {
      if (mounted) setState(() => _loadingStatus = false);
      return;
    }
    try {
      final rows = await _db
          .from('host_verification_submissions')
          .select('id,verification_status,review_note,created_at,legal_name,date_of_birth,country')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(1);
      if (mounted) {
        setState(() {
          _submission = rows.isEmpty
              ? null
              : Map<String, dynamic>.from(rows.first);
          if (_submission != null) {
            _legalName.text = (_submission!['legal_name'] ?? '').toString();
            final dobValue = _submission!['date_of_birth']?.toString();
            if (dobValue != null && dobValue.isNotEmpty) _dob = DateTime.tryParse(dobValue);
            final savedCountry = _submission!['country']?.toString();
            if (savedCountry != null && _countries.contains(savedCountry)) _country = savedCountry;
          }
          _loadingStatus = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadingStatus = false;
          _statusLoadError = 'Could not load your verification status. Check your connection and tap Refresh.';
        });
      }
    }
  }

  Future<void> _pick(String kind) async {
    if (_busy || _submission?['verification_status'] == 'pending' ||
        _submission?['verification_status'] == 'approved') return;
    final source = kind == 'selfie' ? ImageSource.camera : ImageSource.gallery;
    final file = await _picker.pickImage(
      source: source,
      imageQuality: 84,
      maxWidth: 1800,
      maxHeight: 1800,
    );
    if (file == null || !mounted) return;
    setState(() {
      if (kind == 'front') _front = file;
      if (kind == 'back') _back = file;
      if (kind == 'selfie') _selfie = file;
    });
  }

  bool get _isAdult {
    if (_dob == null) return false;
    final today = DateTime.now();
    final adultDate = DateTime(_dob!.year + 18, _dob!.month, _dob!.day);
    return !today.isBefore(adultDate);
  }

  Future<String> _upload(XFile file, String kind, String uid) async {
    final bytes = await file.readAsBytes();
    final extension = file.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final mime = extension == 'png' ? 'image/png' : 'image/jpeg';
    final path = '$uid/${DateTime.now().microsecondsSinceEpoch}_$kind.$extension';
    await _db.storage.from('host-kyc-private').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: mime, upsert: false),
    );
    return path;
  }

  Future<void> _submit() async {
    if (_db.auth.currentUser == null) {
      _message('Please sign in before submitting verification.');
      return;
    }
    if (_legalName.text.trim().length < 3 || _dob == null ||
        !_isAdult || _front == null || _back == null ||
        _selfie == null || !_consent) {
      _message('Complete all fields, upload all three images, confirm you are 18 or older, and accept the privacy notice.');
      return;
    }

    setState(() => _busy = true);
    final uid = _db.auth.currentUser!.id;
    final uploaded = <String>[];
    try {
      final frontPath = await _upload(_front!, 'id_front', uid);
      uploaded.add(frontPath);
      final backPath = await _upload(_back!, 'id_back', uid);
      uploaded.add(backPath);
      final selfiePath = await _upload(_selfie!, 'selfie_with_id', uid);
      uploaded.add(selfiePath);

      await _db.rpc('submit_host_verification', params: {
        'p_legal_name': _legalName.text.trim(),
        'p_date_of_birth': _dob!.toIso8601String().split('T').first,
        'p_country': _country,
        'p_id_front_path': frontPath,
        'p_id_back_path': backPath,
        'p_selfie_with_id_path': selfiePath,
      });
      await _loadStatus();
      if (mounted) _message('Verification submitted securely for review.');
    } on PostgrestException catch (e) {
      for (final path in uploaded) {
        try {
          await _db.storage.from('host-kyc-private').remove([path]);
        } catch (_) {}
      }
      _message(e.message.contains('ADULT') || e.message.contains('18')
          ? 'Host verification is available only to adults aged 18 or older.'
          : 'Verification could not be submitted. Check the information and try again.');
    } catch (_) {
      for (final path in uploaded) {
        try {
          await _db.storage.from('host-kyc-private').remove([path]);
        } catch (_) {}
      }
      _message('Secure upload failed. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value)),
    );
  }

  Widget _imageSlot(String title, String hint, XFile? file, String kind) {
    final locked = _submission?['verification_status'] == 'pending' ||
        _submission?['verification_status'] == 'approved';
    return Expanded(
      child: InkWell(
        onTap: locked ? null : () => _pick(kind),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 154,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFFF3EFFA),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFD8C9EC)),
          ),
          child: Column(
            children: [
              Expanded(
                child: file == null
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(kind == 'selfie' ? Icons.face_retouching_natural : Icons.badge_outlined,
                              size: 34, color: const Color(0xFF9275B8)),
                          const SizedBox(height: 5),
                          Text(hint, textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 10, color: Color(0xFF6D617B))),
                        ],
                      )
                    : FutureBuilder<Uint8List>(
                        future: file.readAsBytes(),
                        builder: (context, snapshot) => snapshot.hasData
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(snapshot.data!, fit: BoxFit.contain),
                              )
                            : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
              ),
              const SizedBox(height: 5),
              Text(file == null ? title : '$title ✓',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800,
                      color: Color(0xFF49365E))),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = (_submission?['verification_status'] ?? '').toString();
    final locked = status == 'pending' || status == 'approved';
    return Scaffold(
      appBar: AppBar(title: const Text('Host Registration & ID Verification')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loadingStatus)
            const LinearProgressIndicator(),
          if (_statusLoadError != null)
            Card(
              color: const Color(0xFFFFF1E8),
              child: ListTile(
                leading: const Icon(Icons.sync_problem, color: Colors.deepOrange),
                title: Text(_statusLoadError!),
                trailing: IconButton(
                  tooltip: 'Refresh status',
                  onPressed: _loadStatus,
                  icon: const Icon(Icons.refresh),
                ),
              ),
            ),
          if (_statusLoadError == null && status.isNotEmpty)
            Card(
              child: ListTile(
                leading: Icon(
                  status == 'approved' ? Icons.verified : Icons.hourglass_top,
                  color: status == 'approved' ? Colors.green : Colors.orange,
                ),
                title: Text(status == 'pending'
                    ? 'Verification: UNDER PROCESS'
                    : status == 'approved' ? 'Verification: VERIFIED' : 'Verification: ${status.toUpperCase()}'),
                subtitle: Text([
                  if ((_submission?['legal_name'] ?? '').toString().isNotEmpty) 'Name: ${_submission!['legal_name']}',
                  if ((_submission?['date_of_birth'] ?? '').toString().isNotEmpty) 'Date of birth: ${_submission!['date_of_birth']}',
                  if ((_submission?['country'] ?? '').toString().isNotEmpty) 'ID country: ${_submission!['country']}',
                  status == 'pending' ? 'Your request has already been received and is waiting in the Owner review queue. To avoid duplicate submissions, editing and uploads stay locked until the Owner approves or rejects it. Please wait for the decision.' : status == 'approved' ? 'Your adult identity verification is approved. Your verification details are locked.' : (_submission?['review_note'] ?? 'The previous request was not approved. You can correct the details and submit again.').toString(),
                ].join('\n')),
              ),
            ),
          if (status == 'pending')
            const Card(
              color: Color(0xFFEAF5FF),
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text('UNDER PROCESS: Your submitted request is stored. Do not submit it again. The Owner reviews it in Owner Master Control → Host Verification. You will receive an in-app notification after a decision.'),
              ),
            ),
          const Text('Before you begin: ZOONL LIVE Host Verification',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          const Text('Step 1: Enter your legal name, date of birth and the country that issued your ID. Step 2: Upload the front and back of your own valid ID. Step 3: Take a clear selfie with your face and the same ID visible. Step 4: Accept the privacy notice and submit. Your status will show Under Process until an authorized Owner reviewer decides. This process is only for adults aged 18 or older. Documents are stored privately and can be reviewed only by authorized ZOONL LIVE reviewers.',
              style: TextStyle(fontSize: 12, height: 1.4)),
          const SizedBox(height: 14),
          TextField(
            controller: _legalName,
            enabled: !locked && !_busy,
            decoration: const InputDecoration(labelText: 'Full legal name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Date of birth'),
            subtitle: Text(_dob == null ? 'Select your date of birth' : '${_dob!.day.toString().padLeft(2, '0')}/${_dob!.month.toString().padLeft(2, '0')}/${_dob!.year}'),
            trailing: const Icon(Icons.calendar_month),
            enabled: !locked && !_busy,
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: DateTime(2000, 1, 1),
                firstDate: DateTime(1900),
                lastDate: DateTime.now(),
              );
              if (picked != null) setState(() => _dob = picked);
            },
          ),
          DropdownButtonFormField<String>(
            value: _country,
            decoration: const InputDecoration(labelText: 'Country', border: OutlineInputBorder()),
            items: _countries
                .map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
            onChanged: locked || _busy ? null : (value) => setState(() => _country = value ?? 'Germany'),
          ),
          const SizedBox(height: 14),
          const Text('Verify Your ID', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 6),
          Row(children: [
            _imageSlot('ID Front', 'Front side example', _front, 'front'),
            const SizedBox(width: 8),
            _imageSlot('ID Back', 'Back side example', _back, 'back'),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _imageSlot('Selfie with ID', 'Use camera: face and ID visible', _selfie, 'selfie'),
            const SizedBox(width: 8),
            const Expanded(child: SizedBox(height: 154)),
          ]),
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _consent,
            onChanged: locked || _busy ? null : (value) => setState(() => _consent = value ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('I consent to secure processing of these identity documents for adult host verification.',
                style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: locked || _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Submit for Owner Review'),
            ),
          ),
          const SizedBox(height: 8),
          const Text('Do not upload documents belonging to another person. Verification images are private, are not used as profile photos, and are not placed in public links or source control. Contact ZOONL LIVE Support for a deletion request.',
              style: TextStyle(fontSize: 11, color: Colors.black54, height: 1.4)),
        ],
      ),
    );
  }
}
