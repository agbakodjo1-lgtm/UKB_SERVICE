import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/api_service.dart';

void main() {
  test('reads the new-registration marker from an auth response', () {
    final user = UserSession.fromJson({
      'id': 8,
      'name': 'Nouveau',
      'email': 'new@example.com',
      'role': 'USER',
      'is_vip': false,
      'is_new_user': true,
    }, 'a' * 64);

    expect(user.isNewlyRegistered, isTrue);
    expect(
      UserSession.fromJson({
        'id': 9,
        'name': 'Ancien',
        'email': 'old@example.com',
        'role': 'USER',
        'is_vip': false,
      }, 'b' * 64).isNewlyRegistered,
      isFalse,
    );
  });

  test('calculates withdrawal fees at every configured threshold', () {
    expect(calculateCreatorWithdrawalFee(500), 50);
    expect(calculateCreatorWithdrawalFee(999), 100);
    expect(calculateCreatorWithdrawalFee(1000), 100);
    expect(calculateCreatorWithdrawalFee(1001), 150);
    expect(calculateCreatorWithdrawalFee(4999), 750);
    expect(calculateCreatorWithdrawalFee(5000), 500);
  });

  test('multiplies bookmaker odds for the combined sports coupon', () {
    final picks = [
      SportsCouponPick(
        matchId: 'fixture-1',
        matchLabel: 'A vs B',
        league: 'Championnat',
        kickoff: '2026-12-08T19:00:00+00:00',
        bookmaker: 'Bookmaker A',
        market: 'Résultat',
        selection: 'A',
        odds: 1.5,
      ),
      SportsCouponPick(
        matchId: 'fixture-2',
        matchLabel: 'C vs D',
        league: 'Coupe',
        kickoff: '2026-12-08T20:00:00+00:00',
        bookmaker: 'Bookmaker A',
        market: 'Buts',
        selection: 'Plus de 2,5',
        odds: 2,
      ),
    ];

    expect(calculateCombinedSportsOdds(picks), 3);
  });

  test('reads notification related IDs for opening their target', () {
    final notification = AppNotification.fromJson({
      'id': 42,
      'event_type': 'coupon_published',
      'title': 'Nouveau coupon',
      'body': 'Un coupon a été publié.',
      'created_at': '2026-12-07 12:00:00',
      'is_read': 1,
      'related_id': 90,
    });

    expect(notification.relatedId, 90);
  });

  test(
    'loads public moments without requiring an authenticated session',
    () async {
      late http.Request capturedRequest;
      final api = ApiService(
        client: MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'status': 'success',
              'moments': [
                {
                  'id': 14,
                  'user_id': 7,
                  'author_name': 'Awa',
                  'post_type': 'IMAGE',
                  'content': 'Souvenir du jour',
                  'media_filename': '${'a' * 64}.jpg',
                  'created_at': '2026-12-08 10:30:00',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        endpoint: Uri.https('example.com', '/ukb_api.php'),
      );

      final moments = await api.getPublicMoments();

      expect(
        capturedRequest.url.queryParameters['action'],
        'get_public_moments',
      );
      expect(capturedRequest.headers.containsKey('Authorization'), isFalse);
      expect(moments.single.isImage, isTrue);
      expect(moments.single.content, 'Souvenir du jour');
      expect(
        api.publicMomentMediaUri(moments.single.mediaFilename!).queryParameters,
        {'action': 'get_public_moment_media', 'filename': '${'a' * 64}.jpg'},
      );
    },
  );

  test('loads today sports predictions without exposing credentials', () async {
    late http.Request capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'data': {
              'date': '2026-12-08',
              'timezone': 'Africa/Lome',
              'warnings': [],
              'cached': false,
              'stale': false,
              'matches': [
                {
                  'id': 'api-football-21',
                  'event_type': 'League',
                  'kickoff': '2026-12-08T19:00:00+00:00',
                  'league': 'Championnat',
                  'league_country': 'Togo',
                  'league_round': 'Regular Season - 1',
                  'venue': 'Stade',
                  'venue_city': 'Lomé',
                  'status': 'Not Started',
                  'home_team': 'Equipe A',
                  'home_logo': 'https://example.com/a.png',
                  'away_team': 'Equipe B',
                  'away_logo': 'https://example.com/b.png',
                  'sources': ['API-Football'],
                  'predictions': [
                    {
                      'source': 'API-Football',
                      'market': 'Résultat du match',
                      'recommendation': 'Equipe A',
                      'confidence_percent': 55.0,
                      'expected_goals_home': '1.4',
                      'expected_goals_away': '0.8',
                      'under_over': '2.5',
                      'win_or_draw': 'Oui',
                      'probabilities': {
                        'domicile': 55.0,
                        'nul': 25.0,
                        'extérieur': 20.0,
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
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    final result = await api.getTodaySportsPredictions();

    expect(
      capturedRequest.url.queryParameters['action'],
      'get_today_sports_predictions',
    );
    expect(capturedRequest.headers.containsKey('Authorization'), isFalse);
    expect(result.matches.single.homeTeam, 'Equipe A');
    expect(result.matches.single.eventType, 'League');
    expect(result.matches.single.leagueRound, 'Regular Season - 1');
    expect(
      result
          .matches
          .single
          .bookmakerOdds
          .single
          .markets
          .single
          .options
          .first
          .odds,
      1.8,
    );
    expect(
      result.matches.single.predictions.single.probabilities['domicile'],
      55,
    );
  });

  test('deletes a public moment using the owner session', () async {
    final token = 'd' * 64;
    late http.Request capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({'status': 'success', 'id': 14}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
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

    await api.deletePublicMoment(user: user, momentId: 14);

    expect(capturedRequest.method, 'POST');
    expect(jsonDecode(capturedRequest.body), {
      'action': 'delete_public_moment',
      'moment_id': 14,
    });
    expect(capturedRequest.headers['Authorization'], 'Bearer $token');
  });

  test('publishes a public text moment with the signed-in session', () async {
    final token = 'c' * 64;
    late http.Request capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({'status': 'success', 'id': 14}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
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

    await api.publishPublicMoment(
      user: user,
      postType: 'TEXT',
      content: 'Mon souvenir du jour',
    );

    final payload = jsonDecode(capturedRequest.body) as Map<String, dynamic>;
    expect(payload['action'], 'publish_public_moment');
    expect(payload['post_type'], 'TEXT');
    expect(payload['content'], 'Mon souvenir du jour');
    expect(capturedRequest.headers['Authorization'], 'Bearer $token');
  });

  test('deletes a notification using the authenticated session', () async {
    final token = 'c' * 64;
    late http.Request capturedRequest;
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
      id: 2,
      name: 'Membre',
      email: 'membre@example.com',
      role: 'USER',
      isVip: false,
      token: token,
    );

    await api.deleteNotification(user: user, notificationId: 14);

    final payload = jsonDecode(capturedRequest.body) as Map<String, dynamic>;
    expect(payload['action'], 'delete_notification');
    expect(payload['notification_id'], 14);
    expect(capturedRequest.headers['Authorization'], 'Bearer $token');
  });

  test('loads the account history using the authenticated session', () async {
    final token = 'd' * 64;
    late http.Request capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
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
      token: token,
    );

    final history = await api.getUserHistory(user: user);

    expect(capturedRequest.url.queryParameters['action'], 'get_user_history');
    expect(capturedRequest.headers['Authorization'], 'Bearer $token');
    expect(history, hasLength(1));
    expect(history.single.title, 'Coupon du jour');
    expect(history.single.historyKey, 'payment:14');
    expect(history.single.amount, 1500);
    expect(history.single.status, 'SUCCESSFUL');
  });

  test(
    'loads network win evidence and submits member emoji reactions',
    () async {
      final token = 'e' * 64;
      final requests = <http.Request>[];
      final api = ApiService(
        client: MockClient((request) async {
          requests.add(request);
          final body = request.method == 'GET'
              ? {
                  'status': 'success',
                  'wins': [
                    {
                      'id': 12,
                      'network_code': 'NET123',
                      'owner_user_id': 2,
                      'publisher_name': 'Créateur',
                      'coupon_title': 'Coupon gagné',
                      'comment': 'Gagné !',
                      'image_filename': 'capture.jpg',
                      'created_at': '2026-12-10 12:00:00',
                      'reaction_counts': {'🔥': 2},
                      'my_reaction': '🔥',
                    },
                  ],
                }
              : {'status': 'success'};
          return http.Response(
            jsonEncode(body),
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
        token: token,
      );

      final wins = await api.getNetworkCouponWins(
        user: user,
        networkCode: 'NET123',
      );
      await api.reactToNetworkCouponWin(
        user: user,
        winId: wins.single.id,
        emoji: '❤️',
      );

      expect(wins.single.couponTitle, 'Coupon gagné');
      expect(wins.single.reactionCounts['🔥'], 2);
      expect(wins.single.myReaction, '🔥');
      expect(requests.first.url.queryParameters, {
        'action': 'get_network_coupon_wins',
        'network_code': 'NET123',
      });
      expect(jsonDecode(requests.last.body), {
        'action': 'react_to_network_coupon_win',
        'win_id': 12,
        'emoji': '❤️',
      });
      expect(requests.last.headers['Authorization'], 'Bearer $token');
    },
  );

  test('deletes a published network win using the owner session', () async {
    final token = 'b' * 64;
    late http.Request request;
    final api = ApiService(
      client: MockClient((captured) async {
        request = captured;
        return http.Response(
          jsonEncode({'status': 'success', 'image_removed': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 2,
      name: 'Créateur',
      role: 'USER',
      isVip: false,
      token: token,
    );

    expect(await api.deleteNetworkCouponWin(user: user, winId: 12), isTrue);
    expect(jsonDecode(request.body), {
      'action': 'delete_network_coupon_win',
      'win_id': 12,
    });
    expect(request.headers['Authorization'], 'Bearer $token');
  });

  test('deletes network messages and reports global or local scope', () async {
    final token = 'a' * 64;
    final requests = <http.Request>[];
    var responseIndex = 0;
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        final scope = responseIndex++ == 0 ? 'everyone' : 'self';
        return http.Response(
          jsonEncode({'status': 'success', 'scope': scope}),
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
      token: token,
    );

    expect(await api.deleteNetworkMessage(user: user, messageId: 31), isTrue);
    expect(await api.deleteNetworkMessage(user: user, messageId: 32), isFalse);
    expect(
      requests.map((request) => jsonDecode(request.body)),
      everyElement({
        'action': 'delete_network_message',
        'message_id': isA<int>(),
      }),
    );
    for (final request in requests) {
      expect(request.headers['Authorization'], 'Bearer $token');
    }
  });

  test(
    'requests LiveKit credentials for callers and accepted invitations',
    () async {
      final token = 'f' * 64;
      final requests = <http.Request>[];
      final api = ApiService(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'status': 'success',
              'livekit_url': 'wss://calls.example.test',
              'livekit_token': 'signed-room-token',
              'room': 'opaque-room-id',
              'call_type': 'video',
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
        token: token,
      );

      final outgoing = await api.startNetworkCall(
        user: user,
        networkCode: 'NET123',
        callType: 'video',
      );
      final incoming = await api.claimNetworkCallJoin(
        user: user,
        notificationId: 31,
      );

      expect(outgoing.serverUrl, 'wss://calls.example.test');
      expect(incoming.token, 'signed-room-token');
      expect(requests, hasLength(2));
      expect(jsonDecode(requests.first.body), {
        'action': 'start_network_call',
        'network_code': 'NET123',
        'call_type': 'video',
      });
      expect(jsonDecode(requests.last.body), {
        'action': 'claim_network_call_join',
        'notification_id': 31,
      });
      for (final request in requests) {
        expect(request.headers['Authorization'], 'Bearer $token');
      }
    },
  );

  test('deletes a coupon comment using the authenticated session', () async {
    final token = 'f' * 64;
    late http.Request capturedRequest;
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
      id: 2,
      name: 'Membre',
      email: 'membre@example.com',
      role: 'USER',
      isVip: false,
      token: token,
    );

    await api.deleteCouponComment(user: user, commentId: 17);

    expect(jsonDecode(capturedRequest.body), {
      'action': 'delete_coupon_comment',
      'comment_id': 17,
    });
    expect(capturedRequest.headers['Authorization'], 'Bearer $token');
  });

  test('confirms account deletion with the password', () async {
    final token = 'd' * 64;
    final requests = <http.Request>[];
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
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
      token: token,
    );

    await api.deleteAccount(user: user, password: 'mot-de-passe');
    final passwordPayload = jsonDecode(requests.single.body);
    expect(passwordPayload, {
      'action': 'delete_account',
      'password': 'mot-de-passe',
    });
    expect(requests[0].headers['Authorization'], 'Bearer $token');
  });

  test('registers with a name, phone and password without email', () async {
    late http.Request request;
    final api = ApiService(
      client: MockClient((captured) async {
        request = captured;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'session_token': 'a' * 64,
            'user': {
              'id': 42,
              'name': 'Nouveau membre',
              'phone': '+22890000000',
              'role': 'USER',
              'is_vip': false,
              'is_new_user': true,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await api.register(
      name: 'Nouveau membre',
      phone: '+22890000000',
      password: 'secret6',
      referralCode: 'UKB0000000012',
    );

    expect(jsonDecode(request.body), {
      'action': 'register',
      'name': 'Nouveau membre',
      'phone': '+22890000000',
      'password': 'secret6',
      'referral_code': 'UKB0000000012',
    });
  });

  test('logs in with a phone number and password', () async {
    late http.Request request;
    final api = ApiService(
      client: MockClient((captured) async {
        request = captured;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'session_token': 'a' * 64,
            'user': {
              'id': 42,
              'name': 'Membre',
              'phone': '+22890000000',
              'role': 'USER',
              'is_vip': false,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await api.login('+22890000000', 'secret6');

    expect(jsonDecode(request.body), {
      'action': 'login',
      'phone': '+22890000000',
      'password': 'secret6',
    });
  });

  test('sends the session token when loading networks', () async {
    final token = 'b' * 64;
    http.Request? capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'networks': [
              {
                'id': 1,
                'network_name': 'Réseau test',
                'network_code': 'TEST1',
                'member_count': 1,
                'max_members': 12,
                'follower_count': 7,
                'is_member': 1,
                'is_following': 1,
                'is_owner': 1,
                'is_closed': 1,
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
      id: 1,
      name: 'Tipster',
      email: 'tipster@example.com',
      role: 'USER',
      isVip: false,
      token: token,
    );

    final networks = await api.getNetworks(user: user);

    expect(networks, hasLength(1));
    expect(networks.single.isMember, isTrue);
    expect(networks.single.followerCount, 7);
    expect(networks.single.maxMembers, 12);
    expect(networks.single.isFollowing, isTrue);
    expect(networks.single.isOwner, isTrue);
    expect(networks.single.isClosed, isTrue);
    expect(capturedRequest!.url.queryParameters['action'], 'get_networks');
    final authorization = capturedRequest!.headers.entries.singleWhere(
      (entry) => entry.key.toLowerCase() == 'authorization',
    );
    expect(authorization.value, 'Bearer $token');
  });

  test('supports coupon comments and network moderation actions', () async {
    final token = 'e' * 64;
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
                  'id': 5,
                  'user_id': 9,
                  'author_name': 'Membre',
                  'content': 'Coupon gagné !',
                  'created_at': '2026-11-30 17:00:00',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'get_network_members') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'members': [
                {
                  'user_id': 9,
                  'name': 'Membre',
                  'is_owner': 0,
                  'profile_photo_uri': '',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'set_network_closed') {
          return http.Response(
            jsonEncode({'status': 'success', 'is_closed': true}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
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
      name: 'Créateur',
      email: 'createur@example.com',
      role: 'USER',
      isVip: false,
      token: token,
    );

    final comments = await api.getCouponComments(user: user, couponId: 42);
    await api.addCouponComment(user: user, couponId: 42, content: 'Merci !');
    final members = await api.getNetworkMembers(
      user: user,
      networkCode: 'TEST1',
    );
    await api.blockNetworkMember(
      user: user,
      networkCode: 'TEST1',
      memberUserId: 9,
    );
    final isClosed = await api.setNetworkClosed(
      user: user,
      networkCode: 'TEST1',
      isClosed: true,
    );
    await api.deleteNetwork(user: user, networkCode: 'TEST1');

    expect(comments.single.content, 'Coupon gagné !');
    expect(members.single.userId, 9);
    expect(isClosed, isTrue);
    expect(requests[0].url.queryParameters, containsPair('coupon_id', '42'));
    expect(
      (jsonDecode(requests[1].body) as Map<String, dynamic>)['action'],
      'add_coupon_comment',
    );
    expect(
      (jsonDecode(requests[3].body) as Map<String, dynamic>)['user_id'],
      9,
    );
    expect(
      (jsonDecode(requests[4].body) as Map<String, dynamic>)['is_closed'],
      true,
    );
    for (final request in requests) {
      expect(request.headers['authorization'], 'Bearer $token');
    }
  });

  test('loads creator wallet and submits withdrawal/admin decisions', () async {
    final token = 'a' * 64;
    final requests = <http.Request>[];
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        final action =
            request.url.queryParameters['action'] ??
            (jsonDecode(request.body) as Map<String, dynamic>)['action'];
        if (action == 'get_creator_wallet') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'is_creator': true,
              'available_balance': 1500,
              'reserved_balance': 500,
              'transactions': [
                {
                  'id': 1,
                  'transaction_type': 'COUPON_SALE',
                  'amount': 1500,
                  'network_code': 'TEST1',
                  'coupon_title': 'Match du soir',
                  'buyer_name': 'Acheteur',
                  'created_at': '2026-11-30 17:00:00',
                },
              ],
              'withdrawals': [],
              'pending_manual_payments': [
                {
                  'payment_id': 'a' * 32,
                  'amount': 750,
                  'provider': 'tmoney_tg',
                  'buyer_phone': '22890000000',
                  'buyer_reference': 'REF12345',
                  'coupon_title': 'Match du soir',
                  'buyer_name': 'Acheteur',
                  'created_at': '2026-11-30 17:00:00',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'get_admin_withdrawals') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'withdrawals': [
                {
                  'id': 10,
                  'user_id': 2,
                  'creator_name': 'Créateur',
                  'requested_amount': 1000,
                  'fee_amount': 100,
                  'payout_amount': 900,
                  'provider': 'tmoney_tg',
                  'phone_number': '22890000000',
                  'status': 'REQUESTED',
                  'created_at': '2026-11-30 17:00:00',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'request_creator_withdrawal') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'withdrawal_id': 10,
              'requested_amount': 1000,
              'fee_amount': 100,
              'payout_amount': 900,
              'withdrawal_status': 'REQUESTED',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({'status': 'success', 'withdrawal_status': 'APPROVED'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 2,
      name: 'Créateur',
      email: 'createur@example.com',
      role: 'ADMIN',
      isVip: false,
      token: token,
    );

    final wallet = await api.getCreatorWallet(user: user);
    final request = await api.requestCreatorWithdrawal(
      user: user,
      amount: 1000,
      provider: 'tmoney_tg',
      phoneNumber: '22890000000',
    );
    final adminWithdrawals = await api.getAdminWithdrawals(user: user);
    final status = await api.reviewCreatorWithdrawal(
      user: user,
      withdrawalId: request.id,
      decision: 'APPROVE',
    );

    expect(wallet.availableBalance, 1500);
    expect(wallet.isCreator, isTrue);
    expect(wallet.transactions.single.buyerName, 'Acheteur');
    expect(wallet.pendingManualPayments.single.buyerReference, 'REF12345');
    expect(request.id, 10);
    expect(request.feeAmount, 100);
    expect(adminWithdrawals.single.creatorName, 'Créateur');
    expect(status, 'APPROVED');
    expect(
      (jsonDecode(requests[1].body) as Map<String, dynamic>)['amount'],
      1000,
    );
    expect(
      (jsonDecode(requests[3].body) as Map<String, dynamic>)['decision'],
      'APPROVE',
    );
    for (final request in requests) {
      expect(request.headers['authorization'], 'Bearer $token');
    }
  });

  test('restores and refreshes a saved session from the API', () async {
    final token = 'd' * 64;
    http.Request? capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'user': {
              'id': 12,
              'name': 'Membre rétabli',
              'email': 'membre@example.com',
              'phone': '+22890000000',
              'role': 'USER',
              'is_vip': 1,
              'notifications_enabled': 1,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final storedSession = UserSession(
      id: 12,
      name: 'Ancien nom',
      email: 'membre@example.com',
      role: 'USER',
      isVip: false,
      token: token,
    );

    final restored = await api.restoreSession(storedSession);

    expect(capturedRequest!.url.queryParameters['action'], 'get_current_user');
    expect(capturedRequest!.headers['Authorization'], 'Bearer $token');
    expect(restored.name, 'Membre rétabli');
    expect(restored.isVip, isTrue);
    expect(restored.token, token);
  });

  test(
    'creates networks with server-generated codes and changes their limit',
    () async {
      final requests = <http.Request>[];
      final api = ApiService(
        client: MockClient((request) async {
          requests.add(request);
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          if (payload['action'] == 'add_network') {
            return http.Response(
              jsonEncode({
                'status': 'success',
                'network_code': 'AUTOCODE25',
                'max_members': 5,
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'status': 'success', 'max_members': 8}),
            200,
          );
        }),
        endpoint: Uri.https('example.com', '/ukb_api.php'),
      );
      final user = UserSession(
        id: 2,
        name: 'Créateur',
        email: 'createur@example.com',
        role: 'USER',
        isVip: false,
        token: 'c' * 64,
      );

      final code = await api.createNetwork(
        user: user,
        name: 'Réseau test',
        description: '',
        maxMembers: 5,
      );
      final updatedLimit = await api.updateNetworkMemberLimit(
        user: user,
        networkCode: code,
        maxMembers: 8,
      );

      final createPayload =
          jsonDecode(requests.first.body) as Map<String, dynamic>;
      expect(code, 'AUTOCODE25');
      expect(createPayload['max_members'], 5);
      expect(createPayload.containsKey('network_code'), isFalse);
      expect(
        (jsonDecode(requests.last.body) as Map<String, dynamic>)['action'],
        'update_network_settings',
      );
      expect(updatedLimit, 8);
    },
  );

  test('uploads a profile photo and updates the returned session', () async {
    final image = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}ukb-profile-test.jpg',
    );
    await image.writeAsBytes([1, 2, 3]);
    try {
      final api = ApiService(
        client: MockClient((request) async {
          expect(request.url.queryParameters['action'], 'upload_profile_photo');
          expect(request.headers['authorization'], 'Bearer ${'d' * 64}');
          return http.Response(
            jsonEncode({
              'status': 'success',
              'user': {
                'id': 4,
                'name': 'Membre',
                'email': 'membre@example.com',
                'role': 'USER',
                'is_vip': 0,
                'profile_photo_uri':
                    'ukb_api.php?action=get_profile_photo&user_id=4',
              },
            }),
            200,
          );
        }),
        endpoint: Uri.https('example.com', '/ukb_api.php'),
      );
      final user = UserSession(
        id: 4,
        name: 'Membre',
        email: 'membre@example.com',
        role: 'USER',
        isVip: false,
        token: 'd' * 64,
      );

      final updated = await api.uploadProfilePhoto(
        user: user,
        imagePath: image.path,
      );

      expect(updated.profilePhotoUri, contains('get_profile_photo'));
    } finally {
      await image.delete();
    }
  });

  test(
    'requests payment, checks its status, and retrieves a paid coupon',
    () async {
      final requests = <http.Request>[];
      final api = ApiService(
        client: MockClient((request) async {
          requests.add(request);
          final action = request.url.queryParameters['action'];
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode({
                'status': 'success',
                'payment_id': 'a' * 32,
                'payment_status': 'PENDING',
                'message': 'Confirmez le paiement.',
              }),
              200,
            );
          }
          if (action == 'get_coupon_payment_status') {
            return http.Response(
              jsonEncode({'status': 'success', 'payment_status': 'SUCCESSFUL'}),
              200,
            );
          }
          final body = jsonEncode({
            'status': 'success',
            'coupon': {
              'id': 42,
              'title': 'Coupon payé',
              'price': '250 FCFA',
              'booking_code': 'PAID42',
              'is_unlocked': true,
              'photo_uri': 'data:image/png;base64,SGVsbG8=',
            },
          });
          return http.Response(
            body,
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        endpoint: Uri.https('example.com', '/ukb_api.php'),
      );
      final user = UserSession(
        id: 8,
        name: 'Acheteur',
        email: 'acheteur@example.com',
        phone: '+228 90 00 00 00',
        role: 'USER',
        isVip: false,
        token: 'f' * 64,
      );

      final payment = await api.requestCouponPayment(
        user: user,
        couponId: 42,
        provider: 'tmoney_tg',
        countryCode: 'TG',
        phoneNumber: '22890000000',
      );
      final status = await api.getCouponPaymentStatus(
        user: user,
        paymentId: payment.id,
      );
      final coupon = await api.getPurchasedCoupon(user: user, couponId: 42);

      expect(payment.status, 'PENDING');
      expect(status, 'SUCCESSFUL');
      expect(coupon.bookingCode, 'PAID42');
      expect(coupon.isUnlocked, isTrue);
      expect(coupon.photoUri, 'data:image/png;base64,SGVsbG8=');
      expect(
        (jsonDecode(requests.first.body) as Map<String, dynamic>)['provider'],
        'tmoney_tg',
      );
    },
  );

  test('requests and confirms a manual coupon transfer', () async {
    final requests = <http.Request>[];
    final receiptDirectory = await Directory.systemTemp.createTemp(
      'ukb_receipt_test_',
    );
    addTearDown(() => receiptDirectory.delete(recursive: true));
    final receiptPath =
        '${receiptDirectory.path}${Platform.pathSeparator}receipt.png';
    await File(receiptPath).writeAsString('receipt-image');
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        final payload =
            request.headers['content-type']?.startsWith('application/json') ==
                true
            ? jsonDecode(request.body) as Map<String, dynamic>
            : <String, dynamic>{};
        if (payload['action'] == 'request_manual_coupon_payment') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'payment_id': 'b' * 32,
              'payment_status': 'PENDING',
              'recipient_phone': '22890123456',
              'seller_name': 'Auteur',
              'buyer_confirmed': false,
              'message': 'En attente',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({'status': 'success'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 8,
      name: 'Acheteur',
      phone: '+22890000000',
      role: 'USER',
      isVip: false,
      token: 'f' * 64,
    );

    final payment = await api.requestManualCouponPayment(
      user: user,
      couponId: 42,
      provider: 'tmoney_tg',
      phoneNumber: '22890000000',
    );
    await api.submitManualCouponPayment(
      user: user,
      paymentId: payment.id,
      buyerReference: 'REF12345',
      receiptPath: receiptPath,
    );
    await api.confirmManualCouponPayment(user: user, paymentId: payment.id);

    expect(payment.recipientPhone, '22890123456');
    expect(payment.sellerName, 'Auteur');
    expect(requests, hasLength(3));
    expect(
      (jsonDecode(requests[0].body) as Map<String, dynamic>)['action'],
      'request_manual_coupon_payment',
    );
    expect(
      requests[1].headers['content-type'],
      startsWith('multipart/form-data;'),
    );
    expect(requests[1].body, contains('REF12345'));
    expect(requests[1].body, contains('receipt'));
    expect(
      (jsonDecode(requests[2].body) as Map<String, dynamic>)['action'],
      'confirm_manual_coupon_payment',
    );
    for (final request in requests) {
      expect(request.headers['authorization'], 'Bearer ${'f' * 64}');
    }
  });

  test(
    'hides an account history entry through the authenticated API',
    () async {
      final token = 'a' * 64;
      late http.Request capturedRequest;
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
        id: 2,
        name: 'Membre',
        role: 'USER',
        isVip: false,
        token: token,
      );

      await api.deleteUserHistoryEntry(user: user, historyKey: 'payment:14');

      expect(jsonDecode(capturedRequest.body), {
        'action': 'delete_user_history_entry',
        'history_key': 'payment:14',
      });
      expect(capturedRequest.headers['authorization'], 'Bearer $token');
    },
  );

  test('downloads a receipt only through the authenticated API', () async {
    final token = 'b' * 64;
    late http.Request capturedRequest;
    final api = ApiService(
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'mime_type': 'image/png',
            'image_base64': base64Encode([0, 1, 2, 255]),
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );
    final user = UserSession(
      id: 2,
      name: 'Créateur',
      role: 'USER',
      isVip: false,
      token: token,
    );

    final image = await api.getManualCouponPaymentReceipt(
      user: user,
      paymentId: 'c' * 32,
    );

    expect(image, [0, 1, 2, 255]);
    expect(
      capturedRequest.url.queryParameters['action'],
      'get_manual_coupon_payment_receipt',
    );
    expect(capturedRequest.headers['authorization'], 'Bearer $token');
  });

  test(
    'follows networks, loads owner followers, and deletes a coupon',
    () async {
      final token = 'f' * 64;
      final requests = <http.Request>[];
      final api = ApiService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'status': 'success',
                'followers': [
                  {
                    'user_id': 9,
                    'name': 'Abonné',
                    'followed_at': '2026-11-30 17:00:00',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          if (payload['action'] == 'follow_network') {
            return http.Response(
              jsonEncode({
                'status': 'success',
                'is_following': true,
                'follower_count': 4,
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (payload['action'] == 'unfollow_network') {
            return http.Response(
              jsonEncode({
                'status': 'success',
                'is_following': false,
                'follower_count': 3,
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
        id: 8,
        name: 'Owner',
        email: 'owner@example.com',
        role: 'USER',
        isVip: false,
        token: token,
      );

      final followers = await api.getNetworkFollowers(
        user: user,
        networkCode: 'TEST1',
      );
      final followed = await api.followNetwork(user: user, code: 'TEST1');
      final unfollowed = await api.unfollowNetwork(user: user, code: 'TEST1');
      await api.deleteCoupon(user: user, couponId: 21);

      expect(followers.single.name, 'Abonné');
      expect(followed.isFollowing, isTrue);
      expect(followed.followerCount, 4);
      expect(unfollowed.isFollowing, isFalse);
      expect(unfollowed.followerCount, 3);
      expect(
        requests[0].url.queryParameters['action'],
        'get_network_followers',
      );
      expect(
        (jsonDecode(requests[1].body) as Map<String, dynamic>)['action'],
        'follow_network',
      );
      expect(
        (jsonDecode(requests[2].body) as Map<String, dynamic>)['action'],
        'unfollow_network',
      );
      expect(
        (jsonDecode(requests[3].body) as Map<String, dynamic>)['coupon_id'],
        21,
      );
      for (final request in requests) {
        expect(
          request.headers.entries
              .singleWhere(
                (entry) => entry.key.toLowerCase() == 'authorization',
              )
              .value,
          'Bearer $token',
        );
      }
    },
  );

  test('loads authenticated notifications and network messages', () async {
    final token = 'c' * 64;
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
                  'id': 8,
                  'event_type': 'network_call',
                  'title': 'Appel vidéo lancé',
                  'body': 'Un membre a lancé un appel vidéo.',
                  'created_at': '2026-11-30 17:00:00',
                  'is_read': 0,
                  'network_code': 'TEST1',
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
        if (action == 'get_network_messages') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'messages': [
                {
                  'id': 12,
                  'user_id': 9,
                  'sender_name': 'Autre membre',
                  'message_type': 'TEXT',
                  'content': 'Bonjour',
                  'created_at': '2026-11-30 17:00:00',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'start_network_call') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'livekit_url': 'wss://calls.example.test',
              'livekit_token': 'signed-room-token',
              'room': 'a' * 48,
              'call_type': 'audio',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (action == 'claim_network_call_join') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'livekit_url': 'wss://calls.example.test',
              'livekit_token': 'signed-room-token',
              'room': 'b' * 48,
              'call_type': 'video',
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
      id: 3,
      name: 'Membre',
      email: 'membre@example.com',
      role: 'USER',
      isVip: false,
      token: token,
    );

    final notifications = await api.getNotifications(user: user);
    final messages = await api.getNetworkMessages(
      user: user,
      networkCode: 'TEST1',
    );
    final room = await api.startNetworkCall(
      user: user,
      networkCode: 'TEST1',
      callType: 'audio',
    );
    final claimedCall = await api.claimNetworkCallJoin(
      user: user,
      notificationId: 8,
    );
    await api.markNotificationsRead(user: user, notificationId: 8);

    expect(notifications.unreadCount, 1);
    expect(notifications.notifications.single.eventType, 'network_call');
    expect(notifications.notifications.single.callRoom, 'a' * 48);
    expect(notifications.notifications.single.callType, 'video');
    expect(notifications.notifications.single.callJoined, isFalse);
    expect(messages.single.content, 'Bonjour');
    expect(messages.single.userId, 9);
    expect(messages.single.senderName, 'Autre membre');
    expect(room.room, 'a' * 48);
    expect(room.serverUrl, 'wss://calls.example.test');
    expect(claimedCall.room, 'b' * 48);
    expect(claimedCall.token, 'signed-room-token');
    expect(claimedCall.callType, 'video');
    for (final request in requests) {
      final authorization = request.headers.entries.singleWhere(
        (entry) => entry.key.toLowerCase() == 'authorization',
      );
      expect(authorization.value, 'Bearer $token');
    }
    final actionPayloads = requests
        .where((request) => request.method == 'POST')
        .map((request) => jsonDecode(request.body) as Map<String, dynamic>);
    expect(
      actionPayloads.map((payload) => payload['action']),
      contains('claim_network_call_join'),
    );
  });

  test(
    'uploads a network voice note and posts it as an audio message',
    () async {
      final token = 'd' * 64;
      final audioDirectory = await Directory.systemTemp.createTemp(
        'ukb_voice_test_',
      );
      final audioFile = File(
        '${audioDirectory.path}${Platform.pathSeparator}voice.m4a',
      );
      await audioFile.writeAsBytes([1, 2, 3, 4]);
      const filename =
          'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.m4a';
      final requests = <http.Request>[];
      final api = ApiService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.queryParameters['action'] == 'upload_network_audio') {
            expect(request.body, contains('name="audio"'));
            expect(request.body, contains('name="network_code"'));
            return http.Response(
              jsonEncode({'status': 'success', 'filename': filename}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode({'status': 'success'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        endpoint: Uri.https('example.com', '/ukb_api.php'),
      );
      final user = UserSession(
        id: 4,
        name: 'Voice member',
        email: 'voice@example.com',
        role: 'USER',
        isVip: false,
        token: token,
      );

      try {
        await api.sendNetworkVoiceMessage(
          user: user,
          networkCode: 'TEST1',
          audioPath: audioFile.path,
          durationSeconds: 83,
        );
        expect(requests, hasLength(2));
        final uploadAuth = requests[0].headers.entries.singleWhere(
          (entry) => entry.key.toLowerCase() == 'authorization',
        );
        expect(uploadAuth.value, 'Bearer $token');
        final messageAuth = requests[1].headers.entries.singleWhere(
          (entry) => entry.key.toLowerCase() == 'authorization',
        );
        expect(messageAuth.value, 'Bearer $token');
        final message = jsonDecode(requests[1].body) as Map<String, dynamic>;
        expect(message['message_type'], 'AUDIO');
        expect(message['audio_filename'], filename);
        expect(message['duration_seconds'], 83);
      } finally {
        await audioDirectory.delete(recursive: true);
      }
    },
  );

  test('uses the login token when publishing a coupon', () async {
    final requests = <http.Request>[];
    final token = 'a' * 64;
    final imageDirectory = await Directory.systemTemp.createTemp(
      'ukb_coupon_test_',
    );
    final image = File('${imageDirectory.path}\\coupon.jpg');
    await image.writeAsBytes([1, 2, 3]);
    const uploadedFilename =
        'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff.jpg';
    final api = ApiService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.queryParameters['action'] == 'upload_coupon_image') {
          expect(request.body, contains('name="image"'));
          return http.Response(
            jsonEncode({'status': 'success', 'filename': uploadedFilename}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (jsonDecode(request.body)['action'] == 'login') {
          return http.Response(
            jsonEncode({
              'status': 'success',
              'session_token': token,
              'user': {
                'id': 7,
                'name': 'Tipster',
                'email': 'tipster@example.com',
                'role': 'USER',
                'is_vip': 0,
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'status': 'success'}), 200);
      }),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    try {
      final user = await api.login('+22890000000', 'password');
      await api.publishCoupon(
        user: user,
        title: 'Coupon test',
        sport: 'Football',
        bookingCode: 'CODE123',
        bookmaker: '1xBet',
        odds: 2.4,
        price: 'Gratuit',
        matchDetails: '',
        description: '',
        imagePath: image.path,
      );

      final uploadRequest = requests[1];
      final uploadAuthorization = uploadRequest.headers.entries.singleWhere(
        (entry) => entry.key.toLowerCase() == 'authorization',
      );
      expect(uploadAuthorization.value, 'Bearer $token');
      final publishRequest = requests.last;
      final authorization = publishRequest.headers.entries.singleWhere(
        (entry) => entry.key.toLowerCase() == 'authorization',
      );
      expect(authorization.value, 'Bearer $token');
      final payload = jsonDecode(publishRequest.body) as Map<String, dynamic>;
      expect(payload, isNot(contains('user_id')));
      expect(payload['photo_filename'], uploadedFilename);
    } finally {
      await imageDirectory.delete(recursive: true);
    }
  });

  test('shows the API authentication error message', () async {
    final api = ApiService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'status': 'error',
            'message': 'Connexion requise ou session expirée.',
          }),
          401,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
      endpoint: Uri.https('example.com', '/ukb_api.php'),
    );

    await expectLater(
      api.login('+22890000000', 'password'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          'Connexion requise ou session expirée.',
        ),
      ),
    );
  });
}
