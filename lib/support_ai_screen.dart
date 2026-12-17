import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

class ZoonlSupportAiScreen extends StatefulWidget {
  const ZoonlSupportAiScreen({
    super.key,
    this.supportEmail = '',
    this.supportContact = '',
    this.hostingEmail = '',
    this.hostingContact = '',
  });

  final String supportEmail;
  final String supportContact;
  final String hostingEmail;
  final String hostingContact;

  @override
  State<ZoonlSupportAiScreen> createState() => _ZoonlSupportAiScreenState();
}

class _ZoonlSupportAiScreenState extends State<ZoonlSupportAiScreen> {
  final FlutterTts _tts = FlutterTts();
  final TextEditingController _question = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_SupportMessage> _messages = <_SupportMessage>[];
  String _language = 'ur';
  bool _voiceReady = false;
  bool _speaking = false;
  bool _busy = false;

  bool get _urdu => _language == 'ur';
  TextDirection get _direction => _urdu ? TextDirection.rtl : TextDirection.ltr;

  @override
  void initState() {
    super.initState();
    _messages.add(_SupportMessage(
      question: '',
      answer: 'Zoonl, welcome to Zoonl Live. السلام علیکم! خوش آمدید۔ میں ZOONL AI Support ہوں۔ آپ مجھ سے ایپ کے کسی بھی فیچر، رجسٹریشن، Top Up، Live، Calls یا کسی مسئلے کے بارے میں پوچھ سکتے ہیں۔\n\nالسلام علیکم! ZOONL LIVE میں آپ کو خوش آمدید۔ اللہ کرے آپ کا دن اچھا گزرے۔ بتائیے، میں آپ کی کیا مدد کر سکتی ہوں؟',
      language: _language,
    ));
    _initVoice();
  }

  @override
  void dispose() {
    _tts.stop();
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _answerFor(String raw) {
    final q = raw.toLowerCase().trim();
    final topics = <_SupportTopic>[
      _SupportTopic(
        keys: ['host registration', 'host register', 'become a host', 'hosting', 'host portal', 'ہوسٹ رجسٹریشن', 'ہوسٹنگ', 'میزبان'],
        en: 'You can apply for Host registration in either of two supported ways: Self Registration, or through an Official Host Agency. Both are valid application routes. Choose the one that suits you and follow the instructions shown in the app. To start, open your Main Profile and tap Host Portal. You will find the registration process and its current requirements there. If you choose an agency, contact only an agency listed in the app’s Official Agency section. Never pay an outside person who is not shown by the app.',
        ur: 'آپ Host Registration کے لیے دو طریقوں میں سے کسی ایک کو منتخب کر سکتے ہیں: Self Registration یا Official Host Agency کے ذریعے رجسٹریشن۔ دونوں درست طریقے ہیں۔ جو طریقہ آپ کے لیے مناسب ہو اسے منتخب کریں اور ایپ میں دی گئی ہدایات پر عمل کریں۔ شروع کرنے کے لیے Main Profile کھولیں اور Host Portal پر جائیں۔ وہاں رجسٹریشن کا طریقہ اور موجودہ شرائط موجود ہیں۔ اگر Agency منتخب کریں تو صرف ایپ کے Official Agency حصے میں دکھائی گئی Agency سے رابطہ کریں۔ ایپ سے باہر کسی غیر متعلقہ شخص کو رقم نہ دیں۔',
      ),

      _SupportTopic(
        keys: ['withdraw', 'withdrawal', 'cash out', 'cashout', 'payout', 'رقم نکال', 'پیسے نکال', 'ودڈرال', 'کیش آؤٹ'],
        en: 'ZOONL LIVE Cash Out has two separate steps. First, eligible Diamonds can be converted into the selected currency wallet. That conversion does not itself send money to a bank or payment provider. A final withdrawal request is then submitted from the wallet. The current Cash Out screen states that eligibility requires approved 18+ ID verification and either Owner-approved Host registration or approved Host Agency ownership. The minimum is USD 50 equivalent, a 1% withdrawal fee applies, and the displayed processing target is within 24 hours. Requests remain pending Owner review and are not marked paid until the payout is actually completed. Your live eligibility and amounts are checked by the server.',
        ur: 'ZOONL LIVE میں Cash Out کے دو الگ مرحلے ہیں۔ پہلے اہل Diamonds کو منتخب کرنسی والے Wallet میں تبدیل کیا جاتا ہے۔ یہ تبدیلی خود بخود بینک میں رقم نہیں بھیجتی۔ اس کے بعد Wallet سے اصل Withdrawal Request جمع ہوتی ہے۔ موجودہ Cash Out اسکرین کے مطابق اس کے لیے منظور شدہ 18+ شناختی تصدیق اور Owner سے منظور شدہ Host رجسٹریشن یا منظور شدہ Host Agency کی ملکیت ضروری ہے۔ کم از کم حد 50 امریکی ڈالر کے برابر ہے، Withdrawal پر 1% فیس ہے، اور دکھایا گیا پروسیسنگ ہدف 24 گھنٹے کے اندر ہے۔ درخواست Owner کے جائزے تک Pending رہتی ہے اور اصل ادائیگی مکمل ہونے سے پہلے Paid نہیں دکھائی جاتی۔ آپ کی اہلیت اور رقم سرور سے چیک ہوتی ہے۔',
      ),
      _SupportTopic(
        keys: ['coin', 'top up', 'topup', 'recharge', 'gift', 'diamond', 'کوائن', 'سکے', 'ٹاپ اپ', 'گفٹ', 'ڈائمنڈ'],
        en: 'To Top Up, open your Main Profile and scroll to the Top Up folder. The available packages and payment instructions are shown there. You may use the payment options displayed directly in the app, or contact an Official Top Up Agency listed inside the app. For an agency payment, first open the Official Agency section in the app and obtain the agency contact/number from that listing. Follow the in-app instructions and keep your transaction receipt. Never send money to a number or account received from an outside message, social media or an unknown person. Coins are for in-app gifting and supported purchases; Diamonds and wallet value are separate. The app can verify only transactions made through its approved channels, so do not treat unofficial transfers as protected or guaranteed.',
        ur: 'Top Up کرنے کے لیے Main Profile کھولیں اور نیچے موجود Top Up Folder میں جائیں۔ دستیاب Packages اور Payment Instructions وہاں موجود ہیں۔ آپ ایپ میں دکھائے گئے Payment Options استعمال کر سکتے ہیں یا ایپ کے اندر درج Official Top Up Agency سے رابطہ کر سکتے ہیں۔ Agency کو ادائیگی کرنے سے پہلے ایپ کے Official Agency حصے سے اسی Agency کا رابطہ نمبر حاصل کریں۔ ایپ کی ہدایات پر عمل کریں اور رسید محفوظ رکھیں۔ کسی بیرونی میسج، سوشل میڈیا یا نامعلوم شخص سے ملنے والے نمبر یا اکاؤنٹ پر رقم ہرگز نہ بھیجیں۔ Coins ایپ میں Gifts اور معاون خریداریوں کے لیے ہیں؛ Diamonds اور Wallet Balance الگ ہیں۔ ایپ صرف منظور شدہ چینلز کی ٹرانزیکشن کی تصدیق کر سکتی ہے، اس لیے غیر سرکاری ادائیگی کو محفوظ یا گارنٹی شدہ نہ سمجھیں۔',
      ),
      _SupportTopic(
        keys: ['agency', 'agent', 'host agency', 'top up agency', 'ایجنسی', 'ایجنٹ'],
        en: 'ZOONL LIVE offers Host Agency and Top Up Agency services. For Host registration, you can choose Self Registration or apply through an Official Host Agency; both routes are supported. Open Main Profile → Host Portal to see the process. For a Top Up Agency, use the Official Agency section in the app and contact only the agency details shown there. Agency applications are reviewed and privileges begin only after approval. Do not send registration fees or Top Up money to anyone outside the official in-app process.',
        ur: 'ZOONL LIVE میں Host Agency اور Top Up Agency کی سہولت موجود ہے۔ Host بننے کے لیے Self Registration یا Official Host Agency میں سے کوئی ایک طریقہ منتخب کر سکتے ہیں؛ دونوں طریقے درست ہیں۔ طریقہ دیکھنے کے لیے Main Profile کھولیں اور Host Portal میں جائیں۔ Top Up Agency کے لیے ایپ کے Official Agency حصے میں دی گئی تفصیلات سے ہی رابطہ کریں۔ Agency درخواست کی جانچ ہوتی ہے اور منظوری کے بعد ہی اختیارات ملتے ہیں۔ رجسٹریشن یا Top Up کی رقم ایپ کے سرکاری طریقہ کار سے باہر کسی کو نہ بھیجیں۔',
      ),
      _SupportTopic(
        keys: ['live stream', 'streaming', 'broadcast', 'video live', 'لائیو', 'براڈکاسٹ', 'اسٹریمنگ'],
        en: 'To become a Host, open Main Profile → Host Portal and choose Self Registration or an Official Host Agency route. If you are not registering as a Host and want to join a room, ordinary users may use the features currently enabled for their account. The Level 5 access rule for Audio Broadcast and joining a Host’s video room is planned in the app logic but is not activated yet; when the server enables it, users who have reached Level 5 can use those options subject to account permissions. Calling features also depend on being connected as friends and on call availability. Hosts can start eligible Live video broadcasts and interact with viewers, subject to account and server permissions.',
        ur: 'Live Streaming میں اہل صارفین ویڈیو براڈکاسٹ کر سکتے ہیں، ناظرین سے بات چیت کر سکتے ہیں، معاون Gifts وصول کر سکتے ہیں اور Room کی سہولتیں استعمال کر سکتے ہیں۔ Room تک رسائی، Host کی اہلیت، Moderation اور کمائی والے اعمال سرور کی اجازت اور اکاؤنٹ کی موجودہ حالت کے تابع ہیں۔',
      ),
      _SupportTopic(
        keys: ['audio party', 'audio room', 'voice room', 'seat', 'آڈیو پارٹی', 'آڈیو روم', 'وائس روم', 'سیٹ'],
        en: 'Audio Party rooms are for group voice conversations with a Host and guest seats. The Level 5 Audio Broadcast access rule is not activated yet. Once enabled by the app, users who have reached Level 5 can start an Audio Broadcast, subject to server permissions. Seat availability and room controls depend on the current room settings.',
        ur: 'Audio Party Rooms آواز کے ذریعے گفتگو کے لیے ہیں، جہاں Host اور مہمانوں کے لیے Seats ہوتی ہیں۔ Seats کی تعداد، مہمانوں کے کنٹرول، Room Moderation اور خصوصی Seat Effects انسٹال شدہ ورژن اور Room Settings کے مطابق ہوتے ہیں۔',
      ),
      _SupportTopic(
        keys: ['short video', 'shorts', 'video feed', 'مختصر ویڈیو', 'شارٹ ویڈیو'],
        en: 'The Short Videos area is for watching and sharing short creator videos. The editing experience is designed to provide supported filters, visual effects and video-editing tools so you can prepare your clips before sharing. The exact tools available are the ones shown in your installed app version. Please follow the content rules and respect other creators when posting.',
        ur: 'Short Videos میں آپ مختصر ویڈیوز دیکھ سکتے ہیں اور Creators کا مواد دریافت کر سکتے ہیں۔ ویڈیو تیار کرنے کے لیے معاون Filters، Effects اور Editing Tools فراہم کرنے کا نظام ہے، تاکہ آپ اپنی Clip کو بہتر بنا کر Share کر سکیں۔ آپ کے Installed App Version میں جو Tools دکھائی دیں وہی دستیاب ہیں۔ ویڈیو پوسٹ کرتے وقت Content Rules کی پابندی کریں اور دوسرے Creators کا احترام کریں۔',
      ),
      _SupportTopic(
        keys: ['video call', 'audio call', 'private call', 'کال', 'ویڈیو کال', 'آڈیو کال'],
        en: 'Use Audio or Video Call to have a friendly conversation with people you know on ZOONL LIVE. You can get to know each other, chat respectfully and build genuine friendships. Calling is available when the feature is enabled for both accounts; friendship status, the other person’s availability, camera/microphone permission and network quality may affect connection. If a call fails, check permissions and internet, then contact Support with the time and app version.',
        ur: 'Audio یا Video Call کے ذریعے ZOONL LIVE پر لوگوں سے خوش اخلاقی کے ساتھ بات کریں، ایک دوسرے کو جانیں اور اچھی دوستی قائم کریں۔ Calling اسی وقت دستیاب ہوتی ہے جب دونوں اکاؤنٹس کے لیے یہ سہولت فعال ہو۔ Friendship Status، دوسرے صارف کی دستیابی، Camera/Microphone Permissions اور Internet Connection بھی ضروری ہو سکتے ہیں۔ کال نہ ملے تو Permissions اور Internet چیک کریں، پھر وقت اور App Version کے ساتھ Support سے رابطہ کریں۔',
      ),
      _SupportTopic(
        keys: ['pk', 'battle', 'versus', 'مقابلہ', 'پی کے'],
        en: 'PK is a Live competition between streamers. The room can show both sides, a timer and score information. Match invitations, camera and microphone access, scoring and rewards are controlled by the live room and server rules.',
        ur: 'PK، Streamers کے درمیان Live مقابلہ ہے۔ Room میں دونوں طرف کے Streamers، Timer اور Score کی معلومات دکھائی جا سکتی ہیں۔ Match Invitation، Camera اور Microphone، Scoring اور Rewards، Live Room اور سرور کے قواعد کے مطابق چلتے ہیں۔',
      ),
      _SupportTopic(
        keys: ['vip', 'svip', 'vvip', 'membership', 'frame', 'entry effect', 'وی آئی پی', 'ممبرشپ', 'فریم'],
        en: 'VIP, SVIP and VVIP are membership tiers with the benefits shown in the in-app Store. Profile frames, entry effects and other cosmetics are separate items; their prices, duration and eligibility should be checked on the current item page before purchase.',
        ur: 'VIP، SVIP اور VVIP ممبرشپ کے درجے ہیں جن کے فوائد ایپ کے Store میں دکھائے جاتے ہیں۔ Profile Frames، Entry Effects اور دیگر Cosmetics الگ Items ہیں؛ خریدنے سے پہلے ان کی موجودہ قیمت، مدت اور اہلیت متعلقہ صفحے پر چیک کریں۔',
      ),
      _SupportTopic(
        keys: ['account', 'profile', 'id', 'password', 'otp', 'اکاؤنٹ', 'پروفائل', 'آئی ڈی', 'پاس ورڈ'],
        en: 'Your ZOONL ID identifies your account inside the app. Keep your login password, Cash Out password and one-time codes private. Official role badges are based on trusted server roles, not on a display name or a user-written ID. For account recovery or a suspected compromise, use the official Support contacts shown below.',
        ur: 'آپ کی ZOONL ID ایپ کے اندر آپ کے اکاؤنٹ کی شناخت ہے۔ Login Password، Cash Out Password اور One-Time Codes کسی کو نہ بتائیں۔ Official Role Badges سرور کے تصدیق شدہ کردار سے آتے ہیں، صرف نام یا لکھی ہوئی ID سے نہیں۔ اکاؤنٹ واپس حاصل کرنے یا غیر مجاز رسائی کے شبہے میں نیچے دیے گئے سرکاری Support Contacts استعمال کریں۔',
      ),
      _SupportTopic(
        keys: ['safe', 'trust', 'trusted', 'secure', 'reliable', 'bharosa', 'محفوظ', 'بھروسہ', 'اعتماد', 'قابل اعتماد'],
        en: 'ZOONL LIVE uses server-checked account roles and transaction records for supported features. However, no online platform can promise zero risk or guaranteed earnings or payouts. Review the rules and transaction status in the app, use only official payment channels, and never share passwords or OTPs. A withdrawal is complete only when the real payout is confirmed.',
        ur: 'ZOONL LIVE معاون سہولتوں میں سرور سے چیک ہونے والے Account Roles اور Transaction Records استعمال کرتا ہے۔ تاہم کوئی بھی آن لائن پلیٹ فارم صفر خطرے، یقینی کمائی یا یقینی ادائیگی کی ضمانت نہیں دے سکتا۔ ایپ میں Rules اور Transaction Status دیکھیں، صرف سرکاری Payment Channels استعمال کریں، اور Password یا OTP کسی کو نہ دیں۔ Withdrawal اسی وقت مکمل ہے جب اصل ادائیگی کی تصدیق ہو جائے۔',
      ),
      _SupportTopic(
        keys: ['report', 'problem', 'complaint', 'support', 'help', 'شکایت', 'مسئلہ', 'مدد', 'سپورٹ'],
        en: 'For a technical issue, include your ZOONL ID, app version, the screen where it happened and a short description. Do not send your password, OTP, full bank-card number or private identity documents in chat. You can also use the official Support contacts displayed on this page.',
        ur: 'تکنیکی مسئلے کی رپورٹ میں اپنی ZOONL ID، App Version، مسئلہ آنے والی Screen اور مختصر تفصیل لکھیں۔ Chat میں Password، OTP، مکمل Bank Card Number یا نجی شناختی دستاویزات نہ بھیجیں۔ آپ اس صفحے پر دکھائے گئے سرکاری Support Contacts بھی استعمال کر سکتے ہیں۔',
      ),
      _SupportTopic(
        keys: ['app', 'application', 'zoonl', 'overview', 'features', 'future', 'tell me', 'معلومات', 'ایپلیکیشن', 'زوونل', 'خصوصیات', 'فیچرز', 'تعارف'],
        en: 'ZOONL LIVE is a social live-entertainment app bringing creator profiles, short videos, Live video streaming, Audio Party rooms, PK competitions, messaging and supported audio/video calling into one place. Users can follow creators, join rooms, interact through chat and gifts, and explore VIP/SVIP/VVIP memberships, profile frames and entry cosmetics. The platform also includes account profiles, Owner and Admin controls, Host and Agency workflows, Coin Top Up, Diamond earnings, wallet conversion and a server-reviewed Cash Out process. Features and access depend on the installed release, region, account eligibility and server settings. For payments, the app shows the current approved channels and transaction status; Support must never promise guaranteed earnings or payouts.',
        ur: 'ZOONL LIVE ایک Social Live-Entertainment ایپ ہے جس میں Creator Profiles، Short Videos، Live Video Streaming، Audio Party Rooms، PK مقابلے، Messaging اور معاون Audio/Video Calling ایک جگہ فراہم کیے جاتے ہیں۔ صارفین Creators کو Follow کر سکتے ہیں، Rooms میں شامل ہو سکتے ہیں، Chat اور Gifts کے ذریعے رابطہ کر سکتے ہیں، اور VIP/SVIP/VVIP Memberships، Profile Frames اور Entry Cosmetics دیکھ سکتے ہیں۔ پلیٹ فارم میں Account Profiles، Owner اور Admin Controls، Host اور Agency Workflows، Coin Top Up، Diamond Earnings، Wallet Conversion اور سرور کے جائزے والا Cash Out نظام بھی شامل ہے۔ سہولتوں کی دستیابی Installed Release، ملک، اکاؤنٹ کی اہلیت اور Server Settings کے مطابق ہوتی ہے۔ ادائیگی کے لیے ایپ میں موجودہ منظور شدہ طریقے اور Transaction Status دیکھیں؛ Support یقینی کمائی یا ادائیگی کا وعدہ نہیں کرتا۔',
      ),
    ];

    var best = 0;
    _SupportTopic? selected;
    for (final topic in topics) {
      var score = 0;
      for (final key in topic.keys) {
        if (q.contains(key)) score += key.length > 5 ? 3 : 1;
      }
      if (score > best) {
        best = score;
        selected = topic;
      }
    }
    if (selected != null && best > 0) {
      return _urdu ? selected.ur : selected.en;
    }
    return _urdu
        ? 'میں ZOONL LIVE کے Profile، Short Videos، Live Streaming، Audio Party، PK، Calls، Gifts، Coins، Diamonds، Agency اور Cash Out کے بارے میں رہنمائی دے سکتی ہوں۔ براہِ کرم اپنا سوال تھوڑا واضح لکھیں۔ اگر مسئلہ اکاؤنٹ یا ادائیگی سے متعلق ہے تو Support Team سے تصدیق کروائیں۔'
        : 'I can help with ZOONL LIVE profiles, Short Videos, Live Streaming, Audio Party, PK, Calls, Gifts, Coins, Diamonds, Agencies and Cash Out. Please add a little more detail to your question. For account-specific or payment issues, the Support Team must verify your records.';
  }

  Future<void> _initVoice() async {
    try {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(0.46);
      await _tts.setPitch(1.08);
      await _tts.setVolume(1.0);
      await _setVoiceLanguage();
    } catch (_) {
      if (mounted) setState(() => _voiceReady = false);
    }
  }

  Future<void> _setVoiceLanguage() async {
    final locale = _urdu ? 'ur-PK' : 'en-US';
    try {
      await _tts.setLanguage(locale);
    } catch (_) {
      await _tts.setLanguage(_urdu ? 'ur' : 'en');
    }
    try {
      final dynamic rawVoices = await _tts.getVoices;
      if (rawVoices is List) {
        final voices = rawVoices.whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList();
        final localeVoices = voices.where((v) {
          final code = (v['locale'] ?? '').toString().toLowerCase();
          return code.startsWith(_urdu ? 'ur' : 'en');
        }).toList();
        final female = localeVoices.where((v) {
          final details = '${v['name'] ?? ''} ${v['gender'] ?? ''}'.toLowerCase();
          return details.contains('female') || details.contains('woman');
        }).toList();
        if (female.isNotEmpty) {
          final voice = female.first;
          await _tts.setVoice({
            'name': (voice['name'] ?? '').toString(),
            'locale': (voice['locale'] ?? locale).toString(),
          });
        }
      }
    } catch (_) {
      // Use the language's default system voice if a named female voice is unavailable.
    }
    if (mounted) setState(() => _voiceReady = true);
  }

  Future<void> _speak(String text) async {
    try {
      await _tts.stop();
      await _setVoiceLanguage();
      if (mounted) setState(() => _speaking = true);
      await _tts.speak(text);
    } catch (_) {
      if (mounted) {
        setState(() {
          _speaking = false;
          _voiceReady = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_urdu
              ? 'اس ڈیوائس پر اردو/انگلش Voice دستیاب نہیں۔ فون کی Text-to-Speech Settings چیک کریں۔'
              : 'Voice is unavailable on this device. Check the phone Text-to-Speech settings.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  Future<void> _ask([String? supplied]) async {
    final question = (supplied ?? _question.text).trim();
    if (question.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final answer = _answerFor(question);
    setState(() {
      _messages.add(_SupportMessage(question: question, answer: answer, language: _language));
      _question.clear();
      _busy = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
    await _speak(answer);
  }

  void _changeLanguage(String value) {
    setState(() {
      _language = value;
    });
    _setVoiceLanguage();
  }

  @override
  Widget build(BuildContext context) {
    final labels = _urdu
        ? <String, String>{
            'title': 'ZOONL AI سپورٹ',
            'subtitle': 'اپنا سوال لکھیں، جواب اردو آواز میں سنیں',
            'ask': 'سوال بھیجیں',
            'hint': 'ZOONL LIVE کے بارے میں کچھ پوچھیں...',
            'topics': 'فوری مدد کے موضوعات',
            'overview': 'ایپ کا تعارف',
            'cashout': 'Cash Out',
            'topup': 'Coins اور Top Up',
            'agency': 'Agency',
            'live': 'Live اور PK',
            'calls': 'Calls',
            'voice': 'جواب سنیں',
            'stop': 'آواز بند کریں',
            'contacts': 'سرکاری Support رابطے',
            'voiceNote': 'Female voice ڈیوائس کے دستیاب TTS Voice پر منحصر ہے۔',
          }
        : <String, String>{
            'title': 'ZOONL AI SUPPORT',
            'subtitle': 'Ask a question and hear the answer',
            'ask': 'ASK',
            'hint': 'Ask anything about ZOONL LIVE...',
            'topics': 'QUICK HELP TOPICS',
            'overview': 'App overview',
            'cashout': 'Cash Out',
            'topup': 'Coins & Top Up',
            'agency': 'Agency',
            'live': 'Live & PK',
            'calls': 'Calls',
            'voice': 'Play answer',
            'stop': 'Stop voice',
            'contacts': 'OFFICIAL SUPPORT CONTACTS',
            'voiceNote': 'Female voice availability depends on the voices installed on your device.',
          };

    return Directionality(
      textDirection: _direction,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF35235F), Color(0xFF7450A9), Color(0xFF3D7D91)],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [BoxShadow(color: Color(0x4435225F), blurRadius: 16, offset: Offset(0, 7))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const CircleAvatar(
                    backgroundColor: Colors.white,
                    child: Icon(Icons.support_agent_rounded, color: Color(0xFF7450A9)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(labels['title']!, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900))),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'ur', label: Text('اردو')),
                      ButtonSegment(value: 'en', label: Text('EN')),
                    ],
                    selected: {_language},
                    onSelectionChanged: (v) => _changeLanguage(v.first),
                    style: SegmentedButton.styleFrom(
                      foregroundColor: Colors.white,
                      selectedForegroundColor: const Color(0xFF35235F),
                      selectedBackgroundColor: Colors.white,
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(labels['subtitle']!, style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 6),
                Text(labels['voiceNote']!, style: const TextStyle(color: Colors.white60, fontSize: 11)),
                if (_speaking)
                  TextButton.icon(
                    onPressed: () async {
                      await _tts.stop();
                      if (mounted) setState(() => _speaking = false);
                    },
                    icon: const Icon(Icons.stop_circle_outlined, color: Colors.white),
                    label: Text(labels['stop']!, style: const TextStyle(color: Colors.white)),
                  ),
                if (!_voiceReady)
                  Text(
                    _urdu ? 'آواز کے لیے فون میں TTS Voice فعال کریں۔' : 'Enable a Text-to-Speech voice in phone settings.',
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(labels['topics']!, style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF9D83D4))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              _topicChip(labels['overview']!, 'app overview'),
              _topicChip(labels['cashout']!, 'withdrawal'),
              _topicChip(labels['topup']!, 'coins top up'),
              _topicChip(labels['agency']!, 'agency'),
              _topicChip(labels['live']!, 'live streaming PK'),
              _topicChip(labels['calls']!, 'audio video call'),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            constraints: const BoxConstraints(minHeight: 210),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF211A31),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFF594478)),
            ),
            child: SingleChildScrollView(
              controller: _scroll,
              child: Column(
                children: _messages.map((m) => _messageBubble(m, labels)).toList(),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _question,
                  minLines: 1,
                  maxLines: 4,
                  textDirection: _direction,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _ask(),
                  decoration: InputDecoration(
                    hintText: labels['hint'],
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 54,
                child: FilledButton(
                  onPressed: _busy ? null : () => _ask(),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6), foregroundColor: Colors.white),
                  child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(labels['ask']!),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _supportContacts(labels),
        ],
      ),
    );
  }

  Widget _topicChip(String label, String query) => ActionChip(
        label: Text(label),
        avatar: const Icon(Icons.auto_awesome_rounded, size: 16),
        onPressed: () => _ask(query),
      );

  Widget _messageBubble(_SupportMessage message, Map<String, String> labels) {
    final isUrdu = message.language == 'ur';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message.question.isNotEmpty)
            Align(
              alignment: isUrdu ? Alignment.centerLeft : Alignment.centerRight,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFF7450A9), borderRadius: BorderRadius.circular(14)),
                child: Text(message.question, style: const TextStyle(color: Colors.white)),
              ),
            ),
          const SizedBox(height: 7),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFF49336B), borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message.answer, textDirection: isUrdu ? TextDirection.rtl : TextDirection.ltr,
                    style: const TextStyle(color: Colors.white, height: 1.5)),
                const SizedBox(height: 7),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => _speak(message.answer),
                    icon: const Icon(Icons.volume_up_rounded, size: 18),
                    label: Text(labels['voice']!),
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFFC8A8FF)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _supportContacts(Map<String, String> labels) {
    final values = <String>[
      if (widget.supportEmail.trim().isNotEmpty) 'Support Email: ${widget.supportEmail}',
      if (widget.supportContact.trim().isNotEmpty) 'Support Contact: ${widget.supportContact}',
      if (widget.hostingEmail.trim().isNotEmpty) 'Official Hosting Email: ${widget.hostingEmail}',
      if (widget.hostingContact.trim().isNotEmpty) 'Official Hosting Contact: ${widget.hostingContact}',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(labels['contacts']!, style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            if (values.isEmpty)
              Text(_urdu ? 'رابطے ابھی دستیاب نہیں ہیں۔' : 'Support contact details are not configured yet.')
            else
              ...values.map((v) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: SelectableText(v),
                  )),
          ],
        ),
      ),
    );
  }
}

class _SupportMessage {
  const _SupportMessage({required this.question, required this.answer, required this.language});
  final String question;
  final String answer;
  final String language;
}

class _SupportTopic {
  const _SupportTopic({required this.keys, required this.en, required this.ur});
  final List<String> keys;
  final String en;
  final String ur;
}
