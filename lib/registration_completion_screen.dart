import 'package:flutter/material.dart';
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
  late final TextEditingController _name;
  late final TextEditingController _country;
  late final TextEditingController _dateOfBirth;
  String? _gender;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final metadata = widget.user.userMetadata ?? <String, dynamic>{};
    _name = TextEditingController(
      text: (widget.initialProfile['display_name'] ??
              metadata['full_name'] ??
              metadata['name'] ??
              widget.user.email?.split('@').first ??
              '')
          .toString(),
    );
    _country = TextEditingController(
      text: (widget.initialProfile['country'] ?? metadata['country'] ?? '')
          .toString(),
    );
    _dateOfBirth = TextEditingController(
      text: (widget.initialProfile['date_of_birth'] ??
              metadata['date_of_birth'] ?? '')
          .toString(),
    );
    final existingGender =
        (widget.initialProfile['gender'] ?? metadata['gender'])?.toString();
    if (existingGender == 'Male' || existingGender == 'Female') {
      _gender = existingGender;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _country.dispose();
    _dateOfBirth.dispose();
    super.dispose();
  }

  InputDecoration _decoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: const Color(0xFFD6B46A)),
      filled: true,
      fillColor: const Color(0xFF101923),
      labelStyle: const TextStyle(color: Colors.white70),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF354653)),
      ),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = DateTime.tryParse(_dateOfBirth.text);
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(now.year - 18, now.month, now.day),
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

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty ||
        _country.text.trim().isEmpty ||
        _dateOfBirth.text.isEmpty ||
        (_gender != 'Male' && _gender != 'Female')) {
      _show('Name, Country, Date of Birth और Gender पूरा भरें।');
      return;
    }

    setState(() => _saving = true);
    try {
      final savedProfile = await Supabase.instance.client
          .from('profiles')
          .update({
            'display_name': _name.text.trim(),
            'country': _country.text.trim(),
            'date_of_birth': _dateOfBirth.text,
            'gender': _gender,
            'registration_completed': true,
          })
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
      _show('Registration save नहीं हुई: ${error.message}');
    } catch (error) {
      _show('Registration save नहीं हुई: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080D14),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.verified_user_rounded,
                    color: Color(0xFFFFD982),
                    size: 54,
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Complete Your ZOONL Registration',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFFFE6A8),
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.user.email ?? 'Google account connected',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white60),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    style: const TextStyle(color: Colors.white),
                    decoration: _decoration('Full Name', Icons.person_outline),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _country,
                    textCapitalization: TextCapitalization.words,
                    style: const TextStyle(color: Colors.white),
                    decoration: _decoration('Country', Icons.public),
                  ),
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: _saving ? null : _pickDate,
                    child: InputDecorator(
                      decoration: _decoration(
                        'Date of Birth',
                        Icons.calendar_today,
                      ),
                      child: Text(
                        _dateOfBirth.text.isEmpty
                            ? 'Select date'
                            : _dateOfBirth.text,
                        style: TextStyle(
                          color: _dateOfBirth.text.isEmpty
                              ? Colors.white54
                              : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: _gender,
                    dropdownColor: const Color(0xFF17232E),
                    style: const TextStyle(color: Colors.white),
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
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD6B46A),
                        foregroundColor: const Color(0xFF101923),
                      ),
                      child: _saving
                          ? const CircularProgressIndicator()
                          : const Text(
                              'COMPLETE REGISTRATION',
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
