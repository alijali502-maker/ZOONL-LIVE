import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'services/country_detection_service.dart';

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _name = TextEditingController();
  final _picker = ImagePicker();
  final _client = Supabase.instance.client;
  String? _country;
  String? _countryCode;
  String? _callingCode;
  String? _countryError;
  String? _gender;
  DateTime? _dob;
  XFile? _avatar;
  Uint8List? _avatarBytes;
  String _zoonlId = '';
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    final metadata = user.userMetadata ?? <String, dynamic>{};
    _name.text = (metadata['display_name'] ?? metadata['full_name'] ?? metadata['name'] ?? '').toString();
    try {
      final profile = await _client.from('profiles')
          .select('country,country_code,calling_code')
          .eq('id', user.id).maybeSingle();
      _country = (profile?['country'] ?? metadata['country'] ?? '').toString().trim();
      _countryCode = (profile?['country_code'] ?? metadata['country_code'])?.toString();
      _callingCode = (profile?['calling_code'] ?? metadata['calling_code'])?.toString();
    } catch (_) {
      _country = (metadata['country'] ?? '').toString().trim();
      _countryCode = metadata['country_code']?.toString();
      _callingCode = metadata['calling_code']?.toString();
    }
    if (_country == null || _country!.isEmpty) {
      try {
        final detected = await CountryDetectionService.detect();
        _country = detected.name;
        _countryCode = detected.code;
        _callingCode = detected.callingCode;
      } catch (error) {
        _countryError = error.toString();
      }
    }
    final gender = (metadata['gender'] ?? '').toString();
    if (gender == 'Male' || gender == 'Female') _gender = gender;
    final dob = DateTime.tryParse((metadata['date_of_birth'] ?? '').toString());
    if (dob != null) _dob = dob;
    try {
      final row = await _client.from('user_public_profiles')
          .select('zoonl_id').eq('user_id', user.id).maybeSingle();
      _zoonlId = (row?['zoonl_id'] ?? '').toString();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _chooseAvatar() async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 86,
      maxWidth: 1200,
    );
    if (file != null && mounted) {
      final bytes = await file.readAsBytes();
      setState(() { _avatar = file; _avatarBytes = bytes; });
    }
  }

  Future<void> _chooseDob() async {
    final now = DateTime.now();
    final value = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 18, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'DATE OF BIRTH',
    );
    if (value != null && mounted) setState(() => _dob = value);
  }

  Future<void> _continue() async {
    final name = _name.text.trim();
    final dob = _dob;
    if (name.isEmpty || _country == null || _country!.isEmpty || _gender == null || dob == null) {
      _message('Name, Country, Gender और Date of Birth भरें।');
      return;
    }
    final user = _client.auth.currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      String? avatarUrl;
      if (_avatar != null) {
        final bytes = await _avatar!.readAsBytes();
        final ext = _avatar!.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
        final path = '${user.id}/profile.$ext';
        await _client.storage.from('avatars').uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            upsert: true,
            contentType: ext == 'png' ? 'image/png' : 'image/jpeg',
          ),
        );
        avatarUrl = _client.storage.from('avatars').getPublicUrl(path);
      }
      final values = <String, dynamic>{
        'display_name': name,
        'country': _country,
        if (_countryCode != null) 'country_code': _countryCode,
        if (_callingCode != null) 'calling_code': _callingCode,
        'gender': _gender,
        'date_of_birth': '${dob.year.toString().padLeft(4, '0')}-${dob.month.toString().padLeft(2, '0')}-${dob.day.toString().padLeft(2, '0')}',
        if (avatarUrl != null) 'avatar_url': avatarUrl,
      };
      await _client.rpc('zoonl_complete_profile', params: {
        'p_display_name': name,
        'p_country': _country,
        'p_country_code': _countryCode,
        'p_calling_code': _callingCode,
        'p_gender': _gender,
        'p_date_of_birth': '${dob.year.toString().padLeft(4, '0')}-${dob.month.toString().padLeft(2, '0')}-${dob.day.toString().padLeft(2, '0')}',
      });
      if (avatarUrl != null) {
        await _client.from('profiles').update({'avatar_url': avatarUrl})
            .eq('id', user.id);
      }
      if (avatarUrl != null) {
        await _client.from('user_public_profiles').update({'avatar_url': avatarUrl})
            .eq('user_id', user.id);
      }
      await _client.auth.updateUser(UserAttributes(data: {
        ...values,
        'zoonl_profile_setup_completed': true,
        if (_countryCode != null) 'country_code': _countryCode,
        if (_callingCode != null) 'calling_code': _callingCode,
      }));
      if (!mounted) return;
      _message('Welcome to ZOONL LIVE, $name! Your ZOONL ID: ${_zoonlId.isEmpty ? 'assigned' : _zoonlId}');
      await _client.auth.refreshSession();
    } on AuthException catch (e) {
      _message(e.message);
    } catch (e) {
      _message('Profile save नहीं हुआ: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, color: const Color(0xFF18D6C3)),
    filled: true,
    fillColor: const Color(0xFF0D2635),
    labelStyle: const TextStyle(color: Colors.white70),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(backgroundColor: Color(0xFF06141F), body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      backgroundColor: const Color(0xFF06141F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D2635),
        title: const Text('Complete your ZOONL profile'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            const Text('Welcome to ZOONL LIVE', textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF18D6C3), fontSize: 23, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(_zoonlId.isEmpty ? 'Your ZOONL ID will appear after registration.' : 'Your ZOONL ID: $_zoonlId',
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 24),
            Center(
              child: InkWell(
                onTap: _saving ? null : _chooseAvatar,
                child: CircleAvatar(
                  radius: 48,
                  backgroundColor: const Color(0xFF12384A),
                  backgroundImage: _avatarBytes == null ? null : MemoryImage(_avatarBytes!),
                  child: _avatar == null
                    ? const Icon(Icons.add_a_photo_outlined, size: 32, color: Color(0xFF18D6C3))
                    : const Icon(Icons.check_circle, color: Color(0xFF18D6C3), size: 30),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text('Add profile photo (optional)', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 20),
            TextField(controller: _name, style: const TextStyle(color: Colors.white), textCapitalization: TextCapitalization.words,
              decoration: _decoration('Full Name', Icons.person_outline)),
            const SizedBox(height: 14),
            InputDecorator(
              decoration: _decoration('Detected Country (locked)', Icons.public),
              child: Row(
                children: [
                  Expanded(child: Text(
                    _country ?? (_countryError == null ? 'Detecting…' : 'Country unavailable'),
                    style: const TextStyle(color: Colors.white),
                  )),
                  if (_countryCode != null)
                    Text(_countryCode!, style: const TextStyle(color: Colors.white60)),
                  if (_countryError != null)
                    IconButton(
                      onPressed: _saving ? null : () async {
                        setState(() => _countryError = null);
                        try {
                          final detected = await CountryDetectionService.detect();
                          if (!mounted) return;
                          setState(() {
                            _country = detected.name;
                            _countryCode = detected.code;
                            _callingCode = detected.callingCode;
                          });
                        } catch (error) {
                          if (mounted) setState(() => _countryError = error.toString());
                        }
                      },
                      icon: const Icon(Icons.refresh, color: Color(0xFF18D6C3)),
                    ),
                ],
              ),
            ),
            if (_countryError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_countryError!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 11)),
              ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _gender, dropdownColor: const Color(0xFF0D2635),
              style: const TextStyle(color: Colors.white), decoration: _decoration('Gender', Icons.person),
              items: const [DropdownMenuItem(value: 'Male', child: Text('Male')), DropdownMenuItem(value: 'Female', child: Text('Female'))],
              onChanged: _saving ? null : (v) => setState(() => _gender = v),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _saving ? null : _chooseDob,
              icon: const Icon(Icons.calendar_month),
              label: Text(_dob == null ? 'Date of Birth' : '${_dob!.year}-${_dob!.month.toString().padLeft(2, '0')}-${_dob!.day.toString().padLeft(2, '0')}'),
            ),
            const SizedBox(height: 22),
            SizedBox(height: 52, child: ElevatedButton(
              onPressed: _saving ? null : _continue,
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF18D6C3)),
              child: _saving ? const CircularProgressIndicator() : const Text('CONTINUE'),
            )),
          ],
        ),
      ),
    );
  }
}
