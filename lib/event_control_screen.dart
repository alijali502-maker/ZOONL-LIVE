import 'core/zoonl_brand_loader.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/zoonl_theme.dart';

class EventControlScreen extends StatefulWidget {
  const EventControlScreen({super.key});

  @override
  State<EventControlScreen> createState() => _EventControlScreenState();
}

class _EventControlScreenState extends State<EventControlScreen> {
  final SupabaseClient _client = Supabase.instance.client;
  List<Map<String, dynamic>> _events = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _saving = false;
  bool _isOwner = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final ownerResult = await _client.rpc('is_zoonl_owner');
      final rows = await _client
          .from('live_events')
          .select('id,title,description,event_type,starts_at,ends_at,status,created_at')
          .order('starts_at', ascending: true)
          .limit(50);
      if (!mounted) return;
      setState(() {
        _isOwner = ownerResult == true;
        _events = List<Map<String, dynamic>>.from(rows);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  Future<DateTime?> _pickDateTime(BuildContext context, DateTime initial) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 1095)),
    );
    if (date == null || !context.mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  String _dateLabel(DateTime value) {
    final d = value.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _createEvent() async {
    if (!_isOwner || _saving) return;
    final title = TextEditingController();
    final description = TextEditingController();
    var eventType = 'special';
    var startsAt = DateTime.now().add(const Duration(hours: 1));
    var endsAt = startsAt.add(const Duration(hours: 2));
    String? formError;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: ZoonlTheme.surfaceRaised,
          title: const Text('Create live event'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  maxLength: 70,
                  decoration: const InputDecoration(labelText: 'Event title'),
                ),
                TextField(
                  controller: description,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: eventType,
                  decoration: const InputDecoration(labelText: 'Event type'),
                  items: const [
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                    DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                    DropdownMenuItem(value: 'special', child: Text('Special')),
                  ],
                  onChanged: (value) => setDialogState(() => eventType = value ?? eventType),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickDateTime(dialogContext, startsAt);
                    if (picked != null) setDialogState(() => startsAt = picked);
                  },
                  icon: const Icon(Icons.schedule),
                  label: Text('Starts: ${_dateLabel(startsAt)}'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickDateTime(dialogContext, endsAt);
                    if (picked != null) setDialogState(() => endsAt = picked);
                  },
                  icon: const Icon(Icons.event_busy),
                  label: Text('Ends: ${_dateLabel(endsAt)}'),
                ),
                if (formError != null)
                  Text(formError!, style: const TextStyle(color: ZoonlTheme.danger)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isEmpty) {
                  setDialogState(() => formError = 'Enter an event title.');
                  return;
                }
                if (!endsAt.isAfter(startsAt)) {
                  setDialogState(() => formError = 'End time must be after start time.');
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('CREATE'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) {
      title.dispose();
      description.dispose();
      return;
    }

    if (mounted) setState(() => _saving = true);
    try {
      final status = startsAt.isAfter(DateTime.now()) ? 'upcoming' : 'active';
      await _client.from('live_events').insert({
        'title': title.text.trim(),
        'description': description.text.trim(),
        'event_type': eventType,
        'starts_at': startsAt.toUtc().toIso8601String(),
        'ends_at': endsAt.toUtc().toIso8601String(),
        'status': status,
      });
      if (mounted) _message('Event created.');
      await _load();
    } catch (error) {
      if (mounted) _message('Event could not be created: $error');
    } finally {
      title.dispose();
      description.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _cancelEvent(String id) async {
    if (!_isOwner || _saving) return;
    setState(() => _saving = true);
    try {
      await _client.from('live_events').update({'status': 'cancelled'}).eq('id', id);
      _message('Event cancelled.');
      await _load();
    } catch (error) {
      _message('Event could not be cancelled: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Events Control'),
        actions: [
          IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
          if (_isOwner)
            IconButton(onPressed: _saving ? null : _createEvent, icon: const Icon(Icons.add_circle_outline)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_isOwner)
              Card(
                color: ZoonlTheme.surface.withOpacity(.92),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('Owner event controls. Event creation and changes are also protected by Supabase permissions.'),
                ),
              ),
            if (!_isOwner)
              Card(
                color: ZoonlTheme.surface.withOpacity(.92),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('Upcoming ZOONL events. Event management is restricted to the Owner.'),
                ),
              ),
            if (_loading) const Center(child: Padding(
              padding: EdgeInsets.all(24),
              child: ZoonlBrandLoader(),
            )),
            if (_error != null) Text('Events could not be loaded: $_error'),
            if (!_loading && _error == null && _events.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No events are scheduled yet.', textAlign: TextAlign.center),
              ),
            for (final event in _events)
              Card(
                color: ZoonlTheme.surface.withOpacity(.94),
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text((event['title'] ?? 'ZOONL Event').toString()),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${(event['event_type'] ?? 'special').toString().toUpperCase()} • ${(event['status'] ?? '').toString().toUpperCase()}\n'
                      '${event['starts_at'] == null ? '' : _dateLabel(DateTime.parse(event['starts_at'].toString()))}'
                      '${event['description'] == null ? '' : '\n${event['description']}'}',
                    ),
                  ),
                  trailing: _isOwner && event['status'] != 'cancelled' && event['status'] != 'completed'
                      ? IconButton(
                          onPressed: _saving ? null : () => _cancelEvent(event['id'].toString()),
                          icon: const Icon(Icons.cancel_outlined, color: ZoonlTheme.danger),
                          tooltip: 'Cancel event',
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
