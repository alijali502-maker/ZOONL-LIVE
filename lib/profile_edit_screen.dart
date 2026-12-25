import 'core/zoonl_brand_loader.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/zoonl_theme.dart';

class ProfileEditScreen extends StatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  State<ProfileEditScreen> createState() =>
      _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _bioController = TextEditingController();
  final _countryController = TextEditingController();
  final _avatarController = TextEditingController();
  final _backgroundController = TextEditingController();
  final _userIdController = TextEditingController();
  String? _dateOfBirth;
  String? _accountCreatedAt;

  final SupabaseClient supabase = Supabase.instance.client;

  bool _loading = true;
  bool _saving = false;
  bool _uploadingAvatar = false;
  bool _uploadingBackground = false;

  String _userId = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _avatarController.addListener(_onAvatarChanged);
    _backgroundController.addListener(_onBackgroundChanged);
  }

  void _onAvatarChanged() {
    if (mounted) setState(() {});
  }

  void _onBackgroundChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadProfile() async {
    try {
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('कृपया पहले Login करें।');
      }

      final profile = await supabase
          .from('profiles')
          .select(
            'username, display_name, bio, country, avatar_url, profile_background_url, date_of_birth, created_at',
          )
          .eq('id', user.id)
          .maybeSingle();

      if (profile == null) {
        throw Exception('आपकी Profile अभी उपलब्ध नहीं है।');
      }

      final publicProfile = await supabase
          .from('user_public_profiles')
          .select('zoonl_id')
          .eq('user_id', user.id)
          .maybeSingle();

      _userId = (publicProfile?['zoonl_id'] ?? '').toString();
      _userIdController.text = _userId;
      _dateOfBirth = profile['date_of_birth']?.toString().split('T').first;
      _accountCreatedAt = profile['created_at']?.toString();

      _nameController.text =
          profile['display_name']?.toString() ?? '';

      _bioController.text =
          profile['bio']?.toString() ?? '';

      _countryController.text =
          profile['country']?.toString() ?? '';

      _avatarController.text =
          profile['avatar_url']?.toString() ?? '';
      _backgroundController.text =
          profile['profile_background_url']?.toString() ?? '';
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _pickAndUploadImage({required bool background}) async {
    final user = supabase.auth.currentUser;
    if (user == null) {
      _showUploadMessage('कृपया पहले Login करें।', error: true);
      return;
    }
    if (background ? _uploadingBackground : _uploadingAvatar) return;
    setState(() {
      if (background) {
        _uploadingBackground = true;
      } else {
        _uploadingAvatar = true;
      }
    });
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty || bytes.length > 12 * 1024 * 1024) {
        throw StateError('Image 12 MB से छोटी और सही format में होनी चाहिए।');
      }
      final pickedExtension = picked.name.split('.').last.toLowerCase();
      final extension = pickedExtension == 'png' || pickedExtension == 'webp'
          ? pickedExtension
          : 'jpg';
      final contentType = extension == 'png'
          ? 'image/png'
          : extension == 'webp' ? 'image/webp' : 'image/jpeg';
      final path = user.id + '/profile/' +
          (background ? 'background_' : 'avatar_') +
          DateTime.now().microsecondsSinceEpoch.toString() + '.' + extension;
      await supabase.storage.from('avatars').uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(
          cacheControl: '3600',
          upsert: false,
          contentType: contentType,
        ),
      );
      final publicUrl = supabase.storage.from('avatars').getPublicUrl(path);
      if (background) {
        _backgroundController.text = publicUrl;
      } else {
        _avatarController.text = publicUrl;
      }
      _showUploadMessage(background ? 'Profile background upload हो गया।' : 'Profile photo upload हो गई।');
    } catch (e) {
      _showUploadMessage('Upload नहीं हुआ: $e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          if (background) {
            _uploadingBackground = false;
          } else {
            _uploadingAvatar = false;
          }
        });
      }
    }
  }

  void _showUploadMessage(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        backgroundColor: error ? const Color(0xFFB42332) : const Color(0xFF176B4A),
        behavior: SnackBarBehavior.floating,
      ));
  }

  bool _isValidImageUrl(String value) {
    if (value.isEmpty) return true;

    final uri = Uri.tryParse(value);

    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  Future<void> _saveProfile() async {
    if (_saving) return;

    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();

    setState(() => _saving = true);

    try {
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Login session उपलब्ध नहीं है।');
      }

      final profileChanges = <String, dynamic>{
        'display_name': _nameController.text.trim(),
        'bio': _bioController.text.trim(),
        'avatar_url': _avatarController.text.trim(),
        'profile_background_url': _backgroundController.text.trim().isEmpty ? null : _backgroundController.text.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (_dateOfBirth != null) {
        profileChanges['date_of_birth'] = _dateOfBirth;
      }

      final updatedProfile = await supabase
          .from('profiles')
          .update(profileChanges)
          .eq('id', user.id)
          .select('id')
          .maybeSingle();

      if (updatedProfile == null) {
        throw Exception(
          'Profile अपडेट नहीं हुई। कृपया दोबारा प्रयास करें।',
        );
      }

      await supabase
          .from('user_public_profiles')
          .update({'avatar_url': _avatarController.text.trim()})
          .eq('user_id', user.id);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile सफलतापूर्वक सेव हुई।'),
        ),
      );

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('सेव नहीं हुआ: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  String _formatDateOfBirth(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  Future<void> _pickDateOfBirth() async {
    if (_dateOfBirth != null || _saving) return;
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime(2000, 1, 1),
      firstDate: DateTime(1900, 1, 1),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: 'Choose your date of birth',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _dateOfBirth = '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}';
    });
  }

  Widget _buildDateOfBirthField() {
    final date = DateTime.tryParse(_dateOfBirth ?? '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Date of Birth', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).colorScheme.outline),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            const Icon(Icons.calendar_month_rounded),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                date == null ? 'Not added yet' : _formatDateOfBirth(date),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (date == null)
              TextButton.icon(
                onPressed: _saving ? null : _pickDateOfBirth,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add once'),
              )
            else
              const Tooltip(message: 'Saved once. Date of birth cannot be changed.', child: Icon(Icons.lock_outline_rounded)),
          ]),
        ),
        const SizedBox(height: 5),
        const Text(
          'Private information. Once saved, your date of birth cannot be changed.',
          style: TextStyle(fontSize: 11, color: Colors.grey),
        ),
      ],
    );
  }

  Widget _buildAccountCreatedField() {
    final created = DateTime.tryParse(_accountCreatedAt ?? '')?.toLocal();
    final value = created == null
        ? 'Date unavailable'
        : '${created.day.toString().padLeft(2, '0')}/${created.month.toString().padLeft(2, '0')}/${created.year}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('ZOONL ID Created', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 7),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          const Icon(Icons.event_available_rounded),
          const SizedBox(width: 10),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w700))),
          const Icon(Icons.lock_outline_rounded, size: 17),
        ]),
      ),
      const SizedBox(height: 4),
      const Text('This is the original account creation date and cannot be edited.',
        style: TextStyle(fontSize: 11, color: Colors.grey)),
    ]);
  }

  Widget _buildProfilePhoto() {
    final imageUrl = _avatarController.text.trim();

    return Center(
      child: Column(
        children: [
          CircleAvatar(
            radius: 54,
            backgroundColor: ZoonlTheme.surfaceRaised,
            backgroundImage: _isValidImageUrl(imageUrl) &&
                    imageUrl.isNotEmpty
                ? NetworkImage(imageUrl)
                : null,
            child: !_isValidImageUrl(imageUrl) ||
                    imageUrl.isEmpty
                ? const Icon(
                    Icons.person,
                    size: 55,
                    color: ZoonlTheme.champagne,
                  )
                : null,
            onBackgroundImageError: (_, __) {},
          ),
          const SizedBox(height: 10),
          Text(
            'Profile Photo',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _uploadingAvatar ? null : () => _pickAndUploadImage(background: false),
            icon: _uploadingAvatar
                ? const SizedBox(width: 16, height: 16, child: ZoonlBrandLoader(strokeWidth: 2))
                : const Icon(Icons.upload_rounded),
            label: Text(_uploadingAvatar ? 'Uploading…' : 'Upload Photo'),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileBackground() {
    final url = _backgroundController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Profile Background', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 132,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF4B3D61), Color(0xFF806A98), Color(0xFF3F3455)],
              ),
              image: url.startsWith('http')
                  ? DecorationImage(image: NetworkImage(url), fit: BoxFit.cover)
                  : null,
            ),
            alignment: Alignment.center,
            child: url.startsWith('http')
                ? const SizedBox.shrink()
                : const Text(
                    'No custom background\nStore background will show when equipped',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _uploadingBackground ? null : () => _pickAndUploadImage(background: true),
                icon: _uploadingBackground
                    ? const SizedBox(width: 16, height: 16, child: ZoonlBrandLoader(strokeWidth: 2))
                    : const Icon(Icons.wallpaper_rounded),
                label: Text(_uploadingBackground ? 'Uploading…' : 'Upload Background'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Clear uploaded background and use equipped Store background',
              onPressed: url.isEmpty ? null : () => _backgroundController.clear(),
              icon: const Icon(Icons.clear_rounded),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    String? hint,
    int maxLines = 1,
    int? maxLength,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
    bool readOnly = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 7),
        TextFormField(
          controller: controller,
          readOnly: readOnly,
          maxLines: maxLines,
          maxLength: maxLength,
          keyboardType: keyboardType,
          validator: validator,
          decoration: InputDecoration(
            hintText: hint,
            border: const OutlineInputBorder(),
            enabledBorder: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _avatarController.removeListener(_onAvatarChanged);
    _backgroundController.removeListener(_onBackgroundChanged);

    _nameController.dispose();
    _bioController.dispose();
    _countryController.dispose();
    _avatarController.dispose();
    _backgroundController.dispose();
    _userIdController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: ZoonlBrandLoader(),
        ),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Edit Profile'),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(_error!),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Profile'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _buildProfilePhoto(),

              const SizedBox(height: 25),

              _buildField(
                label: 'ZOONL User ID',
                controller: _userIdController,
                readOnly: true,
              ),

              const SizedBox(height: 16),

              _buildField(
                label: 'Display Name',
                controller: _nameController,
                hint: 'अपना नाम लिखें',
                maxLength: 40,
                validator: (value) {
                  if (value == null ||
                      value.trim().isEmpty) {
                    return 'नाम जरूरी है।';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 12),

              _buildField(
                label: 'Country',
                controller: _countryController,
                hint: 'अपना देश लिखें',
                maxLength: 80,
                readOnly: true,
                validator: (value) {
                  if (value == null ||
                      value.trim().isEmpty) {
                    return 'Country जरूरी है।';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 12),

              _buildDateOfBirthField(),

              const SizedBox(height: 12),

              _buildAccountCreatedField(),

              const SizedBox(height: 12),

              _buildField(
                label: 'Bio',
                controller: _bioController,
                hint: 'अपने बारे में लिखें',
                maxLength: 300,
                maxLines: 4,
              ),

              const SizedBox(height: 12),

              _buildField(
                label: 'Profile Photo URL',
                controller: _avatarController,
                hint: 'https://...',
                keyboardType: TextInputType.url,
                validator: (value) {
                  if (!_isValidImageUrl(
                    value?.trim() ?? '',
                  )) {
                    return 'सही Image URL डालें।';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 16),

              _buildField(
                label: 'Profile Background URL (optional)',
                controller: _backgroundController,
                hint: 'https://...',
                keyboardType: TextInputType.url,
                validator: (value) {
                  if (!_isValidImageUrl(value?.trim() ?? '')) {
                    return 'सही Background URL डालें।';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 10),
              _buildProfileBackground(),

              const SizedBox(height: 24),

              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: _saving ? null : _saveProfile,
                  child: _saving
                      ? const SizedBox(
                          height: 23,
                          width: 23,
                          child: ZoonlBrandLoader(
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Save Profile',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
