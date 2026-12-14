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
            Text('Per transaction: $maxPerTransaction Coins • Remaining today: $remainingToday Coins'),
            Text('Official rate: 1 USD = ${rate.toStringAsFixed(0)} Coins'),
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
      if (!RegExp(r'^[0-9]+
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
        final agent = agents.firstWhere((row) => row['member_id'].toString() == selectedMember);
        final receiptNo = 'ZNL-ADMIN-STOCK-${DateTime.now().toUtc().millisecondsSinceEpoch}';
        await showZoonlTopupConfirmation(context,
          title: 'Agency top-up stock allocated successfully',
          transactionNo: (result['transaction_id'] ?? receiptNo).toString(),
          recipientName: (agent['agent_name'] ?? 'Top-up Agent').toString(),
          recipientId: (agent['agent_zoonl_id'] ?? '—').toString(),
          agencyName: (agent['agency_name'] ?? 'Agency').toString(),
          coins: amount.text.trim(),
          source: 'Owner-authorized Admin',
          balance: (response['topup_balance_coins'] ?? 'Updated').toString(),
        );
      }
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Agency stock allocation failed: ' + error.toString())));
    } finally {
      amount.dispose();
    }
  }

  Future<void> _showDirectTopupHistory(BuildContext context) async {
    try {
      final raw = await Backend.client.rpc('admin_list_my_direct_topup_history', params: {'p_limit': 100});
      final rows = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('MY USER TOP-UP HISTORY'),
          content: SizedBox(width: 520, height: 440,
            child: rows.isEmpty
              ? const Center(child: Text('No user wallet top-ups recorded yet.'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final row = rows[i];
                    return Card(
                      color: const Color(0xFF20303D),
                      child: ListTile(
                        title: Text('${row['display_name'] ?? 'ZOONL User'} • ${row['amount'] ?? 0} Coins'),
                        subtitle: Text('ZOONL ID: ${row['zoonl_id'] ?? '—'} • ${row['created_at'] ?? ''}\n${row['description'] ?? ''}'),
                        isThreeLine: true,
                        trailing: IconButton(
                          tooltip: 'Open / save PDF receipt',
                          icon: const Icon(Icons.picture_as_pdf, color: _gold),
                          onPressed: () => showZoonlTopupConfirmation(context,
                            title: 'Historical Admin user wallet top-up',
                            transactionNo: (row['id'] ?? '').toString(),
                            recipientName: (row['display_name'] ?? 'ZOONL User').toString(),
                            recipientId: (row['zoonl_id'] ?? '—').toString(),
                            coins: (row['amount'] ?? 0).toString(),
                            source: 'Authorized Admin',
                            balance: 'Recorded in wallet ledger',
                          ),
                        ),
                      ),
                    );
                  },
                ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
        ),
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('User top-up history could not load: $error')),
      );
    }
  }

  Future<void> _showStockAllocationHistory(BuildContext context) async {
    try {
      final raw = await Backend.client.rpc('get_my_topup_stock_allocation_history', params: {'p_limit': 100});
      final rows = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('AGENCY STOCK ALLOCATION HISTORY'),
          content: SizedBox(width: 520, height: 440,
            child: rows.isEmpty
              ? const Center(child: Text('No stock allocations recorded yet.'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final row = rows[i];
                    return Card(
                      color: const Color(0xFF20303D),
                      child: ListTile(
                        title: Text('${row['agency_name'] ?? 'Agency'} • ${row['agent_name'] ?? 'Agent'}'),
                        subtitle: Text('Agent ID: #${row['official_topup_id'] ?? '—'} • ZOONL ID: ${row['agent_zoonl_id'] ?? '—'}\nAdded: ${row['coins_added'] ?? 0} Coins • New stock: ${row['balance_after'] ?? 0} • ${row['actor_role'] ?? 'Admin'}'),
                        isThreeLine: true,
                        trailing: IconButton(
                          tooltip: 'Open PDF receipt',
                          icon: const Icon(Icons.picture_as_pdf, color: _gold),
                          onPressed: () async {
                            await showZoonlTopupConfirmation(context,
                              title: 'Historical agency stock allocation',
                              transactionNo: (row['id'] ?? '').toString(),
                              recipientName: (row['agent_name'] ?? 'Agent').toString(),
                              recipientId: (row['agent_zoonl_id'] ?? '—').toString(),
                              agencyName: (row['agency_name'] ?? 'Agency').toString(),
                              coins: (row['coins_added'] ?? 0).toString(),
                              source: (row['actor_role'] ?? 'Admin').toString(),
                              balance: (row['balance_after'] ?? 0).toString(),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CLOSE'))],
        ),
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stock allocation history could not load: $error')),
      );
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
    if (permissions['manage_topups'] == true) {
      actions.add(_actionButton(
        context,
        'agency_stock',
        Icons.inventory_2_outlined,
        'ALLOCATE AGENCY TOP-UP STOCK',
      ));
      actions.add(_actionButton(
        context,
        'wallet_topup',
        Icons.account_balance_wallet_outlined,
        'TOP-UP USER WALLET',
      ));
      actions.add(_actionButton(
        context,
        'stock_history',
        Icons.receipt_long_outlined,
        'AGENCY STOCK HISTORY / PDF',
      ));
      actions.add(_actionButton(
        context,
        'wallet_history',
        Icons.history_rounded,
        'USER WALLET TOP-UP HISTORY / PDF',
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
          onPressed: () => action == 'agency_stock' ? _allocateTopupStock(context) : action == 'wallet_topup' ? _topupUserWallet(context) : action == 'stock_history' ? _showStockAllocationHistory(context) : action == 'wallet_history' ? _showDirectTopupHistory(context) : _openAction(context, action),
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
    );
  }
}
).hasMatch(id) || coins == null || coins <= 0) {
        throw ArgumentError('Enter a valid ZOONL ID and positive coin amount.');
      }
      final row = await Backend.client.from('user_public_profiles')
          .select('user_id,zoonl_id,display_name,username')
          .eq('zoonl_id', id).maybeSingle();
      if (row == null) throw StateError('No user found for ZOONL ID $id.');
      target = Map<String, dynamic>.from(row);
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: _panel,
          title: const Text('CONFIRM WALLET TOP-UP'),
          content: Text('Recipient: ${target?['display_name'] ?? target?['username'] ?? 'ZOONL User'}\nZOONL ID: $id\nCoins: $coins\nDaily limit and transaction limit are checked securely by the server.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('CONFIRM TOP-UP')),
          ],
        ),
      );
      if (confirmed != true) return;
      final receiptNo = 'ZNL-${DateTime.now().toUtc().millisecondsSinceEpoch}';
      final raw = await Backend.client.rpc('add_zoonl_coins', params: {
        'p_zoonl_id': id,
        'p_amount': coins,
        'p_description': 'ZOONL LIVE • Authorized Admin Top-up • Ref: $receiptNo',
      });
      final result = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      if (result['success'] != true) throw StateError('The server did not confirm the wallet credit.');
      if (!context.mounted) return;
      await showZoonlTopupConfirmation(context,
        title: 'User wallet credited successfully',
        transactionNo: receiptNo,
        recipientName: (target?['display_name'] ?? target?['username'] ?? 'ZOONL User').toString(),
        recipientId: id,
        coins: coins.toString(),
        source: 'Authorized Admin',
        balance: (result['new_balance'] ?? 'Updated').toString(),
        rate: '1 USD = ${rate.toStringAsFixed(0)} Coins',
      );
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('User wallet top-up failed: $error')),
      );
    } finally {
      zoonlId.dispose();
      amount.dispose();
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
          onPressed: () => action == 'agency_stock' ? _allocateTopupStock(context) : _openAction(context, action),
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
    );
  }
}
