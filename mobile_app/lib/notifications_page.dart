import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api_service.dart';
import 'livekit_call_page.dart';
import 'network_chat_page.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    super.key,
    required this.api,
    required this.user,
    required this.onChanged,
    required this.onOpenCoupon,
  });

  final ApiService api;
  final UserSession? user;
  final Future<void> Function() onChanged;
  final ValueChanged<Coupon> onOpenCoupon;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage>
    with WidgetsBindingObserver {
  List<AppNotification> _notifications = [];
  bool _loading = true;
  bool _requestInProgress = false;
  String? _error;
  Timer? _refreshTimer;
  final Set<int> _joiningCallIds = {};
  final Set<int> _usedCallInvitationIds = {};
  final Set<int> _openingNotificationIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_load()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_requestInProgress) return;
    final user = widget.user;
    if (user == null) {
      setState(() {
        _loading = false;
        _notifications = [];
      });
      return;
    }

    _requestInProgress = true;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.getNotifications(user: user);
      if (mounted) setState(() => _notifications = result.notifications);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      _requestInProgress = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markAllRead() async {
    final user = widget.user;
    if (user == null) return;
    try {
      await widget.api.markNotificationsRead(user: user);
      await _load();
      await widget.onChanged();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _markRead(AppNotification notification) async {
    final user = widget.user;
    if (user == null || notification.isRead) return;
    try {
      await widget.api.markNotificationsRead(
        user: user,
        notificationId: notification.id,
      );
      await _load();
      await widget.onChanged();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _onNotificationTap(AppNotification notification) async {
    if (!notification.isRead) {
      await _markRead(notification);
      return;
    }

    final user = widget.user;
    if (user == null || !_openingNotificationIds.add(notification.id)) return;
    try {
      switch (notification.eventType) {
        case 'coupon_published':
          final relatedId = notification.relatedId;
          if (relatedId == null) {
            throw const ApiException(
              'Cette notification ne contient plus le coupon associé.',
            );
          }
          final coupons = await widget.api.getCoupons();
          final matches = coupons.where((coupon) => coupon.id == '$relatedId');
          if (!mounted) return;
          if (matches.isEmpty) {
            throw const ApiException('Le coupon associé est introuvable.');
          }
          widget.onOpenCoupon(matches.first);
          break;
        case 'network_message':
          final networkCode = notification.networkCode;
          if (networkCode == null || networkCode.isEmpty) {
            throw const ApiException(
              'Cette notification ne contient pas le réseau associé.',
            );
          }
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => NetworkChatPage(
                api: widget.api,
                user: user,
                networkCode: networkCode,
                networkName: networkCode,
              ),
            ),
          );
          await widget.onChanged();
          break;
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      _openingNotificationIds.remove(notification.id);
    }
  }

  Future<void> _deleteNotification(AppNotification notification) async {
    final user = widget.user;
    if (user == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer la notification ?'),
        content: const Text('Cette action est irréversible.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.api.deleteNotification(
        user: user,
        notificationId: notification.id,
      );
      if (!mounted) return;
      setState(() {
        _notifications.removeWhere((item) => item.id == notification.id);
      });
      await widget.onChanged();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _joinCall(AppNotification notification) async {
    final user = widget.user;
    if (user == null ||
        notification.callJoined ||
        _usedCallInvitationIds.contains(notification.id) ||
        !_joiningCallIds.add(notification.id)) {
      return;
    }
    setState(() {});

    try {
      final call = await widget.api.claimNetworkCallJoin(
        user: user,
        notificationId: notification.id,
      );
      _usedCallInvitationIds.add(notification.id);
      if (!mounted) return;
      setState(() {});
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => LiveKitCallPage(
            call: call,
            networkName: notification.networkCode ?? 'Réseau',
          ),
        ),
      );
      await _load();
      await widget.onChanged();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Impossible d’ouvrir l’invitation : ${error.message}. Demande une nouvelle invitation.',
          ),
        ),
      );
    } finally {
      _joiningCallIds.remove(notification.id);
      if (mounted) setState(() {});
    }
  }

  IconData _iconFor(String eventType) => switch (eventType) {
    'member_registered' => Icons.person_add_alt_1_rounded,
    'member_joined' => Icons.group_add_rounded,
    'network_followed' => Icons.favorite_border_rounded,
    'coupon_published' => Icons.confirmation_number_outlined,
    'network_message' => Icons.forum_outlined,
    'network_call' => Icons.video_call_outlined,
    'network_created' => Icons.groups_rounded,
    'proof_published' => Icons.verified_outlined,
    _ => Icons.notifications_active_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (user != null && _notifications.any((item) => !item.isRead))
            TextButton(onPressed: _markAllRead, child: const Text('Tout lire')),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                child: Image.asset(
                  'assets/notifications_background.jpeg',
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: ColoredBox(color: Color.fromRGBO(255, 255, 255, 0.74)),
          ),
          if (user == null)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Text(
                  'Connecte-toi pour consulter tes notifications.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_loading && _notifications.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Réessayer'),
                          ),
                        ],
                      ),
                    )
                  else if (_notifications.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(30),
                      child: Text(
                        'Aucune notification pour le moment.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    ..._notifications.map(
                      (notification) => Card(
                        color: notification.isRead
                            ? Theme.of(context).colorScheme.surface
                            : Theme.of(context).colorScheme.primaryContainer,
                        child: Column(
                          children: [
                            ListTile(
                              onTap: () => _onNotificationTap(notification),
                              leading: Icon(
                                _iconFor(notification.eventType),
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              title: Text(
                                notification.title,
                                style: TextStyle(
                                  fontWeight: notification.isRead
                                      ? FontWeight.w500
                                      : FontWeight.w800,
                                ),
                              ),
                              subtitle: Text(
                                '${notification.body}\n${notification.createdAt}',
                              ),
                              isThreeLine: true,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!notification.isRead)
                                    Icon(
                                      Icons.circle,
                                      size: 10,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                                  if (notification.isRead &&
                                      const {
                                        'coupon_published',
                                        'network_message',
                                      }.contains(notification.eventType))
                                    const Icon(Icons.open_in_new_rounded),
                                  IconButton(
                                    tooltip: 'Supprimer la notification',
                                    onPressed: () =>
                                        _deleteNotification(notification),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (notification.eventType == 'network_call' &&
                                (notification.callRoom?.isNotEmpty ?? false))
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  12,
                                ),
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: FilledButton.icon(
                                    onPressed:
                                        notification.callJoined ||
                                            _usedCallInvitationIds.contains(
                                              notification.id,
                                            ) ||
                                            _joiningCallIds.contains(
                                              notification.id,
                                            )
                                        ? null
                                        : () => _joinCall(notification),
                                    icon: const Icon(Icons.video_call_rounded),
                                    label: Text(
                                      notification.callJoined ||
                                              _usedCallInvitationIds.contains(
                                                notification.id,
                                              )
                                          ? 'Invitation utilisée'
                                          : _joiningCallIds.contains(
                                              notification.id,
                                            )
                                          ? 'Ouverture…'
                                          : 'Rejoindre l’appel',
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
