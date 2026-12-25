import 'core/zoonl_brand_loader.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:country_picker/country_picker.dart';
import 'auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

class LoginScreen extends StatefulWidget {
  final VoidCallback? onAuthenticated;
  final VoidCallback? onTestMode;
  final bool enableCountryDetection;
  final bool enableRemoteLoginAssets;

  const LoginScreen({
    super.key,
    this.onAuthenticated,
    this.onTestMode,
    this.enableCountryDetection = true,
    this.enableRemoteLoginAssets = true,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with WidgetsBindingObserver {
  // IMPORTANT: यह deep link आपके app के setup से मेल खाना चाहिए
  // (AndroidManifest / Info.plist) और Supabase Dashboard ->
  // Authentication -> URL Configuration -> Redirect URLs में add होना चाहिए।
  static const String _mobileRedirect = AuthService.mobileRedirectUri;

  String? get _redirectTo => kIsWeb ? null : _mobileRedirect;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enableCountryDetection) _detectCountryForPhone();
  }

  Future<void> _detectCountryForPhone() async {
    try {
      final response = await _supabase.functions.invoke('zoonl-detect-country');
      final payload = response.data;
      if (payload is! Map) return;
      final code = payload['country_code']?.toString().trim().toUpperCase() ?? '';
      final country = CountryParser.tryParseCountryCode(code);
      if (country == null || !mounted) return;
      setState(() {
        _selectedCountry = country;
        _countryIsoCode = country.countryCode;
        _country.text = country.name;
        _countryCode.text = '+${country.phoneCode}';
        _countryAutoDetected = true;
      });
    } catch (_) {
      // Keep the country picker available when IP-based detection is unavailable.
    }
  }

  void _chooseCountry() {
    if (_register && _countryAutoDetected) {
      _show('Your detected country is locked for this new account.');
      return;
    }
    showCountryPicker(
      context: context,
      showPhoneCode: true,
      favorite: const ['AE', 'IN', 'PK', 'GB', 'US'],
      onSelect: (country) {
        setState(() {
          _selectedCountry = country;
          _countryIsoCode = country.countryCode;
          _country.text = country.name;
          _countryCode.text = '+${country.phoneCode}';
        });
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_oauthWaitingForReturn) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _oauthLeftApp = true;
      return;
    }
    if (state == AppLifecycleState.resumed && _oauthLeftApp) {
      _oauthWaitingForReturn = false;
      _oauthLeftApp = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _displayName = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _country = TextEditingController();
  final _dateOfBirth = TextEditingController();
  String? _gender;
  String _countryIsoCode = 'AE';
  bool _countryAutoDetected = false;
  Country _selectedCountry = CountryParser.parseCountryCode('AE');
  OtpChannel _phoneChannel = OtpChannel.sms;
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _countryCode = TextEditingController(text: '+971');

  final _formKey = GlobalKey<FormState>();
  final _supabase = Supabase.instance.client;

  bool _loading = false;
  bool _register = false;
  bool _hidePassword = true;
  bool _phoneMode = false;
  bool _otpSent = false;
  bool _oauthWaitingForReturn = false;
  bool _oauthLeftApp = false;

  String get _normalizedCountryCode {
    final code = _countryCode.text.trim().replaceAll(' ', '');
    if (code.isEmpty || code.startsWith('+')) return code;
    return '+$code';
  }

  String get _normalizedPhone {
    var number = _phone.text.trim().replaceAll(RegExp(r'[\s-]'), '');
    if (number.startsWith('0')) {
      number = number.substring(1);
    }
    return number;
  }

  String get _fullPhone =>
      '$_normalizedCountryCode$_normalizedPhone';

  bool get _validPhone =>
      RegExp(r'^\+[1-9][0-9]{0,2}$').hasMatch(_normalizedCountryCode) &&
      RegExp(r'^[0-9]{6,15}$').hasMatch(_normalizedPhone);

  bool _validateRegistrationDetails() {
    if (!_register) return true;
    if (_displayName.text.trim().isEmpty) {
      _show('Username / Display Name भरें।');
      return false;
    }
    if (_firstName.text.trim().isEmpty) {
      _show('First Name भरें।');
      return false;
    }
    if (_lastName.text.trim().isEmpty) {
      _show('Last Name भरें।');
      return false;
    }
    if (_country.text.trim().isEmpty || _countryIsoCode.isEmpty) {
      _show('Country select होने का इंतज़ार करें या country चुनें।');
      return false;
    }
    if (_dateOfBirth.text.isEmpty) {
      _show('Date of Birth चुनें।');
      return false;
    }
    if (_gender != 'Male' && _gender != 'Female') {
      _show('Gender चुनें।');
      return false;
    }
    return true;
  }

  Map<String, dynamic> _registrationMetadata() {
    final displayName = _displayName.text.trim();
    final firstName = _firstName.text.trim();
    final lastName = _lastName.text.trim();
    return {
      if (displayName.isNotEmpty) 'display_name': displayName,
      if (firstName.isNotEmpty) 'first_name': firstName,
      if (lastName.isNotEmpty) 'last_name': lastName,
      if (_register) ...{
        'country': _selectedCountry.name,
        'country_code': _countryIsoCode,
        'calling_code': _normalizedCountryCode,
        'date_of_birth': _dateOfBirth.text,
        'gender': _gender,
      },
    };
  }

  Future<void> _pickDateOfBirth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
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

  Widget _registrationFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _displayName,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(color: Color(0xFF2D2140)),
          decoration: _input('Username / Display Name', Icons.badge_outlined),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _firstName,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(color: Color(0xFF2D2140)),
          decoration: _input('First Name', Icons.person_outline),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _lastName,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(color: Color(0xFF2D2140)),
          decoration: _input('Last Name', Icons.person_outline),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: _loading ? null : _pickDateOfBirth,
          borderRadius: BorderRadius.circular(15),
          child: InputDecorator(
            decoration: _input('Date of Birth', Icons.calendar_today),
            child: Text(
              _dateOfBirth.text.isEmpty ? 'Select date' : _dateOfBirth.text,
              style: TextStyle(
                color: _dateOfBirth.text.isEmpty
                    ? const Color(0xFF8A7B99)
                    : const Color(0xFF2D2140),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _gender,
          dropdownColor: const Color(0xFFFFFFFF),
          style: const TextStyle(color: Color(0xFF2D2140)),
          decoration: _input('Gender', Icons.person),
          items: const [
            DropdownMenuItem(value: 'Male', child: Text('Male')),
            DropdownMenuItem(value: 'Female', child: Text('Female')),
          ],
          onChanged: _loading ? null : (value) => setState(() => _gender = value),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  void _show(String text) {
    if (!mounted) return;
    final lower = text.toLowerCase();
    final isError = lower.contains('सही नहीं') || lower.contains('नहीं हुआ') ||
        lower.contains('नहीं जा') || lower.contains('पूरा नहीं') ||
        lower.contains('failed') || lower.contains('error') ||
        lower.contains('invalid') || lower.contains('not found') ||
        lower.contains('disabled') || lower.contains('required') ||
        lower.contains('जाँचें') || lower.contains('भरें') ||
        lower.contains('चुनें') || lower.contains('पहले');
    final isSuccess = lower.contains('सफल') || lower.contains('success') ||
        lower.contains('भेजने का अनुरोध सफल');
    final background = isError
        ? const Color(0xFFB42332)
        : isSuccess
            ? const Color(0xFF176B4A)
            : const Color(0xFF244B72);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          backgroundColor: background,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
  }

  void _authenticated() {
    if (mounted) widget.onAuthenticated?.call();
  }

  Future<void> _submit() async {
    if (_loading || !_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() => _loading = true);

    try {
      final email = _email.text.trim().toLowerCase();
      final password = _password.text;
      if (_register && password != _confirmPassword.text) {
        _show('दोनों Password एक जैसे होने चाहिए।');
        return;
      }

      if (_register) {
        final result = await _supabase.auth.signUp(
          email: email,
          password: password,
          emailRedirectTo: _redirectTo,
        );

        if (!mounted) return;

        if (result.session == null) {
          _show('Registration सफल। पहले Email verification करें।');
        } else {
          _show('Account सफलतापूर्वक बन गया।');
          _authenticated();
        }
      } else {
        await _supabase.auth.signInWithPassword(
          email: email,
          password: password,
        );

        if (!mounted) return;
        _show('Login सफल हुआ।');
        _authenticated();
      }
    } on AuthException catch (error) {
      final message = error.message.toLowerCase();

      if (message.contains('signups not allowed') ||
          message.contains('signup is disabled') ||
          message.contains('signups are disabled')) {
        _show(
          'Supabase Auth में नए अकाउंट बनाने की अनुमति बंद है। '
          'मौजूदा अकाउंट Login कर सकते हैं; नए ID के लिए Auth signup '
          'अनुमति चालू होना जरूरी है।',
        );
      } else if (message.contains('already registered') ||
          message.contains('user already exists') ||
          message.contains('already been registered')) {
        _show('यह Email पहले से registered है। Login करें।');
      } else if (message.contains('invalid login credentials')) {
        _show('Email या Password सही नहीं है।');
      } else if (message.contains('email not confirmed')) {
        _show('पहले Email verification link खोलें।');
      } else {
        _show(error.message);
      }
    } catch (error) {
      _show('अनुरोध पूरा नहीं हुआ: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendPhoneOtp() async {
    if (_loading) return;

    if (!_validateRegistrationDetails()) return;

    if (!_validPhone) {
      _show('सही Country Code और Mobile Number भरें।');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _loading = true);

    try {
      await _supabase.auth.signInWithOtp(
        phone: _fullPhone,
        shouldCreateUser: _register,
        channel: _phoneChannel,
        data: _registrationMetadata(),
      );

      if (!mounted) return;
      setState(() => _otpSent = true);
      _show(_phoneChannel == OtpChannel.whatsapp
          ? 'WhatsApp OTP भेजा गया। अपना WhatsApp जाँचें।'
          : 'SMS OTP भेजा गया। अपना SMS जाँचें।');
    } on AuthException catch (error) {
      final message = error.message.toLowerCase();

      if (message.contains('signups not allowed') ||
          message.contains('signup is disabled') ||
          message.contains('signups are disabled')) {
        _show(
          'Supabase Auth में नए अकाउंट बनाने की अनुमति बंद है। '
          'नया Phone ID बनाने के लिए Auth signup अनुमति चालू होना जरूरी है।',
        );
      } else if (message.contains('user not found')) {
        _show('यह Number registered नहीं है। पहले Account बनाएँ।');
      } else {
        _show(error.message);
      }
    } catch (error) {
      _show('OTP भेजा नहीं जा सका: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyPhoneOtp() async {
    if (_loading) return;

    final token = _otp.text.trim();

    if (!_validPhone ||
        !RegExp(r'^[0-9]{4,8}$').hasMatch(token)) {
      _show('Mobile Number और OTP दोबारा जाँचें।');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _loading = true);

    try {
      await _supabase.auth.verifyOTP(
        phone: _fullPhone,
        token: token,
        type: OtpType.sms,
      );

      if (!mounted) return;
      _show('Mobile Number Verification सफल हुआ।');
      _authenticated();
    } on AuthException catch (error) {
      _show(error.message);
    } catch (error) {
      _show('OTP Verification पूरा नहीं हुआ: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _socialLogin(OAuthProvider provider) async {
    if (_loading || _oauthWaitingForReturn) return;

    setState(() => _loading = true);
    var launched = false;
    try {
      launched = await _supabase.auth.signInWithOAuth(
        provider,
        redirectTo: _redirectTo,
        authScreenLaunchMode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
      );

      if (!launched) {
        final providerName = provider == OAuthProvider.google ? 'Google' : 'Facebook';
        _show('$providerName sign-in page नहीं खुला। Internet और provider settings जाँचें।');
      } else if (!kIsWeb) {
        // Keep the button locked while the external browser owns the OAuth flow.
        // Re-enable it only after Android returns to this app.
        _oauthWaitingForReturn = true;
        _oauthLeftApp = false;
      }
    } on AuthException catch (error) {
      _show(error.message);
    } catch (error) {
      _show('Social Login पूरा नहीं हुआ: $error');
    } finally {
      if (mounted && !launched) setState(() => _loading = false);
    }
  }

  Future<void> _forgotPassword() async {
    if (_loading) return;

    final email = _email.text.trim().toLowerCase();

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _show('पहले सही Email Address भरें।');
      return;
    }

    setState(() => _loading = true);
    try {
      await _supabase.auth.resetPasswordForEmail(
        email,
        redirectTo: _redirectTo,
      );
      if (!mounted) return;
      _show('Password reset link के लिए Email जाँचें।');
    } on AuthException catch (error) {
      _show(error.message);
    } catch (error) {
      _show('Password reset पूरा नहीं हुआ: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  InputDecoration _input(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Color(0xFF57486B), fontWeight: FontWeight.w600),
      prefixIcon: Icon(icon, color: const Color(0xFF8B5CF6)),
      filled: true,
      fillColor: const Color(0xFFF7F2FF),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: Color(0xFFFFFFFF)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(
          color: Color(0xFF35C6D0),
          width: 1.4,
        ),
      ),
    );
  }

  Widget _socialButton(
    String title,
    IconData icon,
    OAuthProvider provider,
  ) {
    return OutlinedButton.icon(
      onPressed: _loading ? null : () => _socialLogin(provider),
      icon: Icon(icon),
      label: Text(title),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Color(0xFFDCCFF4)),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }


  Widget _authProviderRow() {
    ButtonStyle style(Color foreground) => OutlinedButton.styleFrom(
      foregroundColor: foreground,
      backgroundColor: const Color(0xF7FFFFFF),
      side: const BorderSide(color: Color(0xFFE5E7EB)),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
    );
    return Row(
      children: [
        Expanded(child: OutlinedButton(
          onPressed: _loading ? null : () => _socialLogin(OAuthProvider.google),
          style: style(const Color(0xFF263238)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            ShaderMask(
              shaderCallback: (bounds) => LinearGradient(
                colors: [Color(0xFF4285F4), Color(0xFF34A853), Color(0xFFFBBC05), Color(0xFFEA4335)],
              ).createShader(bounds),
              child: Text('G', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
            ),
            SizedBox(width: 5),
            Text('Google', maxLines: 1),
          ]),
        )),
        const SizedBox(width: 6),
        Expanded(child: OutlinedButton.icon(
          onPressed: _loading ? null : () => _socialLogin(OAuthProvider.facebook),
          icon: const Icon(Icons.facebook, size: 18, color: Color(0xFF1877F2)),
          label: const Text('Facebook', maxLines: 1),
          style: style(const Color(0xFF263238)),
        )),
        const SizedBox(width: 6),
        Expanded(child: OutlinedButton(
          onPressed: _loading ? null : () {
            setState(() {
              _phoneMode = true;
              _phoneChannel = OtpChannel.whatsapp;
              _otpSent = false;
            });
          },
          style: style(const Color(0xFF176B3A)),
          child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.chat_rounded, size: 16, color: Color(0xFF25D366)),
            SizedBox(width: 4),
            Text('WhatsApp', maxLines: 1),
          ]),
        )),
      ],
    );
  }

  Widget _methodSelector() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _loading ? null : () => setState(() => _phoneMode = false),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: !_phoneMode ? const Color(0xFF684B91) : Colors.transparent,
              side: const BorderSide(color: Color(0xFFDCCFF4)),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            child: const Text('Email'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton(
            onPressed: _loading ? null : () => setState(() => _phoneMode = true),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: _phoneMode ? const Color(0xFF684B91) : Colors.transparent,
              side: const BorderSide(color: Color(0xFFDCCFF4)),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            child: const Text('Mobile'),
          ),
        ),
      ],
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.7)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _emailForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            style: const TextStyle(color: Color(0xFF2D2140)),
            decoration: _input('Email Address', Icons.email_outlined),
            validator: (value) {
              final email = (value ?? '').trim();
              return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                      .hasMatch(email)
                  ? null
                  : 'सही Email Address भरें';
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _password,
            obscureText: _hidePassword,
            autofillHints: _register
                ? const [AutofillHints.newPassword]
                : const [AutofillHints.password],
            style: const TextStyle(color: Color(0xFF2D2140)),
            decoration: _input('Password', Icons.lock_outline).copyWith(
              suffixIcon: IconButton(
                onPressed: () {
                  setState(() => _hidePassword = !_hidePassword);
                },
                icon: Icon(
                  _hidePassword
                      ? Icons.visibility_off
                      : Icons.visibility,
                  color: const Color(0xFF5D477C),
                ),
              ),
            ),
            validator: (value) => (value ?? '').length >= 6
                ? null
                : 'Password कम से कम 6 characters का रखें',
          ),
          if (_register) ...[
            const SizedBox(height: 14),
            TextFormField(
              controller: _confirmPassword,
              obscureText: _hidePassword,
              autofillHints: const [AutofillHints.newPassword],
              style: const TextStyle(color: Color(0xFF2D2140)),
              decoration: _input('Confirm Password', Icons.lock_reset_rounded),
              validator: (value) => (value ?? '').isNotEmpty
                  ? ((value ?? '') == _password.text ? null : 'Password match नहीं हुआ')
                  : 'Password दोबारा भरें',
            ),
          ],
          if (!_register)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _loading ? null : _forgotPassword,
                child: const Text(
                  'Forgot password?',
                  style: TextStyle(color: Color(0xFF79D7C8)),
                ),
              ),
            ),
          const SizedBox(height: 12),
          _primaryButton(
            _register ? 'CREATE ACCOUNT' : 'LOGIN',
            _submit,
          ),
        ],
      ),
    );
  }

  Widget _phoneForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_otpSent) ...[
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Text('SMS OTP'),
                  selected: _phoneChannel == OtpChannel.sms,
                  onSelected: _loading
                      ? null
                      : (_) => setState(() => _phoneChannel = OtpChannel.sms),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ChoiceChip(
                  label: const Text('WhatsApp OTP'),
                  selected: _phoneChannel == OtpChannel.whatsapp,
                  onSelected: _loading
                      ? null
                      : (_) => setState(() => _phoneChannel = OtpChannel.whatsapp),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_register) _registrationFields(),
          Row(
            children: [
              SizedBox(
                width: 124,
                height: 56,
                child: OutlinedButton(
                  onPressed: _loading || (_register && _countryAutoDetected)
                      ? null
                      : _chooseCountry,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF2D2140),
                    backgroundColor: const Color(0xFFF7F2FF),
                    side: const BorderSide(color: Color(0xFFDCCFF4)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: FittedBox(
                    child: Row(
                      children: [
                        Text(_selectedCountry.flagEmoji),
                        const SizedBox(width: 5),
                        Text('+${_selectedCountry.phoneCode}'),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  style: const TextStyle(color: Color(0xFF2D2140)),
                  decoration: _input('Mobile Number', Icons.phone_android),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Detected country: ${_selectedCountry.name}',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 18),
          _primaryButton('SEND OTP', _sendPhoneOtp),
        ] else ...[
          Text(
            'OTP sent to $_fullPhone via ${_phoneChannel == OtpChannel.whatsapp ? 'WhatsApp' : 'SMS'}',
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 15),
          TextField(
            controller: _otp,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: Color(0xFF2D2140)),
            decoration: _input('Enter OTP', Icons.password),
          ),
          const SizedBox(height: 15),
          _primaryButton('VERIFY OTP', _verifyPhoneOtp),
          TextButton(
            onPressed: _loading
                ? null
                : () {
                    setState(() {
                      _otpSent = false;
                      _otp.clear();
                    });
                  },
            child: const Text(
              'Change Number',
              style: TextStyle(color: Color(0xFF79D7C8)),
            ),
          ),
          TextButton(
            onPressed: _loading ? null : _sendPhoneOtp,
            child: const Text(
              'Resend OTP',
              style: TextStyle(color: Color(0xFF79D7C8)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _primaryButton(String label, VoidCallback action) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 228),
        child: SizedBox(
          height: 54,
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _loading ? null : action,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF684B91),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFF0C5FF), width: 1.5),
              ),
              elevation: 7,
              shadowColor: const Color(0x887D58B4),
            ),
            child: _loading
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: ZoonlBrandLoader(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      if (widget.enableRemoteLoginAssets)
                        Image.network(
                          'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796890852518.png',
                          width: 214,
                          height: 48,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      Text(label, style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                        shadows: [Shadow(color: Color(0xAA321044), blurRadius: 8)],
                      )),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _displayName.dispose();
    _firstName.dispose();
    _lastName.dispose();
    _country.dispose();
    _dateOfBirth.dispose();
    _phone.dispose();
    _otp.dispose();
    _countryCode.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF171022),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.enableRemoteLoginAssets)
            Image.network(
              'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/Login%20profile/1797339966720.jpg',
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF171022)),
            )
          else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF21162F), Color(0xFF3C2856), Color(0xFF172D3B)],
                ),
              ),
            ),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x110A0712), Color(0x660A0712)],
                    stops: [0.38, 0.62, 1],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.onTestMode != null) ...[
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 50,
                            child: OutlinedButton.icon(
                              onPressed: _loading ? null : widget.onTestMode,
                              icon: const Icon(Icons.science_outlined),
                              label: const Text(
                                'OPEN TEST MODE',
                                style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.0),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFFE3A3),
                                backgroundColor: const Color(0x662D1C45),
                                side: const BorderSide(color: Color(0xFFFFD98A), width: 1.4),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Local preview only • no Supabase login • no real payments or broadcasts',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white70, fontSize: 10, height: 1.3),
                          ),
                        ],
                        _authProviderRow(),
                        const SizedBox(height: 10),
                        _methodSelector(),
                        const SizedBox(height: 12),
                        if (_phoneMode) _phoneForm() else _emailForm(),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _loading
                              ? null
                              : () {
                                  setState(() {
                                    _register = !_register;
                                    _password.clear();
                                    _confirmPassword.clear();
                                    _otp.clear();
                                    _otpSent = false;
                                  });
                                },
                          child: Text(
                            _register
                                ? 'Already have an account? Sign in'
                                : 'New here? Create an account',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFF7DE4DA), fontWeight: FontWeight.w800),
                          ),
                        ),
                        const Text(
                          'Your permanent ZOONL ID is assigned by the secure registration system.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70, fontSize: 10, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Custom illustrated ZOONL LIVE emblem.
class ZoonlLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const gold = Color(0xFF9B72E8);
    const purple = Color(0xFF35C6D0);
    const pink = Color(0xFF35C6D0);

    final glow = Paint()
      ..color = purple.withOpacity(0.24)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28);

    canvas.drawCircle(center, 82, glow);

    final outer = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..shader = const LinearGradient(
        colors: [
          Color(0xFFFFE7A5),
          Color(0xFF35C6D0),
          Color(0xFF35C6D0),
          Color(0xFFFFE7A5),
        ],
      ).createShader(
        Rect.fromCircle(center: center, radius: 78),
      );

    canvas.drawCircle(center, 77, outer);

    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = gold.withOpacity(0.7);

    canvas.drawCircle(center, 68, inner);

    // Crown above the Z.
    final crownPath = Path()
      ..moveTo(center.dx - 38, center.dy - 53)
      ..lineTo(center.dx - 43, center.dy - 78)
      ..lineTo(center.dx - 20, center.dy - 64)
      ..lineTo(center.dx, center.dy - 88)
      ..lineTo(center.dx + 20, center.dy - 64)
      ..lineTo(center.dx + 43, center.dy - 78)
      ..lineTo(center.dx + 38, center.dy - 53)
      ..close();

    final crownPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFFFF0B5),
          Color(0xFFE6B957),
          Color(0xFF9D5B19),
        ],
      ).createShader(
        Rect.fromLTWH(
          center.dx - 45,
          center.dy - 90,
          90,
          40,
        ),
      );

    canvas.drawPath(crownPath, crownPaint);

    final crownLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = const Color(0xFFFFF0C0);

    canvas.drawPath(crownPath, crownLine);

    // Large stylized Z.
    final zPath = Path()
      ..moveTo(center.dx - 36, center.dy - 35)
      ..lineTo(center.dx + 35, center.dy - 35)
      ..lineTo(center.dx - 32, center.dy + 31)
      ..lineTo(center.dx + 37, center.dy + 31);

    final zPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFFF0B5),
          Color(0xFFFFD05A),
          Color(0xFF35C6D0),
          Color(0xFF35C6D0),
        ],
      ).createShader(
        Rect.fromCenter(
          center: center,
          width: 90,
          height: 90,
        ),
      );

    canvas.drawPath(zPath, zPaint);

    // Broadcast signal arcs.
    for (int i = 0; i < 3; i++) {
      final signalPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = pink.withOpacity(1 - i * 0.22);

      final radius = 47.0 + i * 10;
      canvas.drawArc(
        Rect.fromCircle(
          center: Offset(center.dx + 47, center.dy - 20),
          radius: radius,
        ),
        -0.8,
        1.0,
        false,
        signalPaint,
      );
    }

    // Small decorative stars.
    final starPaint = Paint()..color = gold;
    final points = [
      Offset(center.dx - 65, center.dy - 12),
      Offset(center.dx + 62, center.dy + 43),
      Offset(center.dx - 50, center.dy + 51),
      Offset(center.dx + 10, center.dy - 96),
    ];

    for (final point in points) {
      canvas.drawCircle(point, 2.5, starPaint);
      canvas.drawLine(
        Offset(point.dx - 5, point.dy),
        Offset(point.dx + 5, point.dy),
        starPaint,
      );
      canvas.drawLine(
        Offset(point.dx, point.dy - 5),
        Offset(point.dx, point.dy + 5),
        starPaint,
      );
    }

    // Small central jewel on the crown.
    final jewel = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFFFFB5E8),
          Color(0xFF35C6D0),
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(center.dx, center.dy - 67),
          radius: 7,
        ),
      );

    canvas.drawCircle(
      Offset(center.dx, center.dy - 67),
      6,
      jewel,
    );
  }

  @override
  bool shouldRepaint(covariant ZoonlLogoPainter oldDelegate) => false;
}
