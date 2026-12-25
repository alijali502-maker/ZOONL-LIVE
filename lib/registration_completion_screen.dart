import 'core/zoonl_brand_loader.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:country_picker/country_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RegistrationCompletionScreen extends StatefulWidget {
  const RegistrationCompletionScreen({
    super.key,
    required this.user,
    required this.initialProfile,
    required this.onComplete,
  });

  final User user;
  final Map<String, dynamic> initialProfile;
  final VoidCallback onComplete;

  @override
  State<RegistrationCompletionScreen> createState() =>
      _RegistrationCompletionScreenState();
}

class _RegistrationCompletionScreenState
    extends State<RegistrationCompletionScreen> {
  late final TextEditingController _displayName;
  late final TextEditingController _firstName;
  late final TextEditingController _lastName;
  late final TextEditingController _country;
  late final TextEditingController _dateOfBirth;
  final ImagePicker _imagePicker = ImagePicker();

  String? _countryCode;
  String? _callingCode;
  String? _gender;
  Uint8List? _avatarBytes;
  String? _avatarExtension;
  bool _detectingCountry = false;
  bool _saving = false;
  String? _countryError;

  SupabaseClient get _supabase => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    final metadata = widget.user.userMetadata ?? <String, dynamic>{};
    final fullName = (widget.initialProfile['display_name'] ??
            metadata['display_name'] ??
            metadata['full_name'] ??
            metadata['name'] ??
            widget.user.email?.split('@').first ??
            '')
        .toString()
        .trim();
    final nameParts = fullName.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    _displayName = TextEditingController(text: fullName);
    _firstName = TextEditingController(
      text: (widget.initialProfile['first_name'] ??
              metadata['first_name'] ??
              (nameParts.isNotEmpty ? nameParts.first : ''))
          .toString(),
    );
    _lastName = TextEditingController(
      text: (widget.initialProfile['last_name'] ??
              metadata['last_name'] ??
              (nameParts.length > 1 ? nameParts.skip(1).join(' ') : ''))
          .toString(),
    );
    _country = TextEditingController(
      text: (widget.initialProfile['country'] ?? metadata['country'] ?? '')
          .toString(),
    );
    _countryCode = (widget.initialProfile['country_code'] ??
            metadata['country_code'])
        ?.toString()
        .trim()
        .toUpperCase();
    _callingCode = (widget.initialProfile['calling_code'] ??
            metadata['calling_code'])
        ?.toString()
        .trim();
    if ((_callingCode == null || _callingCode!.isEmpty) &&
        _countryCode != null &&
        _countryCode!.isNotEmpty) {
      final parsedCountry = CountryParser.tryParseCountryCode(_countryCode!);
      if (parsedCountry != null) {
        _callingCode = '+${parsedCountry.phoneCode}';
      }
    }
    _dateOfBirth = TextEditingController(
      text: (widget.initialProfile['date_of_birth'] ??
              metadata['date_of_birth'] ??
              '')
          .toString(),
    );
    final existingGender =
        (widget.initialProfile['gender'] ?? metadata['gender'])?.toString();
    if (existingGender == 'Male' || existingGender == 'Female') {
      _gender = existingGender;
    }

    // Never replace a country already assigned to this account.
    if (_country.text.trim().isEmpty || _countryCode == null || _countryCode!.isEmpty) {
      _detectCountry();
    }
  }

  @override
  void dispose() {
    _displayName.dispose();
    _firstName.dispose();
    _lastName.dispose();
    _country.dispose();
    _dateOfBirth.dispose();
    super.dispose();
  }

  Future<void> _detectCountry() async {
    if (_detectingCountry ||
        (_country.text.trim().isNotEmpty &&
            _countryCode != null &&
            _countryCode!.isNotEmpty)) {
      return;
    }
    setState(() {
      _detectingCountry = true;
      _countryError = null;
    });

    try {
      final response = await _supabase.functions.invoke('zoonl-detect-country');
      final dynamic payload = response.data;
      if (payload is! Map) {
        throw StateError('Country detection returned an invalid response.');
      }

      final countryName = payload['country_name']?.toString().trim() ?? '';
      final code = payload['country_code']?.toString().trim().toUpperCase() ?? '';
      if (countryName.isEmpty || !RegExp(r'^[A-Z]{2}$').hasMatch(code)) {
        throw StateError('Your country could not be detected from the network.');
      }

      if (!mounted) return;
      setState(() {
        if (_country.text.trim().isEmpty) {
          _country.text = countryName;
        }
        _countryCode = code;
        final country = CountryParser.tryParseCountryCode(code);
        _callingCode = country == null ? null : '+${country.phoneCode}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _countryError = 'Country auto-detection failed. Check your connection and retry.';
      });
    } finally {
      if (mounted) setState(() => _detectingCountry = false);
    }
  }

  void _pickCountry() {
    if (_saving) return;
    showCountryPicker(
      context: context,
      showPhoneCode: true,
      favorite: const ['AE', 'IN', 'PK', 'GB', 'US'],
      onSelect: (country) {
        if (!mounted) return;
        setState(() {
          _country.text = country.name;
          _countryCode = country.countryCode;
          _callingCode = '+${country.phoneCode}';
          _countryError = null;
        });
      },
    );
  }

  Future<void> _backToLogin() async {
    if (_saving) return;
    try {
      await _supabase.auth.signOut();
    } catch (error) {
      _show('Could not return to Login: $error');
    }
  }

  Future<void> _pickAvatar() async {
    if (_saving) return;
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
        maxWidth: 1200,
        maxHeight: 1200,
      );
      if (image == null) return;

      final bytes = await image.readAsBytes();
      final extension = image.name.contains('.')
          ? image.name.split('.').last.toLowerCase()
          : 'jpg';
      if (!['jpg', 'jpeg', 'png', 'webp'].contains(extension)) {
        _show('Choose a JPG, PNG or WEBP photo.');
        return;
      }

      if (!mounted) return;
      setState(() {
        _avatarBytes = bytes;
        _avatarExtension = extension == 'jpeg' ? 'jpg' : extension;
      });
    } catch (error) {
      _show('Photo could not be selected: $error');
    }
  }

  Future<String?> _uploadAvatar() async {
    final bytes = _avatarBytes;
    if (bytes == null) return null;

    final extension = _avatarExtension ?? 'jpg';
    final contentType = switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final path =
        '${widget.user.id}/profile_${DateTime.now().millisecondsSinceEpoch}.$extension';

    await _supabase.storage.from('avatars').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(
        contentType: contentType,
        upsert: false,
      ),
    );

    return _supabase.storage.from('avatars').getPublicUrl(path);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = DateTime.tryParse(_dateOfBirth.text);
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'SELECT DATE OF BIRTH',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateOfBirth.text =
          '${picked.year.toString().padLeft(4, '0')}-'
          '${picked.month.toString().padLeft(2, '0')}-'
          '${picked.day.toString().padLeft(2, '0')}';
    });
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  InputDecoration _decoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: const Color(0xFF9D4A42)),
      filled: true,
      fillColor: const Color(0xFFFFF7F3),
      labelStyle: const TextStyle(color: Color(0xFF795A56)),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: Color(0xFFE8D3CD)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: Color(0xFFE8D3CD)),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_displayName.text.trim().isEmpty ||
        _firstName.text.trim().isEmpty ||
        _lastName.text.trim().isEmpty ||
        _country.text.trim().isEmpty ||
        (_countryCode == null || _countryCode!.isEmpty) ||
        _dateOfBirth.text.isEmpty ||
        (_gender != 'Male' && _gender != 'Female')) {
      _show('Username, First Name, Last Name, detected Country, Date of Birth and Gender are required.');
      return;
    }

    setState(() => _saving = true);
    try {
      final avatarUrl = await _uploadAvatar();
      final updates = <String, dynamic>{
        'first_name': _firstName.text.trim(),
        'last_name': _lastName.text.trim(),
        'display_name': _displayName.text.trim(),
        'country': _country.text.trim(),
        'country_code': _countryCode,
        if (_callingCode != null && _callingCode!.isNotEmpty)
          'calling_code': _callingCode,
        'date_of_birth': _dateOfBirth.text,
        'gender': _gender,
        'registration_completed': true,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
      };

      final savedProfile = await _supabase
          .from('profiles')
          .update(updates)
          .eq('id', widget.user.id)
          .select('id')
          .maybeSingle();

      if (savedProfile == null) {
        throw StateError(
          'Profile update affected no row. Check the signed-in profile and RLS policy.',
        );
      }

      if (!mounted) return;
      widget.onComplete();
    } on PostgrestException catch (error) {
      _show('Registration save failed: ${error.message}');
    } catch (error) {
      _show('Registration save failed: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existingAvatar = widget.initialProfile['avatar_url']?.toString();
    return Scaffold(
      backgroundColor: const Color(0xFFFFF9F6),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _saving ? null : _backToLogin,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Back to Login'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF8B352F),
                      ),
                    ),
                  ),
                  const Text(
                    'Complete Your ZOONL Profile',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF5D302D),
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.user.email ?? 'Email account',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF9D4A42)),
                  ),
                  const SizedBox(height: 22),
                  Center(
                    child: Column(
                      children: [
                        Container(
                          width: 124,
                          height: 124,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF8B352F),
                                Color(0xFFB9674F),
                                Color(0xFF6E342C),
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF9D4A42).withOpacity(.28),
                                blurRadius: 22,
                                spreadRadius: 3,
                              ),
                            ],
                          ),
                          child: CircleAvatar(
                            backgroundColor: const Color(0xFFF3DDD5),
                            backgroundImage: _avatarBytes != null
                                ? MemoryImage(_avatarBytes!)
                                : (existingAvatar != null &&
                                        existingAvatar.startsWith('http')
                                    ? NetworkImage(existingAvatar)
                                    : null) as ImageProvider?,
                            child: _avatarBytes == null &&
                                    (existingAvatar == null ||
                                        !existingAvatar.startsWith('http'))
                                ? const Icon(
                                    Icons.person_rounded,
                                    size: 58,
                                    color: Color(0xFF8B352F),
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _pickAvatar,
                          icon: const Icon(Icons.add_a_photo_outlined),
                          label: Text(
                            _avatarBytes == null
                                ? 'Add Profile Photo (Optional)'
                                : 'Change Profile Photo',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF8B352F),
                            side: const BorderSide(color: Color(0xFFB9674F)),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'You can continue without a photo.',
                          style: TextStyle(color: Color(0xFF8B7772), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _displayName,
                    textCapitalization: TextCapitalization.words,
                    style: const TextStyle(color: Color(0xFF4C302C)),
                    decoration: _decoration('Username / Display Name', Icons.badge_outlined),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _firstName,
                    textCapitalization: TextCapitalization.words,
                    style: const TextStyle(color: Color(0xFF4C302C)),
                    decoration: _decoration('First Name', Icons.person_outline),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _lastName,
                    textCapitalization: TextCapitalization.words,
                    style: const TextStyle(color: Color(0xFF4C302C)),
                    decoration: _decoration('Last Name', Icons.person_outline),
                  ),
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: _saving ? null : _pickCountry,
                    borderRadius: BorderRadius.circular(15),
                    child: InputDecorator(
                      decoration: _decoration('Country', Icons.public).copyWith(
                        suffixIcon: const Icon(
                          Icons.arrow_drop_down,
                          color: Color(0xFF8B352F),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _country.text.isEmpty
                                  ? 'Search and select your country'
                                  : '${_country.text}  ${_callingCode ?? ''}',
                              style: TextStyle(
                                color: _country.text.isEmpty
                                    ? const Color(0xFF9B8A85)
                                    : const Color(0xFF4C302C),
                              ),
                            ),
                          ),
                          if (_detectingCountry)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: ZoonlBrandLoader(strokeWidth: 2),
                            )
                          else
                            const Icon(
                              Icons.search,
                              color: Color(0xFF8B352F),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (_countryError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _countryError!,
                      style: const TextStyle(color: Color(0xFFB42332), fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Country may be detected automatically, or selected manually.',
                          style: TextStyle(color: Color(0xFF8B7772), fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: _saving || _detectingCountry ? null : _detectCountry,
                        child: const Text('Retry detection'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: _saving ? null : _pickDate,
                    child: InputDecorator(
                      decoration: _decoration('Date of Birth', Icons.calendar_today),
                      child: Text(
                        _dateOfBirth.text.isEmpty ? 'Select date' : _dateOfBirth.text,
                        style: TextStyle(
                          color: _dateOfBirth.text.isEmpty
                              ? const Color(0xFF9B8A85)
                              : const Color(0xFF4C302C),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: _gender,
                    dropdownColor: Colors.white,
                    style: const TextStyle(color: Color(0xFF4C302C)),
                    decoration: _decoration('Gender', Icons.person),
                    items: const [
                      DropdownMenuItem(value: 'Male', child: Text('Male')),
                      DropdownMenuItem(value: 'Female', child: Text('Female')),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _gender = value),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _saving ||
                              _country.text.trim().isEmpty ||
                              _countryCode == null ||
                              _countryCode!.isEmpty
                          ? null
                          : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF8B352F),
                        foregroundColor: Colors.white,
                      ),
                      child: _saving
                          ? const ZoonlBrandLoader(color: Colors.white)
                          : const Text(
                              'SAVE PROFILE & CONTINUE',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}