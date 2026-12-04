import 'package:flutter/material.dart';

import 'core/backend.dart';

class AdminActionsPanel extends StatelessWidget {
  const AdminActionsPanel({super.key, required this.permissions});

  final Map<String, bool> permissions;

  static const Color _panel = Color(0xFF17232E);
  static const Color _gold = Color(0xFFD6B46A);
  static const Color _muted = Color(0xFFAAB5BE);

  Future<void> _openAction(BuildContext context, String action) async {
    final target = TextEditingController();
    final title = TextEditingController();
    final body = TextEditingController();
    final room = TextEditingController();
    final duration = TextEditingController(text: '10');
    final reason = TextEditingController();

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panel,
        title: Text(_titleFor(action), style: const TextStyle(color: _gold)),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (action == 'mute')
                  TextField(
                    controller: room,
                    decoration: const InputDecoration(labelText: 'Live room UUID'),
                  ),
                TextField(
                  controller: target,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Target ZOONL ID'),
                ),
                if (action != 'mute') ...[
                  TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  TextField(
                    controller: body,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: action == 'warning' ? 'Warning message' : 'Notification body',
                    ),
                  ),
                ],
                if (action == 'mute') ...[
                  TextField(
                    controller: duration,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Mute duration (minutes)'),
                  ),
                  TextField(
                    controller: reason,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Moderation reason'),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, {
              'target': target.text.trim(),
              'title': title.text.trim(),
              'body': body.text.trim(),
              'room': room.text.trim(),
              'duration': duration.text.trim(),
              'reason': reason.text.trim(),
            }),
            child: const Text('SUBMIT'),
          ),
        ],
      ),
    );

    if (values == null) {
      target.dispose();
      title.dispose();
      body.dispose();
      room.dispose();
      duration.dispose();
      reason.dispose();
      return;
    }

    try {
      if (action == 'warning') {
        await Backend.client.rpc(
          'admin_warn_user',
          params: {
            'p_target_zoonl_id': values['target'],
            'p_title': values['title'],
            'p_warning_message': values['body'],
          },
        );
      } else if (action == 'notification') {
        await Backend.client.rpc(
          'admin_send_official_notification',
          params: {
            'p_target_zoonl_id': values['target'],
            'p_title': values['title'],
            'p_body': values['body'],
            'p_type': 'official_message',
          },
        );
      } else {
        await Backend.client.rpc(
          'admin_mute_room_chat_user',
          params: {
            'p_room_id': values['room'],
            'p_target_zoonl_id': values['target'],
            'p_duration_minutes': int.tryParse(values['duration'] ?? '') ?? 0,
            'p_reason': values['reason'],
          },
        );
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_titleFor(action) + ' completed.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_titleFor(action) + ' failed: ' + error.toString())),
        );
      }
    } finally {
      target.dispose();
      title.dispose();
      body.dispose();
      room.dispose();
      duration.dispose();
      reason.dispose();
    }
  }

  String _titleFor(String action) {
    switch (action) {
      case 'warning':
        return 'Send official warning';
      case 'notification':
        return 'Send official notification';
      default:
        return 'Mute live room chat';
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[];
    if (permissions['manage_users'] == true) {
      actions.add(_actionButton(
        context,
        'warning',
        Icons.warning_amber_rounded,
        'SEND USER WARNING',
      ));
    }
    if (permissions['send_notifications'] == true) {
      actions.add(_actionButton(
        context,
        'notification',
        Icons.notifications_active_outlined,
        'SEND OFFICIAL NOTIFICATION',
      ));
    }
    if (permissions['manage_rooms'] == true) {
      actions.add(_actionButton(
        context,
        'mute',
        Icons.volume_off_outlined,
        'MUTE LIVE ROOM CHAT',
      ));
    }

    if (actions.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF354653)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'AVAILABLE ADMIN ACTIONS',
            style: TextStyle(color: _gold, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Each action is checked again by Supabase before it is applied.',
            style: TextStyle(color: _muted, fontSize: 11),
          ),
          const SizedBox(height: 10),
          ...actions,
        ],
      ),
    );
  }

  Widget _actionButton(
    BuildContext context,
    String action,
    IconData icon,
    String label,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () => _openAction(context, action),
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
    );
  }
}
