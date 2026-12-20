import 'package:flutter/material.dart';

import 'core/backend.dart';
import 'core/zoonl_topup_receipt.dart';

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

  Future<void> _topupUserWallet(BuildContext context) async {
    final zoonlId = TextEditingController();
    final amount = TextEditingController();
    Map<String, dynamic>? target;
    var rate = 0.0;
    try {
      final rateRaw = await Backend.client.rpc('get_public_zoonl_coin_rate');
      final rateData = rateRaw is Map ? Map<String, dynamic>.from(rateRaw) : <String, dynamic>{};
      rate = (rateData['coins_per_usd'] as num?)?.toDouble() ?? 0;
      final limitRaw = await Backend.client.rpc('get_my_authorized_topup_agents');
      final limits = limitRaw is Map ? Map<String, dynamic>.from(limitRaw) : <String, dynamic>{};
      final maxPerTransaction = (limits['max_coins_per_transaction'] as num?)?.toInt() ?? 0;
      final remainingToday = (limits['remaining_today'] as num?)?.toInt() ?? 0;
      final values = await showDialog<Map<String, String>>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('TOP-UP USER WALLET', style: TextStyle(color: _gold)),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Per transaction: ' + maxPerTransaction.toString() + ' Coins • Remaining today: ' + remainingToday.toString() + ' Coins'),
            Text('Official rate: 1 USD = ' + rate.toStringAsFixed(0) + ' Coins'),
            TextField(controller: zoonlId, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Recipient ZOONL ID')),
            TextField(controller: amount, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Coins to credit')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, {
              'id': zoonlId.text.trim(), 'coins': amount.text.trim(),
            }), child: const Text('SEARCH USER')),
          ],
        ),
      );
      if (values == null) return;
      final id = values['id'] ?? '';
      final coins = int.tryParse(values['coins'] ?? '');
      if (int.tryParse(id) == null || coins == null || coins <= 0) {
        throw ArgumentError('Enter a valid ZOONL ID and positive coin amount.');
      }
      if (coins > maxPerTransaction || coins > remainingToday) {
        throw StateError('The amount exceeds your Owner-granted Admin limit.');
      }
      final row = await Backend.client.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username')
          .eq('zoonl_id', id).maybeSingle();
      if (row == null) throw StateError('No user found for ZOONL ID ' + id + '.');
      target = Map<String, dynamic>.from(row);
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('CONFIRM WALLET TOP-UP'),
          content: Text(
            'Recipient: ' + (target?['display_name'] ?? target?['username'] ?? 'ZOONL User').toString() +
            '\nZOONL ID: ' + id + '\nCoins: ' + coins.toString() +
            '\nThis transfer is checked against your Owner-granted limits on the server.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('CONFIRM TOP-UP')),
          ],
        ),
      );
      if (confirmed != true) return;
      final receiptRef = 'ADMIN-' + DateTime.now().toUtc().millisecondsSinceEpoch.toString();
      final raw = await Backend.client.rpc('add_zoonl_coins', params: {
        'p_zoonl_id': id,
        'p_amount': coins,
        'p_description': 'ZOONL LIVE • Authorized Admin Top-up • Ref: ' + receiptRef,
      });
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) throw StateError('The server did not confirm the wallet credit.');
      if (!context.mounted) return;
      await showZoonlTopupConfirmation(context,
        title: 'User wallet credited successfully',
        transactionNo: (result['transaction_id'] ?? receiptRef).toString(),
        recipientName: (target?['display_name'] ?? target?['username'] ?? 'ZOONL User').toString(),
        recipientId: id,
        coins: coins.toString(),
        source: 'Authorized Admin',
        balance: (result['new_balance'] ?? 'Updated').toString(),
        rate: '1 USD = ' + rate.toStringAsFixed(0) + ' Coins',
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('User wallet top-up failed: ' + error.toString())),
      );
    } finally {
      zoonlId.dispose();
      amount.dispose();
    }
  }

  Future<void> _viewHostDocument(BuildContext context, String? path, String title) async {
    if (path == null || path.trim().isEmpty) return;
    try {
      final url = await Backend.client.storage.from('host-kyc-private').createSignedUrl(path, 300);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: _panel,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: const TextStyle(color: _gold, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
                child: InteractiveViewer(child: Image.network(url, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Private document could not be opened.', style: TextStyle(color: Colors.white)),
                  ))),
              ),
              Align(alignment: Alignment.centerRight, child: TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('CLOSE'),
              )),
            ]),
          ),
        ),
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open private document: $error')),
      );
    }
  }

  Future<void> _decideHostVerification(BuildContext context, Map<String, dynamic> row, String decision) async {
    final note = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: Text(decision == 'approved' ? 'APPROVE HOST VERIFICATION' : 'REJECT HOST VERIFICATION'),
          content: TextField(
            controller: note,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Review note (optional)'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('CONFIRM')),
          ],
        ),
      );
      if (confirmed != true) return;
      final result = await Backend.client.rpc('owner_review_host_verification', params: {
        'p_submission_id': row['id'],
        'p_decision': decision,
        'p_review_note': note.text.trim().isEmpty ? null : note.text.trim(),
      });
      if (result is Map && result['success'] != true) throw StateError('The server did not confirm the review.');
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Host verification $decision. User notification sent.')),
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Host verification review failed: $error')),
      );
    } finally {
      note.dispose();
    }
  }

  Future<void> _reviewReports(BuildContext context) async {
    try {
      final rows = await Backend.client.from('user_reports')
        .select('id,reporter_id,reported_user_id,report_type,description,status,created_at')
        .eq('status', 'pending')
        .order('created_at')
        .limit(100);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('USER REPORT QUEUE', style: TextStyle(color: _gold)),
          content: SizedBox(
            width: 520,
            height: 560,
            child: (rows as List).isEmpty
              ? const Center(child: Text('No pending user reports.', style: TextStyle(color: _muted)))
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(color: Color(0xFF354653)),
                  itemBuilder: (context, index) {
                    final row = Map<String, dynamic>.from(rows[index] as Map);
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((row['report_type'] ?? 'User report').toString().toUpperCase(),
                        style: const TextStyle(color: _gold, fontWeight: FontWeight.w900)),
                      Text('Reported user: ${row['reported_user_id'] ?? '—'}',
                        style: const TextStyle(color: _muted, fontSize: 10)),
                      Padding(padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text((row['description'] ?? 'No description supplied').toString(),
                          style: const TextStyle(color: Colors.white, fontSize: 12))),
                      Wrap(spacing: 8, children: [
                        FilledButton(onPressed: () async {
                          await Backend.client.rpc('admin_review_user_report', params: {
                            'p_report_id': row['id'],
                            'p_status': 'reviewed',
                            'p_review_note': 'Reviewed by authorized ZOONL LIVE admin.',
                          });
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Report marked as reviewed.')),
                          );
                        }, child: const Text('MARK REVIEWED')),
                        OutlinedButton(onPressed: () async {
                          await Backend.client.rpc('admin_review_user_report', params: {
                            'p_report_id': row['id'],
                            'p_status': 'rejected',
                            'p_review_note': 'Reviewed and dismissed by authorized ZOONL LIVE admin.',
                          });
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Report rejected.')),
                          );
                        }, child: const Text('DISMISS')),
                      ]),
                    ]);
                  },
                ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
        ),
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load reports: $error')),
      );
    }
  }

  Future<void> _reviewHosts(BuildContext context) async {
    try {
      final rows = await Backend.client.from('host_verification_submissions')
        .select('id,user_id,legal_name,date_of_birth,country,id_front_path,id_back_path,selfie_with_id_path,created_at')
        .eq('verification_status', 'pending')
        .order('created_at');
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('PENDING HOST VERIFICATIONS', style: TextStyle(color: _gold)),
          content: SizedBox(
            width: 520,
            height: 560,
            child: (rows as List).isEmpty
              ? const Center(child: Text('No pending host verification requests.', style: TextStyle(color: _muted)))
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(color: Color(0xFF354653)),
                  itemBuilder: (context, index) {
                    final row = Map<String, dynamic>.from(rows[index] as Map);
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((row['legal_name'] ?? 'Host applicant').toString(),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      Text('DOB: ${row['date_of_birth'] ?? '—'} • Country: ${row['country'] ?? '—'}',
                        style: const TextStyle(color: _muted, fontSize: 11)),
                      Wrap(spacing: 5, children: [
                        TextButton(onPressed: () => _viewHostDocument(context, row['id_front_path']?.toString(), 'ID front'), child: const Text('ID FRONT')),
                        TextButton(onPressed: () => _viewHostDocument(context, row['id_back_path']?.toString(), 'ID back'), child: const Text('ID BACK')),
                        TextButton(onPressed: () => _viewHostDocument(context, row['selfie_with_id_path']?.toString(), 'Selfie with ID'), child: const Text('SELFIE')),
                      ]),
                      Wrap(spacing: 8, children: [
                        FilledButton(onPressed: () async {
                          await _decideHostVerification(context, row, 'approved');
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                        }, child: const Text('APPROVE')),
                        OutlinedButton(onPressed: () async {
                          await _decideHostVerification(context, row, 'rejected');
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                        }, child: const Text('REJECT')),
                      ]),
                    ]);
                  },
                ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
        ),
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load host verification queue: $error')),
      );
    }
  }

  Future<void> _allocateTopupStock(BuildContext context) async {
    final amount = TextEditingController();
    try {
      final raw = await Backend.client.rpc('get_my_authorized_topup_agents');
      final data = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      final agents = data['agents'] is List
          ? (data['agents'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (agents.isEmpty) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No active agency top-up agents are available.')));
        return;
      }
      String? selectedMember = agents.first['member_id']?.toString();
      final maxPerTransaction = (data['max_coins_per_transaction'] as num?)?.toInt() ?? 0;
      final remainingToday = (data['remaining_today'] as num?)?.toInt() ?? 0;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            backgroundColor: _panel,
            title: const Text('ALLOCATE AGENCY TOP-UP STOCK', style: TextStyle(color: _gold)),
            content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Owner limit per allocation: ' + maxPerTransaction.toString() + ' Coins'),
              Text('Remaining daily allowance: ' + remainingToday.toString() + ' Coins'),
              DropdownButtonFormField<String>(
                value: selectedMember,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Agency top-up agent'),
                items: agents.map((agent) => DropdownMenuItem<String>(
                  value: agent['member_id'].toString(),
                  child: Text(
                    (agent['agent_name'] ?? 'Agent').toString() + ' • #' +
                    (agent['official_topup_id'] ?? '—').toString() + ' • ' +
                    (agent['agency_name'] ?? 'Agency').toString(),
                    overflow: TextOverflow.ellipsis,
                  ),
                )).toList(),
                onChanged: (value) => setDialogState(() => selectedMember = value),
              ),
              TextField(controller: amount, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Coins to allocate')),
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
              FilledButton(onPressed: () {
                final coins = int.tryParse(amount.text.trim());
                if (selectedMember == null || coins == null || coins <= 0 ||
                    coins > maxPerTransaction || coins > remainingToday) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Amount exceeds the Owner-granted transaction or daily limit.')));
                  return;
                }
                Navigator.pop(dialogContext, true);
              }, child: const Text('ALLOCATE STOCK')),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
      final result = await Backend.client.rpc('admin_allocate_topup_agent_coins', params: {
        'p_member_id': selectedMember,
        'p_coins': int.parse(amount.text.trim()),
      });
      final response = result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{};
      if (response['success'] != true) throw StateError('The server did not confirm stock allocation.');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          'Stock allocated. New agent balance: ' + (response['topup_balance_coins'] ?? 0).toString() + ' Coins.',
        )));
      }
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Agency stock allocation failed: ' + error.toString())));
    } finally {
      amount.dispose();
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
    if (permissions['view_reports'] == true || permissions['manage_users'] == true) {
      actions.add(_actionButton(
        context,
        'view_reports',
        Icons.flag_outlined,
        'REVIEW USER REPORTS',
      ));
    }
    if (permissions['review_hosts'] == true) {
      actions.add(_actionButton(
        context,
        'review_hosts',
        Icons.verified_user_outlined,
        'REVIEW HOST VERIFICATIONS',
      ));
    }
    if (permissions['manage_topups'] == true) {
      actions.add(_actionButton(
        context,
        'agency_stock',
        Icons.inventory_2_outlined,
        'ALLOCATE AGENCY TOP-UP STOCK',
      ));
    }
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
          onPressed: () {
            if (action == 'agency_stock') {
              _allocateTopupStock(context);
            } else if (action == 'review_hosts') {
              _reviewHosts(context);
            } else if (action == 'view_reports') {
              _reviewReports(context);
            } else {
              _openAction(context, action);
            }
          },
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
    );
  }
}
