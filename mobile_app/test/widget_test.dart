import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/api_service.dart';
import 'package:mobile_app/main.dart';
import 'package:mobile_app/moments_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void _mockSecureStorage(WidgetTester tester, Map<String, String> values) {
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    final arguments = call.arguments is Map
        ? Map<Object?, Object?>.from(call.arguments as Map)
        : <Object?, Object?>{};
    final key = arguments['key'] as String?;
    switch (call.method) {
      case 'read':
        return key == null ? null : values[key];
      case 'write':
        if (key != null) values[key] = arguments['value'] as String;
        return null;
      case 'delete':
        if (key != null) values.remove(key);
        return null;
      case 'readAll':
        return Map<String, String>.from(values);
      default:
        return null;
    }
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    ),
  );
}

_TestVideoPlayerPlatform _mockVideoPlayer() {
  final original = VideoPlayerPlatform.instance;
  final fake = _TestVideoPlayerPlatform();
  VideoPlayerPlatform.instance = fake;
  addTearDown(() => VideoPlayerPlatform.instance = original);
  return fake;
}

class _TestVideoPlayerPlatform extends VideoPlayerPlatform {
  int _nextPlayerId = 0;
  final Map<int, StreamController<VideoEvent>> _streams = {};
  final Map<int, Duration> _positions = {};
  final Duration _duration = const Duration(seconds: 30);

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final playerId = _nextPlayerId++;
    final stream = StreamController<VideoEvent>.broadcast();
    _streams[playerId] = stream;
    Timer.run(() {
      stream.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          size: const Size(640, 360),
          duration: _duration,
        ),
      );
    });
    return playerId;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _streams[playerId]!.stream;

  void completePlayback() {
    for (final stream in _streams.values) {
      stream.add(VideoEvent(eventType: VideoEventType.completed));
    }
  }

  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
    int playerId,
    bool preventsDisplaySleepDuringVideoPlayback,
  ) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> play(int playerId) async {
    _streams[playerId]!.add(
      VideoEvent(
        eventType: VideoEventType.isPlayingStateUpdate,
        isPlaying: true,
      ),
    );
  }

  @override
  Future<void> pause(int playerId) async {
    _streams[playerId]!.add(
      VideoEvent(
        eventType: VideoEventType.isPlayingStateUpdate,
        isPlaying: false,
      ),
    );
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      _positions[playerId] ?? Duration.zero;

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    _positions[playerId] = position;
  }

  @override
  Future<void> dispose(int playerId) async {
    await _streams[playerId]?.close();
    _streams.remove(playerId);
  }

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);
}

void main() {
  test('selects payment methods from the registration phone country code', () {
    final ivoryCoast = paymentMethodsForPhone('+225 07 00 00 00');
    final togo = paymentMethodsForPhone('+228 90 00 00 00');
    final kenya = paymentMethodsForPhone('00254 700 000 000');
    final unknown = paymentMethodsForPhone('');

    expect(ivoryCoast.map((method) => method.$1), contains('Wave'));
    expect(ivoryCoast.map((method) => method.$1), contains('Orange Money'));
    expect(togo.map((method) => method.$1), contains('TMoney'));
    expect(togo.map((method) => method.$1), contains('Flooz'));
    expect(kenya.map((method) => method.$1), contains('M-Pesa'));
    expect(unknown.map((method) => method.$1).toList(), [
      'Visa / Mastercard',
      'Virement bancaire',
    ]);
  });

  testWidgets('requires every field when creating an account', (tester) async {
    final api = ApiService(
      client: MockClient((_) async => throw StateError('Unexpected request')),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccountForm(api: api, onAuthenticated: (_) {}),
        ),
      ),
    );

    final createAccountToggle = find.text('Nouveau ici ? Créer un compte');
    await tester.ensureVisible(createAccountToggle);
    await tester.tap(createAccountToggle);
    await tester.pumpAndSettle();
    final createAccountButton = find.text('Créer mon compte');
    await tester.ensureVisible(createAccountButton);
    await tester.tap(createAccountButton);
    await tester.pumpAndSettle();

    expect(find.text('Champ obligatoire'), findsNWidgets(2));
    expect(find.text('Mot de passe obligatoire'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'Nouveau membre');
    await tester.enterText(find.byType(TextFormField).at(1), '+22890000000');
    await tester.enterText(find.byType(TextFormField).at(2), '12345');
    await tester.tap(createAccountButton);
    await tester.pumpAndSettle();
    expect(find.text('6 caractères minimum'), findsOneWidget);
  });

  testWidgets('deletes an account after password confirmation', (tester) async {
    http.Request? capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({'status': 'success'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 5,
      name: 'Membre',
      email: 'membre@example.com',
      role: 'USER',
      isVip: false,
      token: 'b' * 64,
    );
    var accountDeleted = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => AccountSettingsSheet(
                  api: api,
                  user: user,
                  onUpdated: (_) {},
                  onDeleted: () async => accountDeleted = true,
                ),
              ),
              child: const Text('Ouvrir les réglages'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ouvrir les réglages'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.descendant(
        of: find.byType(AccountSettingsSheet),
        matching: find.byType(ListView),
      ),
      const Offset(0, -1800),
    );
    await tester.pumpAndSettle();
    final deleteButton = find.text('Supprimer mon compte');
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'mot-de-passe',
    );
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(of: dialog, matching: find.byType(FilledButton)),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Supprimer mon compte')),
    );
    await tester.pumpAndSettle();

    expect(capturedRequest, isNotNull);
    expect(accountDeleted, isTrue);
    final payload = jsonDecode(capturedRequest!.body) as Map<String, dynamic>;
    expect(payload['action'], 'delete_account');
    expect(payload['password'], 'mot-de-passe');
  });

  testWidgets('comment author can delete their own comment', (tester) async {
    final requests = <http.Request>[];
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        final action =
            request.url.queryParameters['action'] ??
            (jsonDecode(request.body) as Map<String, dynamic>)['action'];
        if (action == 'get_coupon_comments') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'comments': [
                {
                  'id': 17,
                  'user_id': 2,
                  'author_name': 'Membre',
                  'content': 'Mon commentaire',
                  'created_at': '2026-12-01 10:00:00',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(action, 'delete_coupon_comment');
        return http.Response(
          jsonEncode({'status': 'success'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 2,
      name: 'Membre',
      email: 'membre@example.com',
      role: 'USER',
      isVip: false,
      token: 'c' * 64,
    );
    final coupon = Coupon(
      id: '42',
      title: 'Coupon test',
      sport: 'Football',
      bookingCode: 'CODE42',
      bookmaker: '1xBet',
      odds: 2.4,
      price: 'Gratuit',
      status: 'PENDING',
      publisherName: 'Auteur',
      authorUserId: 9,
      isVip: false,
      matchDetails: '',
      description: '',
      photoUri: '',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CouponDetailsSheet(
            coupon: coupon,
            api: api,
            user: user,
            onPurchase: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -1200),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mon commentaire'), findsOneWidget);
    await tester.tap(find.byTooltip('Supprimer le commentaire'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();

    expect(find.text('Mon commentaire'), findsNothing);
    expect(
      requests.any(
        (request) =>
            request.method == 'POST' &&
            (jsonDecode(request.body) as Map<String, dynamic>)['action'] ==
                'delete_coupon_comment',
      ),
      isTrue,
    );
  });

  testWidgets('coupon publish form uses the shared blurred background', (
    tester,
  ) async {
    final api = ApiService(
      client: MockClient((_) async => throw StateError('Unexpected request')),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 2,
      name: 'Membre',
      email: 'membre@example.com',
      role: 'USER',
      isVip: false,
      token: 'd' * 64,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CouponPublishForm(api: api, user: user, onPublished: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsOneWidget);
  });

  testWidgets('create network sheet uses the shared blurred background', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ukb_has_authenticated_before': true,
    });
    final storedSession = {
      'id': 42,
      'name': 'Membre',
      'email': 'member@example.com',
      'phone': '+22890000000',
      'role': 'USER',
      'is_vip': false,
      'notifications_enabled': true,
      'session_token': 'e' * 64,
    };
    _mockSecureStorage(tester, {'ukb_user_session': jsonEncode(storedSession)});
    final api = ApiService(
      client: MockClient((request) async {
        final action =
            request.url.queryParameters['action'] ??
            (request.body.isEmpty
                ? null
                : (jsonDecode(request.body) as Map<String, dynamic>)['action']);
        if (action == 'get_current_user') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'user': {
                'id': 42,
                'name': 'Membre',
                'email': 'member@example.com',
                'phone': '+22890000000',
                'role': 'USER',
                'is_vip': false,
                'notifications_enabled': true,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'health_check') {
          return http.Response(
            jsonEncode({'status': 'success'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'get_notifications') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'notifications': [],
              'unread_count': 0,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'get_networks') {
          return http.Response(
            jsonEncode({'status': 'success', 'networks': []}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'coupons': [],
            'proofs': [],
            'networks': [],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Réseaux'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('network-promotion-image')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('network-promotion-barrier')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('network-promotion-image')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Fermer la publicité'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('network-promotion-image')), findsNothing);
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Créer un réseau'), findsOneWidget);
    expect(find.byType(ImageFiltered), findsOneWidget);
  });

  testWidgets('shows a dismissible services promotion after registration', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockSecureStorage(tester, {});
    final videoPlayer = _mockVideoPlayer();
    final api = ApiService(
      client: MockClient((request) async {
        final action =
            request.url.queryParameters['action'] ??
            (jsonDecode(request.body) as Map<String, dynamic>)['action'];
        if (action == 'register') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'user': {
                'id': 12,
                'name': 'Nouveau membre',
                'phone': '+22890000000',
                'role': 'USER',
                'is_vip': false,
                'is_new_user': true,
              },
              'session_token': 'a' * 64,
            }),
            200,
          );
        }
        if (action == 'get_notifications') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'notifications': [],
              'unread_count': 0,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'coupons': [],
            'proofs': [],
            'networks': [],
          }),
          200,
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer mon compte'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    videoPlayer.completePlayback();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(
              FilledButton,
              'Continuer vers la création du compte',
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Continuer vers la création du compte'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Nouveau membre');
    await tester.enterText(find.byType(TextFormField).at(1), '+22890000000');
    await tester.enterText(find.byType(TextFormField).at(2), 'password123');
    final registerButton = find.text('Créer mon compte');
    await tester.ensureVisible(registerButton);
    await tester.tap(registerButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('services-promotion-image')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('services-promotion-barrier')),
      findsOneWidget,
    );
    final promotionRect = tester.getRect(
      find.byKey(const ValueKey('services-promotion-card')),
    );
    expect(promotionRect.width, lessThanOrEqualTo(280));
    expect(promotionRect.height, lessThanOrEqualTo(280));
    expect(
      promotionRect.center.dx,
      closeTo(
        tester.view.physicalSize.width / tester.view.devicePixelRatio / 2,
        1,
      ),
    );
    expect(
      promotionRect.center.dy,
      closeTo(
        tester.view.physicalSize.height / tester.view.devicePixelRatio / 2,
        1,
      ),
    );
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('services-promotion-image')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Fermer la publicité'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('services-promotion-image')),
      findsNothing,
    );
  });

  testWidgets('shows centered sign-up and login choices to a guest', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockSecureStorage(tester, {});
    final videoPlayer = _mockVideoPlayer();
    final api = ApiService(
      client: MockClient((request) async {
        final action = request.url.queryParameters['action'];
        if (action == 'health_check') {
          return http.Response(
            jsonEncode({'status': 'success'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'get_free_coupons') {
          return http.Response(
            jsonEncode({'status': 'success', 'coupons': []}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'get_networks') {
          return http.Response(
            jsonEncode({'status': 'success', 'networks': []}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(action, 'get_all');
        return http.Response(
          jsonEncode({
            'status': 'success',
            'coupons': [
              {
                'id': 1,
                'title': 'Sélection du jour',
                'sport': 'Football',
                'booking_code': 'ABC123',
                'bookmaker': '1xBet',
                'odds': 2.45,
                'price': 'Gratuit',
                'publisher_name': 'Tipster UKB',
                'is_vip': 0,
              },
            ],
            'proofs': [],
            'networks': [],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();

    expect(find.byType(AppBar), findsNothing);
    expect(find.byTooltip('Mon compte'), findsNothing);
    expect(find.byTooltip('Notifications'), findsNothing);
    expect(find.byTooltip('Rechercher'), findsNothing);
    expect(find.byKey(const ValueKey('landing-brand-logo')), findsOneWidget);
    expect(find.text('Ukb_Service'), findsOneWidget);
    expect(
      find.text(
        'Crée ton compte ou connecte-toi pour rejoindre la communauté.',
      ),
      findsOneWidget,
    );
    expect(find.text('Créer mon compte'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Bienvenue chez UKB_SERVICE'), findsNothing);
    expect(find.text('Coupons du jour'), findsNothing);
    expect(find.text('Sélection du jour'), findsNothing);
    expect(
      tester
          .widget<NavigationBar>(find.byType(NavigationBar))
          .destinations
          .map((destination) => (destination as NavigationDestination).label)
          .toList(),
      ['Découvrir', 'Historique', 'Publier', 'Moments', 'Réseaux'],
    );
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).backgroundColor,
      const Color(0xFF0B2A58),
    );
    final theme = Theme.of(tester.element(find.byType(NavigationBar)));
    expect(theme.colorScheme.primary, isNot(const Color(0xFF0B2A58)));
    expect(theme.scaffoldBackgroundColor, isNot(const Color(0xFF0B2A58)));
    await tester.tap(find.text('Créer mon compte'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('Publicité avant inscription'), findsOneWidget);
    expect(
      find.text('Regarde cette vidéo avant de créer ton compte.'),
      findsOneWidget,
    );
    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(find.text('Continuer vers la création du compte'), findsOneWidget);
    expect(find.text('Nom complet'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(
              FilledButton,
              'Continuer vers la création du compte',
            ),
          )
          .onPressed,
      isNull,
    );
    videoPlayer.completePlayback();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(
              FilledButton,
              'Continuer vers la création du compte',
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Continuer vers la création du compte'));
    await tester.pumpAndSettle();
    expect(find.text('Nom complet'), findsOneWidget);
    expect(
      find.text('Crée ton compte pour rejoindre la communauté'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouveau ici ? Créer un compte'));
    await tester.pumpAndSettle();
    expect(find.text('Publicité avant inscription'), findsOneWidget);
    await tester.tap(find.byTooltip('Annuler'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouveau ici ? Créer un compte'));
    await tester.pumpAndSettle();
    expect(find.text('Publicité avant inscription'), findsOneWidget);
    await tester.tap(find.byTooltip('Annuler'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    expect(find.text('Nom complet'), findsNothing);
    expect(
      find.text('Connecte-toi pour publier tes sélections'),
      findsOneWidget,
    );
  });

  testWidgets('discovery tiles open coupons and empty categories', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final secureValues = <String, String>{
      'ukb_user_session': jsonEncode({
        'id': 42,
        'name': 'Membre',
        'phone': '+22890000000',
        'role': 'USER',
        'is_vip': false,
        'notifications_enabled': true,
        'session_token': 'a' * 64,
      }),
    };
    _mockSecureStorage(tester, secureValues);
    final requestedActions = <String>[];
    final api = ApiService(
      client: MockClient((request) async {
        final action = request.url.queryParameters['action'] ?? '';
        requestedActions.add(action);
        switch (action) {
          case 'health_check':
            return http.Response(jsonEncode({'status': 'success'}), 200);
          case 'get_current_user':
            return http.Response(
              jsonEncode({
                'status': 'success',
                'user': {
                  'id': 42,
                  'name': 'Membre',
                  'phone': '+22890000000',
                  'role': 'USER',
                  'is_vip': false,
                  'notifications_enabled': true,
                },
              }),
              200,
            );
          case 'get_all':
            return http.Response(
              jsonEncode({
                'status': 'success',
                'coupons': [
                  {
                    'id': 1,
                    'title': 'Coupon publié',
                    'sport': 'Football',
                    'booking_code': 'CODE123',
                    'bookmaker': '1xBet',
                    'odds': 2.2,
                    'price': 'Gratuit',
                    'publisher_name': 'Membre',
                    'is_vip': 0,
                  },
                ],
                'proofs': [],
                'networks': [],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          case 'get_today_sports_predictions':
            return http.Response(
              jsonEncode({
                'status': 'success',
                'data': {
                  'date': '2026-12-08',
                  'timezone': 'Africa/Lome',
                  'matches': [
                    {
                      'id': 'api-football-1',
                      'kickoff': '2026-12-08T19:00:00+00:00',
                      'event_type': 'League',
                      'league': 'Championnat',
                      'league_country': 'Togo',
                      'league_round': 'Journée 1',
                      'venue': 'Stade',
                      'venue_city': 'Lomé',
                      'status': 'Not Started',
                      'home_team': 'Equipe A',
                      'home_logo': '',
                      'away_team': 'Equipe B',
                      'away_logo': '',
                      'sources': ['API-Football'],
                      'predictions': [
                        {
                          'source': 'API-Football',
                          'recommendation': 'Equipe A',
                          'confidence_percent': 60,
                          'probabilities': {
                            'domicile': 60,
                            'nul': 25,
                            'extérieur': 15,
                          },
                        },
                      ],
                      'bookmaker_odds': [
                        {
                          'bookmaker': 'Bookmaker A',
                          'markets': [
                            {
                              'name': 'Résultat du match',
                              'options': [
                                {'name': 'Equipe A', 'odd': 1.8},
                                {'name': 'Nul', 'odd': 3.2},
                              ],
                            },
                          ],
                        },
                      ],
                    },
                  ],
                  'warnings': [],
                  'cached': false,
                  'stale': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          case 'get_free_coupons':
            return http.Response(
              jsonEncode({'status': 'success', 'coupons': []}),
              200,
            );
          case 'get_networks':
            return http.Response(
              jsonEncode({'status': 'success', 'networks': []}),
              200,
            );
          case 'get_notifications':
            return http.Response(
              jsonEncode({
                'status': 'success',
                'notifications': [],
                'unread_count': 0,
              }),
              200,
            );
          default:
            return http.Response(jsonEncode({'status': 'success'}), 200);
        }
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();

    expect(find.text('Mes coupons'), findsOneWidget);
    expect(find.text('Jeux & Activités'), findsOneWidget);
    expect(find.text('Nos pronostics'), findsOneWidget);
    expect(find.text('Matchs et estimations du jour'), findsNothing);
    expect(find.text('À découvrir bientôt'), findsNothing);
    expect(find.text('Mon Réseau'), findsOneWidget);
    expect(find.text('Récompenses'), findsOneWidget);
    expect(find.text('Coupon publié'), findsNothing);
    expect(requestedActions, contains('get_all'));

    await tester.tap(find.text('Mes coupons'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(
      find.text('Tous les coupons publiés par la communauté'),
      findsOneWidget,
    );
    expect(
      find.text('Coupon publié'),
      findsOneWidget,
      reason:
          'Visible text: ${tester.widgetList<Text>(find.byType(Text)).map((widget) => widget.data).toList()}',
    );

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nos pronostics'));
    await tester.pumpAndSettle();
    expect(
      find.text('Matchs et analyses du jour • API-Football'),
      findsOneWidget,
    );
    expect(find.text('Equipe A'), findsOneWidget);
    expect(requestedActions, contains('get_today_sports_predictions'));
    await tester.tap(find.text('Equipe A'));
    await tester.pumpAndSettle();
    expect(find.text('Type de match'), findsOneWidget);
    expect(find.text('Analyses probables'), findsOneWidget);
    await tester.ensureVisible(
      find.byType(DropdownButtonFormField<String>).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bookmaker A').last);
    await tester.pumpAndSettle();
    expect(find.byType(RadioListTile<String>), findsAtLeastNWidgets(1));
    await tester.tap(find.byType(RadioListTile<String>).first);
    await tester.pumpAndSettle();
    final addSelection = find.textContaining('Ajouter à Mes coupons');
    await tester.ensureVisible(addSelection);
    await tester.tap(addSelection);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 match(s) • Bookmaker A'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open-sports-coupon')));
    await tester.pumpAndSettle();
    expect(find.text('1 match(s) sélectionné(s)'), findsOneWidget);
    expect(find.text('1.80'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jeux & Activités'));
    await tester.pumpAndSettle();
    expect(
      find.text('Aucun jeu ni activité disponible pour le moment.'),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -320));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Récompenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Récompenses'));
    await tester.pumpAndSettle();
    expect(
      find.text('Aucune récompense disponible pour le moment.'),
      findsOneWidget,
    );
  });

  testWidgets('registration password is hidden until the eye is tapped', (
    tester,
  ) async {
    final api = ApiService(
      client: MockClient((_) async => http.Response('{}', 200)),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccountForm(api: api, onAuthenticated: (_) {}),
        ),
      ),
    );
    await tester.tap(find.text('Nouveau ici ? Créer un compte'));
    await tester.pumpAndSettle();

    expect(find.text('Nom complet'), findsOneWidget);
    expect(find.text('Numéro de téléphone'), findsOneWidget);
    expect(find.text('Adresse e-mail'), findsNothing);
    expect(find.text('Continuer avec Google'), findsNothing);
    final passwordField = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(passwordField).obscureText, isTrue);
    await tester.tap(find.byTooltip('Afficher le mot de passe'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(passwordField).obscureText, isFalse);
    await tester.tap(find.byTooltip('Masquer le mot de passe'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(passwordField).obscureText, isTrue);
  });

  testWidgets('moment authors can delete posts and write beyond 4000 chars', (
    tester,
  ) async {
    final token = 'f' * 64;
    final requestedActions = <String>[];
    final api = ApiService(
      client: MockClient((request) async {
        final action =
            request.url.queryParameters['action'] ??
            (request.method == 'POST'
                ? (jsonDecode(request.body) as Map<String, dynamic>)['action']
                : '');
        requestedActions.add('$action');
        if (action == 'get_public_moments') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'moments': [
                {
                  'id': 14,
                  'user_id': 7,
                  'author_name': 'Awa',
                  'post_type': 'TEXT',
                  'content': 'Souvenir à supprimer',
                  'created_at': '2026-12-08 19:00:00',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'status': 'success'}), 200);
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 7,
      name: 'Awa',
      email: 'awa@example.com',
      role: 'USER',
      isVip: false,
      token: token,
    );
    expect(
      (await api.getPublicMoments()).single.content,
      'Souvenir à supprimer',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MomentsPage(api: api, user: user, onLogin: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requestedActions, contains('get_public_moments'));
    expect(find.text('Souvenir à supprimer'), findsOneWidget);
    await tester.tap(find.byTooltip('Supprimer ma publication'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer').last);
    await tester.pumpAndSettle();

    expect(requestedActions, contains('delete_public_moment'));
    expect(find.text('Souvenir à supprimer'), findsNothing);

    await tester.tap(find.text('Partager'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).maxLength, isNull);
  });

  testWidgets('keeps the app PIN outside the appearance screen', (
    tester,
  ) async {
    var darkModeEnabled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppearanceSettingsSheet(
            palette: 'blue',
            background: 'blue',
            darkMode: false,
            onAppearanceChanged:
                ({
                  required palette,
                  required background,
                  required darkMode,
                }) async {
                  darkModeEnabled = darkMode;
                },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fond d’écran'), findsOneWidget);
    expect(find.text('Code secret de l’application'), findsNothing);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(darkModeEnabled, isTrue);
  });

  testWidgets('keeps the PIN and lets the user enable and disable it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ukb_has_authenticated_before': true,
    });
    final storedSession = {
      'id': 42,
      'name': 'Membre rétabli',
      'email': 'member@example.com',
      'phone': '+22890000000',
      'role': 'USER',
      'is_vip': false,
      'notifications_enabled': true,
      'session_token': 'a' * 64,
    };
    final secureValues = <String, String>{
      'ukb_user_session': jsonEncode(storedSession),
      'ukb_app_lock_code_42': '654321',
    };
    _mockSecureStorage(tester, secureValues);
    final api = ApiService(
      client: MockClient((request) async {
        final action = request.url.queryParameters['action'];
        if (action == 'get_current_user') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'user': {
                'id': 42,
                'name': 'Membre rétabli',
                'email': 'member@example.com',
                'phone': '+22890000000',
                'role': 'USER',
                'is_vip': false,
                'notifications_enabled': true,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'get_notifications') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'notifications': [],
              'unread_count': 0,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'coupons': [],
            'proofs': [],
            'networks': [],
          }),
          200,
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();
    expect(find.text('Connexion requise'), findsNothing);
    expect(find.text('Application verrouillée'), findsNothing);
    expect(secureValues['ukb_app_lock_code_42'], '654321');
    await tester.tap(find.byTooltip('Mon compte'));
    await tester.pumpAndSettle();
    expect(find.text('Membre rétabli'), findsOneWidget);
    expect(find.text('Verrouillage par code PIN'), findsOneWidget);
    await tester.tap(find.text('Verrouillage par code PIN'));
    await tester.pumpAndSettle();
    expect(find.text('Activer le code PIN'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(secureValues['ukb_app_lock_enabled_42'], 'true');
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(secureValues['ukb_app_lock_enabled_42'], 'false');
    expect(secureValues['ukb_app_lock_code_42'], '654321');
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(secureValues['ukb_app_lock_enabled_42'], 'true');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Application verrouillée'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '654321');
    await tester.tap(find.text('Déverrouiller'));
    await tester.pumpAndSettle();
    expect(find.text('Application verrouillée'), findsNothing);
  });

  testWidgets('explicit logout returns to the public home page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ukb_has_authenticated_before': true,
    });
    final secureValues = <String, String>{
      'ukb_user_session': jsonEncode({
        'id': 42,
        'name': 'Membre',
        'email': 'member@example.com',
        'phone': '+22890000000',
        'role': 'USER',
        'is_vip': false,
        'notifications_enabled': true,
        'session_token': 'a' * 64,
      }),
    };
    _mockSecureStorage(tester, secureValues);
    final api = ApiService(
      client: MockClient((request) async {
        final action =
            request.url.queryParameters['action'] ??
            (request.body.isEmpty
                ? null
                : (jsonDecode(request.body) as Map<String, dynamic>)['action']);
        if (action == 'get_current_user') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'user': {
                'id': 42,
                'name': 'Membre',
                'email': 'member@example.com',
                'phone': '+22890000000',
                'role': 'USER',
                'is_vip': false,
                'notifications_enabled': true,
              },
            }),
            200,
          );
        }
        if (action == 'get_notifications') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'notifications': [],
              'unread_count': 0,
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'coupons': [],
            'proofs': [],
            'networks': [],
          }),
          200,
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mon compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se déconnecter'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Se déconnecter'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('landing-brand-logo')), findsOneWidget);
    expect(find.text('Créer mon compte'), findsOneWidget);
    expect(find.text('Coupons du jour'), findsNothing);
    expect(find.text('Bienvenue chez UKB_SERVICE'), findsNothing);
    expect(find.text('Connexion requise'), findsNothing);
    expect(find.text('Nouveau ici ? Créer un compte'), findsNothing);
    expect(secureValues, isEmpty);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        'ukb_has_authenticated_before',
      ),
      isNull,
    );
  });

  testWidgets('requires the PIN on startup only when it is enabled', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ukb_has_authenticated_before': true,
    });
    final savedSession = {
      'id': 42,
      'name': 'Membre rétabli',
      'email': 'member@example.com',
      'phone': '+22890000000',
      'role': 'USER',
      'is_vip': false,
      'notifications_enabled': true,
      'session_token': 'a' * 64,
    };
    final secureValues = <String, String>{
      'ukb_user_session': jsonEncode(savedSession),
      'ukb_app_lock_code_42': '123456',
      'ukb_app_lock_enabled_42': 'true',
    };
    _mockSecureStorage(tester, secureValues);
    final api = ApiService(
      client: MockClient((request) async {
        final action = request.url.queryParameters['action'];
        if (action == 'get_current_user') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'user': {
                'id': 42,
                'name': 'Membre rétabli',
                'email': 'member@example.com',
                'phone': '+22890000000',
                'role': 'USER',
                'is_vip': false,
                'notifications_enabled': true,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'coupons': [],
            'proofs': [],
            'networks': [],
            'notifications': [],
            'unread_count': 0,
          }),
          200,
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();

    expect(find.text('Application verrouillée'), findsOneWidget);
    expect(find.text('Connexion requise'), findsNothing);
    expect(secureValues['ukb_app_lock_code_42'], '123456');
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Déverrouiller'));
    await tester.pumpAndSettle();
    expect(find.text('Application verrouillée'), findsNothing);
  });

  testWidgets('shows an explicit message when the API is unavailable', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockSecureStorage(tester, {});
    final api = ApiService(
      client: MockClient((request) async {
        if (request.url.queryParameters['action'] == 'health_check') {
          return http.Response('unavailable', 503);
        }
        return http.Response(
          jsonEncode({'status': 'success', 'coupons': [], 'proofs': []}),
          200,
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();

    expect(find.text('Connexion à l’API impossible'), findsOneWidget);
    expect(find.text('Erreur du serveur (503).'), findsOneWidget);
    expect(find.byKey(const ValueKey('startup-brand-logo')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('startup-brand-logo')),
        matching: find.byType(ClipOval),
      ),
      findsWidgets,
    );
  });

  testWidgets('requires sign-in when a returning member has no saved session', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ukb_has_authenticated_before': true,
    });
    _mockSecureStorage(tester, {});
    final api = ApiService(
      client: MockClient((request) async {
        switch (request.url.queryParameters['action']) {
          case 'health_check':
            return http.Response(
              jsonEncode({'status': 'success'}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          case 'get_free_coupons':
            return http.Response(
              jsonEncode({'status': 'success', 'coupons': []}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          case 'get_networks':
            return http.Response(
              jsonEncode({'status': 'success', 'networks': []}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          default:
            return http.Response(
              jsonEncode({
                'status': 'success',
                'coupons': [],
                'proofs': [],
                'networks': [],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
        }
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await tester.pumpWidget(UkbServiceApp(apiService: api));
    await tester.pumpAndSettle();

    expect(find.text('Connexion requise'), findsOneWidget);
    expect(find.text('Bienvenue chez UKB_SERVICE'), findsNothing);
    expect(find.text('Se connecter'), findsOneWidget);
  });
}
