import 'dart:async';

import 'package:flutter/material.dart';

import 'api_service.dart';

class UserHistoryPage extends StatefulWidget {
  const UserHistoryPage({super.key, required this.api, required this.user});

  final ApiService api;
  final UserSession user;

  @override
  State<UserHistoryPage> createState() => _UserHistoryPageState();
}

class _UserHistoryPageState extends State<UserHistoryPage> {
  List<UserHistoryEntry> _entries = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await widget.api.getUserHistory(user: widget.user);
      if (mounted) setState(() => _entries = entries);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  IconData _iconFor(String eventType) => switch (eventType) {
    'coupon_published' => Icons.publish_rounded,
    'proof_published' => Icons.verified_outlined,
    'network_created' => Icons.add_business_outlined,
    'network_joined' => Icons.group_add_rounded,
    'network_followed' => Icons.favorite_border_rounded,
    'coupon_purchase' => Icons.shopping_bag_outlined,
    'coupon_sale' || 'coupon_sale_manual' => Icons.payments_outlined,
    'withdrawal' => Icons.account_balance_wallet_outlined,
    _ => Icons.history_rounded,
  };

  String _statusLabel(String status) => switch (status.toUpperCase()) {
    'SUCCESSFUL' || 'PUBLISHED' || 'ACTIVE' || 'PAID' => 'Terminé',
    'PENDING' || 'REQUESTED' => 'En attente',
    'FAILED' => 'Échoué',
    'APPROVED' => 'Approuvé',
    'REJECTED' => 'Refusé',
    _ => status,
  };

  String _formatDate(String value) {
    if (value.isEmpty) return '';
    return value.replaceFirst('T', ' ').split('.').first;
  }

  String _formatAmount(int amount) {
    final digits = amount.abs().toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ' ',
    );
    return '$digits FCFA';
  }

  Future<void> _hideEntry(UserHistoryEntry entry) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer de l’historique ?'),
        content: const Text(
          'Cette entrée sera masquée uniquement dans ton historique. '
          'Les paiements et les écritures du compte restent conservés.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Masquer'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      await widget.api.deleteUserHistoryEntry(
        user: widget.user,
        historyKey: entry.historyKey,
      );
      if (mounted) {
        setState(() {
          _entries.removeWhere(
            (candidate) => candidate.historyKey == entry.historyKey,
          );
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
        children: [
          Text(
            'Historique du compte',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tes publications, réseaux et transactions importantes.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          if (_loading && _entries.isEmpty)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Card(
              color: colors.errorContainer,
              child: ListTile(
                leading: Icon(Icons.error_outline, color: colors.error),
                title: Text(_error!),
                trailing: IconButton(
                  tooltip: 'Réessayer',
                  onPressed: () => unawaited(_load()),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
            )
          else if (_entries.isEmpty)
            Card(
              color: colors.surfaceContainerLow,
              child: const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Aucune activité importante pour le moment. '
                  'Tes publications, activités réseau et transactions '
                  'apparaîtront ici.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            ..._entries.map(
              (entry) => Card(
                color: colors.surfaceContainerLow,
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: colors.primaryContainer,
                    child: Icon(
                      _iconFor(entry.eventType),
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  title: Text(
                    entry.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      [
                        entry.description,
                        if (entry.status.isNotEmpty) _statusLabel(entry.status),
                        _formatDate(entry.createdAt),
                      ].where((value) => value.isNotEmpty).join(' • '),
                    ),
                  ),
                  trailing: entry.amount == null && entry.historyKey.isEmpty
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (entry.amount != null)
                              Text(
                                _formatAmount(entry.amount!),
                                style: TextStyle(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            if (entry.historyKey.isNotEmpty)
                              IconButton(
                                tooltip: 'Masquer de l’historique',
                                onPressed: () => _hideEntry(entry),
                                icon: const Icon(Icons.delete_outline_rounded),
                              ),
                          ],
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
