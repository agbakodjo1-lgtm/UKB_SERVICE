import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/api_service.dart';
import 'package:mobile_app/notifications_page.dart';

void main() {
  testWidgets('a used call invitation cannot be joined again', (tester) async {
    final api = ApiService(
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'status': 'success',
            'unread_count': 0,
            'notifications': [
              {
                'id': 44,
                'event_type': 'network_call',
                'title': 'Appel vidéo lancé',
                'body': 'Afi a lancé un appel vidéo.',
                'created_at': '2026-12-01 10:01:00',
                'is_read': 1,
                'call_room': 'b' * 48,
                'call_type': 'video',
                'call_joined': 1,
              },
            ],
          }),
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
      token: 'a' * 64,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          api: api,
          user: user,
          onChanged: () async {},
          onOpenCoupon: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Invitation utilisée'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNull);
  });

  testWidgets('deletes a notification after confirmation', (tester) async {
    final requests = <http.Request>[];
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        final action =
            request.url.queryParameters['action'] ??
            (jsonDecode(request.body) as Map<String, dynamic>)['action'];
        if (action == 'get_notifications') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'unread_count': 1,
              'notifications': [
                {
                  'id': 42,
                  'event_type': 'member_joined',
                  'title': 'Nouveau membre',
                  'body': 'Un membre a rejoint ton réseau.',
                  'created_at': '2026-12-01 10:00:00',
                  'is_read': 0,
                },
                {
                  'id': 43,
                  'event_type': 'network_call',
                  'title': 'Appel vidéo lancé',
                  'body': 'Afi a lancé un appel vidéo.',
                  'created_at': '2026-12-01 10:01:00',
                  'is_read': 0,
                  'call_room': 'a' * 48,
                  'call_type': 'video',
                  'call_joined': 0,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(action, 'delete_notification');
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
      token: 'a' * 64,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          api: api,
          user: user,
          onChanged: () async {},
          onOpenCoupon: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(find.text('Nouveau membre'), findsOneWidget);
    expect(find.text('Appel vidéo lancé'), findsOneWidget);
    expect(find.text('Rejoindre l’appel'), findsOneWidget);

    await tester.tap(find.byTooltip('Supprimer la notification').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();

    expect(find.text('Nouveau membre'), findsNothing);
    expect(
      requests.any(
        (request) =>
            request.method == 'POST' &&
            (jsonDecode(request.body) as Map<String, dynamic>)['action'] ==
                'delete_notification',
      ),
      isTrue,
    );
  });

  testWidgets('a read coupon notification opens its coupon on the next tap', (
    tester,
  ) async {
    var isRead = false;
    String? openedCouponId;
    final api = ApiService(
      client: MockClient((request) async {
        final action =
            request.url.queryParameters['action'] ??
            (jsonDecode(request.body) as Map<String, dynamic>)['action'];
        if (action == 'get_notifications') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'unread_count': isRead ? 0 : 1,
              'notifications': [
                {
                  'id': 42,
                  'event_type': 'coupon_published',
                  'title': 'Nouveau coupon',
                  'body': 'Un membre a publié un coupon.',
                  'created_at': '2026-12-07 12:00:00',
                  'is_read': isRead ? 1 : 0,
                  'related_id': 90,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'mark_notifications_read') {
          isRead = true;
          return http.Response(jsonEncode({'status': 'success'}), 200);
        }
        if (action == 'get_all') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'coupons': [
                {
                  'id': 90,
                  'title': 'Coupon publié',
                  'sport': 'Football',
                  'booking_code': 'CODE90',
                  'bookmaker': 'Bookmaker',
                  'odds': 2.0,
                  'price': 'Gratuit',
                  'status': 'PENDING',
                  'publisher_name': 'Membre',
                  'author_user_id': 5,
                  'is_vip': false,
                  'match_details': '',
                  'description': '',
                  'photo_uri': '',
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
      id: 2,
      name: 'Membre',
      role: 'USER',
      isVip: false,
      token: 'a' * 64,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          api: api,
          user: user,
          onChanged: () async {},
          onOpenCoupon: (coupon) => openedCouponId = coupon.id,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nouveau coupon'));
    await tester.pumpAndSettle();
    expect(isRead, isTrue);
    expect(openedCouponId, isNull);

    await tester.tap(find.text('Nouveau coupon'));
    await tester.pumpAndSettle();
    expect(openedCouponId, '90');
  });

  testWidgets('a read new-message notification opens its network discussion', (
    tester,
  ) async {
    var isRead = false;
    final api = ApiService(
      client: MockClient((request) async {
        final action =
            request.url.queryParameters['action'] ??
            (jsonDecode(request.body) as Map<String, dynamic>)['action'];
        if (action == 'get_notifications') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'unread_count': isRead ? 0 : 1,
              'notifications': [
                {
                  'id': 42,
                  'event_type': 'network_message',
                  'title': 'Nouveau message',
                  'body': 'Un membre a envoyé un message.',
                  'created_at': '2026-12-07 12:00:00',
                  'is_read': isRead ? 1 : 0,
                  'network_code': 'NET42',
                  'related_id': 90,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'mark_notifications_read') {
          isRead = true;
          return http.Response(jsonEncode({'status': 'success'}), 200);
        }
        if (action == 'get_network_messages') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'messages': [
                {
                  'id': 90,
                  'user_id': 5,
                  'sender_name': 'Membre',
                  'message_type': 'TEXT',
                  'content': 'Bonjour',
                  'created_at': '2026-12-07 12:00:00',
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
      id: 2,
      name: 'Membre',
      role: 'USER',
      isVip: false,
      token: 'a' * 64,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          api: api,
          user: user,
          onChanged: () async {},
          onOpenCoupon: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nouveau message'));
    await tester.pumpAndSettle();
    expect(isRead, isTrue);
    expect(find.text('Discussion • NET42'), findsNothing);

    await tester.tap(find.text('Nouveau message'));
    await tester.pumpAndSettle();
    expect(find.text('Discussion • NET42'), findsOneWidget);
    expect(find.text('Bonjour'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
  });
}
