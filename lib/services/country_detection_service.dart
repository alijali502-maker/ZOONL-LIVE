import 'dart:async';
import 'dart:convert';
import 'dart:io';

class DetectedCountry {
  const DetectedCountry({
    required this.name,
    required this.code,
    required this.callingCode,
  });

  final String name;
  final String code;
  final String callingCode;
}

class CountryDetectionService {
  static Future<DetectedCountry> detect() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(Uri.https('ipwho.is', '/'))
          .timeout(const Duration(seconds: 9));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 9));
      if (response.statusCode != HttpStatus.ok) {
        throw const HttpException('Country detection service unavailable.');
      }
      final body = await response.transform(utf8.decoder).join()
          .timeout(const Duration(seconds: 8));
      final data = jsonDecode(body);
      if (data is! Map<String, dynamic> || data['success'] != true) {
        throw const FormatException('Could not detect the country from this network.');
      }
      final name = (data['country'] ?? '').toString().trim();
      final code = (data['country_code'] ?? '').toString().trim().toUpperCase();
      var callingCode = (data['calling_code'] ?? '').toString().trim();
      if (callingCode.isNotEmpty && !callingCode.startsWith('+')) {
        callingCode = '+$callingCode';
      }
      if (name.isEmpty ||
          !RegExp(r'^[A-Z]{2}$').hasMatch(code) ||
          !RegExp(r'^\+[1-9][0-9]{0,2}$').hasMatch(callingCode)) {
        throw const FormatException('Country information was incomplete.');
      }
      return DetectedCountry(name: name, code: code, callingCode: callingCode);
    } on TimeoutException {
      throw const HttpException('Country detection timed out. Check your internet and retry.');
    } finally {
      client.close(force: true);
    }
  }
}
