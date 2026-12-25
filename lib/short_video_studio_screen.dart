import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ShortVideoStudioScreen extends StatefulWidget {
  const ShortVideoStudioScreen({super.key});

  @override
  State<ShortVideoStudioScreen> createState() => _ShortVideoStudioScreenState();
}

class _ShortVideoStudioScreenState extends State<ShortVideoStudioScreen> {
  final SupabaseClient _db = Supabase.instance.client;
  bool _loading = true;
  String? _error;
  int _days = 7;
  Map<String, dynamic> _data = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_db.auth.currentUser == null) {
      setState(() { _loading = false; _error = 'Please sign in to view your Studio.'; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final result = await _db.rpc('get_my_short_video_studio_analytics',
        params: <String, dynamic>{'p_days': _days});
      if (!mounted) return;
      setState(() {
        _data = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  int _number(String key) => (_data[key] as num?)?.toInt() ?? 0;
  String _shortNumber(int value) {
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final daily = (_data['daily_views'] as List?)
        ?.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        ?? <Map<String, dynamic>>[];
    final posts = (_data['top_posts'] as List?)
        ?.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        ?? <Map<String, dynamic>>[];
    final maxViews = daily.fold<int>(1, (maximum, item) {
      final value = (item['views'] as num?)?.toInt() ?? 0;
      return value > maximum ? value : maximum;
    });

    return Scaffold(
      backgroundColor: const Color(0xFFF7F6FC),
      appBar: AppBar(
        title: const Text('Short Video Studio'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF241B35),
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
            ? ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text(_error!))])
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF7656D8), Color(0xFFB45DBB), Color(0xFF36A9B0)],
                        begin: Alignment.topLeft, end: Alignment.bottomRight),
                        boxShadow: const [BoxShadow(color: Color(0x227456C8), blurRadius: 18, offset: Offset(0, 8))]),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('YOUR CREATOR OVERVIEW',
                        style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
                      const SizedBox(height: 7),
                      const Text('Your videos. Your growth.',
                        style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 5),
                      Text('${_number('post_count')} published posts • ${_shortNumber(_number('followers'))} followers • +${_number('followers_gained')} in this period • ${_shortNumber(_number('views'))} lifetime views',
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                      const SizedBox(height: 15),
                      Wrap(spacing: 7, children: [
                        for (final n in [7, 30, 90])
                          ChoiceChip(
                            label: Text('${n} days'),
                            selected: _days == n,
                            selectedColor: Colors.white,
                            backgroundColor: const Color(0x337FFFFFFF),
                            labelStyle: TextStyle(
                              color: _days == n ? const Color(0xFF6245B4) : Colors.white,
                              fontWeight: FontWeight.w800, fontSize: 11),
                            onSelected: (_) { setState(() => _days = n); _load(); },
                          ),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.55,
                    children: [
                      _metric('Views in period', _shortNumber(_number('period_views')), Icons.play_circle_fill_rounded, const Color(0xFF398DDA)),
                      _metric('Likes in period', _shortNumber(_number('period_likes')), Icons.favorite_rounded, const Color(0xFFED557A)),
                      _metric('Comments in period', _shortNumber(_number('period_comments')), Icons.chat_bubble_rounded, const Color(0xFF9B67CE)),
                      _metric('Shares in period', _shortNumber(_number('period_shares')), Icons.reply_rounded, const Color(0xFF28A99A)),
                      _metric('New followers', _shortNumber(_number('followers_gained')), Icons.person_add_alt_1_rounded, const Color(0xFF36A58C)),
                      _metric('Published posts', _shortNumber(_number('post_count')), Icons.video_library_rounded, const Color(0xFF8B6ACD)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _sectionTitle('Daily views', 'Qualified views counted in each 30-minute viewer window'),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
                    decoration: _surface(),
                    child: SizedBox(
                      height: 150,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final item in daily)
                            Expanded(child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                                Text(_shortNumber((item['views'] as num?)?.toInt() ?? 0),
                                  style: const TextStyle(color: Color(0xFF756B87), fontSize: 9, fontWeight: FontWeight.w800)),
                                const SizedBox(height: 5),
                                Container(
                                  height: 92 * (((item['views'] as num?)?.toDouble() ?? 0) / maxViews).clamp(.04, 1),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(7),
                                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                                      colors: [Color(0xFF9B78E7), Color(0xFF43B9B2)])),
                                ),
                                const SizedBox(height: 7),
                                Text((item['day'] ?? '').toString().length >= 10
                                  ? (item['day'] as String).substring(5, 10) : '',
                                  style: const TextStyle(color: Color(0xFF81788E), fontSize: 9)),
                              ]),
                            )),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _sectionTitle('Top performing videos', 'Your strongest posts by views'),
                  const SizedBox(height: 8),
                  if (posts.isEmpty)
                    _empty('Your published videos will appear here.')
                  else
                    for (final post in posts) _postTile(post),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: _surface(),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Row(children: [
                        Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF6B55C6)),
                        SizedBox(width: 8),
                        Text('Wallet & monetization', style: TextStyle(color: Color(0xFF241B35), fontWeight: FontWeight.w900)),
                      ]),
                      const SizedBox(height: 8),
                      const Text(
                        'Studio analytics are kept separate from wallet balances. When ZOONL enables an approved creator-reward program, verified earnings can be posted to the existing Diamonds wallet through a secure earning ledger. Views alone do not create wallet credit.',
                        style: TextStyle(color: Color(0xFF716980), fontSize: 12, height: 1.45)),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(color: const Color(0xFFFFF2D8), borderRadius: BorderRadius.circular(10)),
                        child: const Text('MONETIZATION NOT ENABLED',
                          style: TextStyle(color: Color(0xFF94621B), fontSize: 10, fontWeight: FontWeight.w900)),
                      ),
                    ]),
                  ),
                ],
              ),
      ),
    );
  }

  BoxDecoration _surface() => BoxDecoration(
    color: Colors.white, borderRadius: BorderRadius.circular(19),
    border: Border.all(color: const Color(0xFFECE8F4)),
    boxShadow: const [BoxShadow(color: Color(0x0C35244F), blurRadius: 12, offset: Offset(0, 4))]);

  Widget _metric(String label, String value, IconData icon, Color color) => Container(
    padding: const EdgeInsets.all(14), decoration: _surface(),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, color: color, size: 22), const SizedBox(height: 6),
      Text(value, style: const TextStyle(color: Color(0xFF241B35), fontSize: 21, fontWeight: FontWeight.w900)),
      Text(label, style: const TextStyle(color: Color(0xFF81788E), fontSize: 11, fontWeight: FontWeight.w700)),
    ]));

  Widget _sectionTitle(String title, String subtitle) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: const TextStyle(color: Color(0xFF241B35), fontSize: 16, fontWeight: FontWeight.w900)),
    const SizedBox(height: 3),
    Text(subtitle, style: const TextStyle(color: Color(0xFF81788E), fontSize: 10)),
  ]);

  Widget _postTile(Map<String, dynamic> post) => Container(
    margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12), decoration: _surface(),
    child: Row(children: [
      Container(width: 42, height: 52, decoration: BoxDecoration(
        color: const Color(0xFFEDE7F8), borderRadius: BorderRadius.circular(10)),
        child: Icon(post['media_type'] == 'photo' ? Icons.image_rounded : Icons.play_arrow_rounded,
          color: const Color(0xFF795AC5))),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text((post['caption'] ?? 'Untitled Short').toString(), maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFF30263F), fontSize: 12, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('${_shortNumber((post['views_count'] as num?)?.toInt() ?? 0)} views  •  ${_shortNumber((post['likes_count'] as num?)?.toInt() ?? 0)} likes',
          style: const TextStyle(color: Color(0xFF81788E), fontSize: 10)),
      ])),
      Icon(post['visibility'] == 'public' ? Icons.public_rounded : Icons.lock_outline_rounded,
        color: const Color(0xFF8C7BAA), size: 18),
    ]));

  Widget _empty(String message) => Container(
    padding: const EdgeInsets.all(18), decoration: _surface(),
    child: Text(message, style: const TextStyle(color: Color(0xFF81788E), fontSize: 12)));
}
