import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/api_service.dart';
import 'package:mobile_app/history_page.dart';

void main() {
  testWidgets('shows account actions and transactions from the API', (
    tester,
  ) async {
    final api = ApiService(
      client: MockClient((request) async {
        expect(request.url.queryParameters['action'], 'get_user_history');
        return http.Response(
          jsonEncode({
            'status': 'success',
            'history': [
              {
                'history_key': 'payment:14',
                'event_type': 'coupon_purchase',
                'title': 'Coupon du jour',
                'description': 'Achat de coupon • tmoney_tg',
                'amount': 1500,
                'status': 'SUCCESSFUL',
                'created_at': '2026-12-04 10:00:00',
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
      role: 'USER',
      isVip: false,
      token: 'e' * 64,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserHistoryPage(api: api, user: user),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Historique du compte'), findsOneWidget);
    expect(find.text('Coupon du jour'), findsOneWidget);
    expect(
      find.text('Achat de coupon • tmoney_tg • Terminé • 2026-12-04 10:00:00'),
      findsOneWidget,
    );
    expect(find.text('1 500 FCFA'), findsOneWidget);
    expect(find.byTooltip('Masquer de l’historique'), findsOneWidget);
  });
}
