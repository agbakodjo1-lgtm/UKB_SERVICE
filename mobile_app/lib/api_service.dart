import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8080/ukb_service/ukb_api.php',
);
int calculateCreatorWithdrawalFee(int amount) {
  final rate = amount <= 1000 || amount >= 5000 ? 0.10 : 0.15;
  return (amount * rate).round();
}

Uri? resolveCouponPhotoUri(String photoUri) {
  final parsed = Uri.tryParse(photoUri);
  if (parsed == null) return null;
  if (parsed.hasScheme) {
    return parsed.scheme == 'http' || parsed.scheme == 'https' ? parsed : null;
  }
  return Uri.parse(apiBaseUrl).resolveUri(parsed);
}

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class UserSession {
  const UserSession({
    required this.id,
    required this.name,
    this.email = '',
    this.phone = '',
    this.profilePhotoUri = '',
    required this.role,
    required this.isVip,
    this.notificationsEnabled = true,
    this.isNewlyRegistered = false,
    required this.token,
  });

  final int id;
  final String name;
  final String email;
  final String phone;
  final String profilePhotoUri;
  final String role;
  final bool isVip;
  final bool notificationsEnabled;
  final bool isNewlyRegistered;
  final String token;

  factory UserSession.fromJson(Map<String, dynamic> json, String token) {
    return UserSession(
      id: int.tryParse('${json['id']}') ?? 0,
      name: '${json['name'] ?? ''}',
      email: '${json['email'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      profilePhotoUri: '${json['profile_photo_uri'] ?? ''}',
      role: '${json['role'] ?? 'USER'}',
      isVip: json['is_vip'] == true || '${json['is_vip']}' == '1',
      notificationsEnabled:
          json['notifications_enabled'] != false &&
          '${json['notifications_enabled']}' != '0',
      isNewlyRegistered:
          json['is_new_user'] == true || '${json['is_new_user']}' == '1',
      token: token,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'profile_photo_uri': profilePhotoUri,
    'role': role,
    'is_vip': isVip,
    'notifications_enabled': notificationsEnabled,
    'session_token': token,
  };
}

class Coupon {
  const Coupon({
    required this.id,
    required this.title,
    required this.sport,
    required this.bookingCode,
    required this.bookmaker,
    required this.odds,
    required this.price,
    required this.status,
    required this.publisherName,
    required this.authorUserId,
    required this.isVip,
    this.isUnlocked = false,
    required this.matchDetails,
    required this.description,
    required this.photoUri,
  });

  final String id;
  final String title;
  final String sport;
  final String bookingCode;
  final String bookmaker;
  final double odds;
  final String price;
  final String status;
  final String publisherName;
  final int? authorUserId;
  final bool isVip;
  final bool isUnlocked;
  final String matchDetails;
  final String description;
  final String photoUri;

  bool get isGeneratedSportsCoupon => bookingCode.startsWith('UKB-');

  factory Coupon.fromJson(Map<String, dynamic> json) {
    final rawOdds = json['odds'];
    return Coupon(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? 'Coupon'}',
      sport: '${json['sport'] ?? 'Sport'}',
      bookingCode: '${json['booking_code'] ?? ''}',
      bookmaker: '${json['bookmaker'] ?? ''}',
      odds: rawOdds is num
          ? rawOdds.toDouble()
          : double.tryParse('$rawOdds') ?? 0,
      price: '${json['price'] ?? 'Gratuit'}',
      status: '${json['status'] ?? 'PENDING'}',
      publisherName: '${json['publisher_name'] ?? 'Tipster UKB'}',
      authorUserId: int.tryParse('${json['author_user_id'] ?? ''}'),
      isVip: json['is_vip'] == true || '${json['is_vip']}' == '1',
      isUnlocked:
          json['is_unlocked'] == true || '${json['is_unlocked']}' == '1',
      matchDetails: '${json['match_details'] ?? ''}',
      description: '${json['description'] ?? ''}',
      photoUri: '${json['photo_uri'] ?? ''}',
    );
  }
}

class CommunityNetwork {
  const CommunityNetwork({
    required this.id,
    required this.name,
    required this.code,
    required this.description,
    required this.ownerName,
    required this.memberCount,
    required this.maxMembers,
    required this.followerCount,
    required this.isMember,
    required this.isFollowing,
    required this.isOwner,
    this.isClosed = false,
  });

  final String id;
  final String name;
  final String code;
  final String description;
  final String ownerName;
  final int memberCount;
  final int? maxMembers;
  final int followerCount;
  final bool isMember;
  final bool isFollowing;
  final bool isOwner;
  final bool isClosed;

  factory CommunityNetwork.fromJson(Map<String, dynamic> json) {
    return CommunityNetwork(
      id: '${json['id'] ?? ''}',
      name: '${json['network_name'] ?? 'Réseau'}',
      code: '${json['network_code'] ?? ''}',
      description: '${json['description'] ?? ''}',
      ownerName: '${json['owner_name'] ?? ''}',
      memberCount: int.tryParse('${json['member_count'] ?? 0}') ?? 0,
      maxMembers: int.tryParse('${json['max_members'] ?? ''}'),
      followerCount: int.tryParse('${json['follower_count'] ?? 0}') ?? 0,
      isMember: json['is_member'] == true || '${json['is_member']}' == '1',
      isFollowing:
          json['is_following'] == true || '${json['is_following']}' == '1',
      isOwner: json['is_owner'] == true || '${json['is_owner']}' == '1',
      isClosed: json['is_closed'] == true || '${json['is_closed']}' == '1',
    );
  }
}

class NetworkCouponWin {
  const NetworkCouponWin({
    required this.id,
    required this.networkCode,
    required this.ownerUserId,
    required this.publisherName,
    required this.couponTitle,
    required this.comment,
    required this.imageFilename,
    required this.createdAt,
    required this.reactionCounts,
    required this.myReaction,
  });

  final int id;
  final String networkCode;
  final int ownerUserId;
  final String publisherName;
  final String couponTitle;
  final String comment;
  final String imageFilename;
  final String createdAt;
  final Map<String, int> reactionCounts;
  final String? myReaction;

  factory NetworkCouponWin.fromJson(Map<String, dynamic> json) {
    final rawCounts = json['reaction_counts'];
    final counts = <String, int>{};
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        counts['${entry.key}'] = int.tryParse('${entry.value}') ?? 0;
      }
    }
    final rawReaction = json['my_reaction'];
    return NetworkCouponWin(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      networkCode: '${json['network_code'] ?? ''}',
      ownerUserId: int.tryParse('${json['owner_user_id'] ?? 0}') ?? 0,
      publisherName: '${json['publisher_name'] ?? ''}',
      couponTitle: '${json['coupon_title'] ?? ''}',
      comment: '${json['comment'] ?? ''}',
      imageFilename: '${json['image_filename'] ?? ''}',
      createdAt: '${json['created_at'] ?? ''}',
      reactionCounts: counts,
      myReaction: rawReaction is String && rawReaction.isNotEmpty
          ? rawReaction
          : null,
    );
  }
}

class LiveKitCallCredentials {
  const LiveKitCallCredentials({
    required this.serverUrl,
    required this.token,
    required this.room,
    required this.callType,
  });

  final String serverUrl;
  final String token;
  final String room;
  final String callType;

  factory LiveKitCallCredentials.fromJson(Map<String, dynamic> json) {
    final serverUrl = json['livekit_url'];
    final token = json['livekit_token'];
    final room = json['room'];
    final callType = json['call_type'];
    if (serverUrl is! String ||
        !serverUrl.startsWith(RegExp(r'wss?://')) ||
        token is! String ||
        token.isEmpty ||
        room is! String ||
        room.isEmpty ||
        callType is! String ||
        !const {'audio', 'video'}.contains(callType)) {
      throw const ApiException('Le serveur n’a pas préparé cet appel LiveKit.');
    }
    return LiveKitCallCredentials(
      serverUrl: serverUrl,
      token: token,
      room: room,
      callType: callType,
    );
  }
}

class ReferralInvitee {
  const ReferralInvitee({required this.name, required this.createdAt});

  final String name;
  final String createdAt;

  factory ReferralInvitee.fromJson(Map<String, dynamic> json) {
    return ReferralInvitee(
      name: '${json['name'] ?? ''}',
      createdAt: '${json['created_at'] ?? ''}',
    );
  }
}

class ReferralInfo {
  const ReferralInfo({
    required this.code,
    required this.invitedCount,
    required this.invitees,
  });

  final String code;
  final int invitedCount;
  final List<ReferralInvitee> invitees;

  factory ReferralInfo.fromJson(Map<String, dynamic> json) {
    final rows = json['invitees'];
    return ReferralInfo(
      code: '${json['referral_code'] ?? ''}',
      invitedCount: int.tryParse('${json['invited_count'] ?? 0}') ?? 0,
      invitees: rows is List
          ? rows
                .whereType<Map>()
                .map(
                  (row) =>
                      ReferralInvitee.fromJson(Map<String, dynamic>.from(row)),
                )
                .toList()
          : const [],
    );
  }
}

class NetworkFollower {
  const NetworkFollower({
    required this.userId,
    required this.name,
    required this.followedAt,
  });

  final int userId;
  final String name;
  final String followedAt;

  factory NetworkFollower.fromJson(Map<String, dynamic> json) {
    return NetworkFollower(
      userId: int.tryParse('${json['user_id'] ?? 0}') ?? 0,
      name: '${json['name'] ?? ''}',
      followedAt: '${json['followed_at'] ?? ''}',
    );
  }
}

class NetworkMember {
  const NetworkMember({
    required this.userId,
    required this.name,
    required this.isOwner,
    this.profilePhotoUri = '',
  });

  final int userId;
  final String name;
  final bool isOwner;
  final String profilePhotoUri;

  factory NetworkMember.fromJson(Map<String, dynamic> json) {
    return NetworkMember(
      userId: int.tryParse('${json['user_id'] ?? 0}') ?? 0,
      name: '${json['name'] ?? ''}',
      isOwner: json['is_owner'] == true || '${json['is_owner']}' == '1',
      profilePhotoUri: '${json['profile_photo_uri'] ?? ''}',
    );
  }
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.eventType,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.isRead,
    this.networkCode,
    this.relatedId,
    this.actorName,
    this.callRoom,
    this.callType,
    this.callJoined = false,
  });

  final int id;
  final String eventType;
  final String title;
  final String body;
  final String createdAt;
  final bool isRead;
  final String? networkCode;
  final int? relatedId;
  final String? actorName;
  final String? callRoom;
  final String? callType;
  final bool callJoined;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      eventType: '${json['event_type'] ?? ''}',
      title: '${json['title'] ?? ''}',
      body: '${json['body'] ?? ''}',
      createdAt: '${json['created_at'] ?? ''}',
      isRead: json['is_read'] == true || '${json['is_read']}' == '1',
      networkCode: json['network_code'] as String?,
      relatedId: int.tryParse('${json['related_id'] ?? ''}'),
      actorName: json['actor_name'] as String?,
      callRoom: json['call_room'] as String?,
      callType: json['call_type'] as String?,
      callJoined:
          json['call_joined'] == true || '${json['call_joined']}' == '1',
    );
  }
}

class UserHistoryEntry {
  const UserHistoryEntry({
    required this.historyKey,
    required this.eventType,
    required this.title,
    required this.description,
    required this.status,
    required this.createdAt,
    this.amount,
  });

  final String historyKey;
  final String eventType;
  final String title;
  final String description;
  final String status;
  final String createdAt;
  final int? amount;

  factory UserHistoryEntry.fromJson(Map<String, dynamic> json) {
    return UserHistoryEntry(
      historyKey: '${json['history_key'] ?? ''}',
      eventType: '${json['event_type'] ?? ''}',
      title: '${json['title'] ?? ''}',
      description: '${json['description'] ?? ''}',
      status: '${json['status'] ?? ''}',
      createdAt: '${json['created_at'] ?? ''}',
      amount: int.tryParse('${json['amount'] ?? ''}'),
    );
  }
}

class CouponPayment {
  const CouponPayment({
    required this.id,
    required this.status,
    required this.message,
    this.recipientPhone = '',
    this.sellerName = '',
    this.buyerConfirmed = false,
    this.buyerReference = '',
    this.receiptAvailable = false,
  });

  final String id;
  final String status;
  final String message;
  final String recipientPhone;
  final String sellerName;
  final bool buyerConfirmed;
  final String buyerReference;
  final bool receiptAvailable;

  factory CouponPayment.fromJson(Map<String, dynamic> json) {
    return CouponPayment(
      id: '${json['payment_id'] ?? ''}',
      status: '${json['payment_status'] ?? 'PENDING'}',
      message: '${json['message'] ?? ''}',
      recipientPhone: '${json['recipient_phone'] ?? ''}',
      sellerName: '${json['seller_name'] ?? ''}',
      buyerConfirmed:
          json['buyer_confirmed'] == true ||
          '${json['buyer_confirmed']}' == '1',
      buyerReference: '${json['buyer_reference'] ?? ''}',
      receiptAvailable:
          json['receipt_available'] == true ||
          '${json['receipt_available']}' == '1',
    );
  }
}

class PendingManualCouponPayment {
  const PendingManualCouponPayment({
    required this.id,
    required this.amount,
    required this.provider,
    required this.buyerPhone,
    required this.buyerReference,
    required this.createdAt,
    required this.couponTitle,
    required this.buyerName,
    this.receiptAvailable = false,
  });

  final String id;
  final int amount;
  final String provider;
  final String buyerPhone;
  final String buyerReference;
  final String createdAt;
  final String couponTitle;
  final String buyerName;
  final bool receiptAvailable;

  factory PendingManualCouponPayment.fromJson(Map<String, dynamic> json) {
    return PendingManualCouponPayment(
      id: '${json['payment_id'] ?? ''}',
      amount: int.tryParse('${json['amount'] ?? 0}') ?? 0,
      provider: '${json['provider'] ?? ''}',
      buyerPhone: '${json['buyer_phone'] ?? ''}',
      buyerReference: '${json['buyer_reference'] ?? ''}',
      createdAt: '${json['created_at'] ?? ''}',
      couponTitle: '${json['coupon_title'] ?? 'Coupon'}',
      buyerName: '${json['buyer_name'] ?? ''}',
      receiptAvailable:
          json['receipt_available'] == true ||
          '${json['receipt_available']}' == '1',
    );
  }
}

class CreatorWalletTransaction {
  const CreatorWalletTransaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.createdAt,
    this.networkCode = '',
    this.couponTitle = '',
    this.buyerName = '',
  });

  final int id;
  final String type;
  final int amount;
  final String createdAt;
  final String networkCode;
  final String couponTitle;
  final String buyerName;

  factory CreatorWalletTransaction.fromJson(Map<String, dynamic> json) {
    return CreatorWalletTransaction(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      type: '${json['transaction_type'] ?? ''}',
      amount: int.tryParse('${json['amount'] ?? 0}') ?? 0,
      createdAt: '${json['created_at'] ?? ''}',
      networkCode: '${json['network_code'] ?? ''}',
      couponTitle: '${json['coupon_title'] ?? ''}',
      buyerName: '${json['buyer_name'] ?? ''}',
    );
  }
}

class CreatorWithdrawal {
  const CreatorWithdrawal({
    required this.id,
    required this.userId,
    required this.creatorName,
    required this.requestedAmount,
    required this.feeAmount,
    required this.payoutAmount,
    required this.provider,
    required this.phoneNumber,
    required this.status,
    required this.createdAt,
    this.updatedAt = '',
    this.payoutReference = '',
  });

  final int id;
  final int userId;
  final String creatorName;
  final int requestedAmount;
  final int feeAmount;
  final int payoutAmount;
  final String provider;
  final String phoneNumber;
  final String status;
  final String createdAt;
  final String updatedAt;
  final String payoutReference;

  factory CreatorWithdrawal.fromJson(Map<String, dynamic> json) {
    return CreatorWithdrawal(
      id: int.tryParse('${json['id'] ?? json['withdrawal_id'] ?? 0}') ?? 0,
      userId: int.tryParse('${json['user_id'] ?? 0}') ?? 0,
      creatorName: '${json['creator_name'] ?? ''}',
      requestedAmount: int.tryParse('${json['requested_amount'] ?? 0}') ?? 0,
      feeAmount: int.tryParse('${json['fee_amount'] ?? 0}') ?? 0,
      payoutAmount: int.tryParse('${json['payout_amount'] ?? 0}') ?? 0,
      provider: '${json['provider'] ?? ''}',
      phoneNumber: '${json['phone_number'] ?? ''}',
      status: '${json['status'] ?? json['withdrawal_status'] ?? 'REQUESTED'}',
      createdAt: '${json['created_at'] ?? ''}',
      updatedAt: '${json['updated_at'] ?? ''}',
      payoutReference: '${json['payout_reference'] ?? ''}',
    );
  }
}

class CreatorWallet {
  const CreatorWallet({
    required this.isCreator,
    required this.availableBalance,
    required this.reservedBalance,
    this.nonWithdrawableBalance = 0,
    required this.transactions,
    required this.withdrawals,
    this.pendingManualPayments = const [],
  });

  final bool isCreator;
  final int availableBalance;
  final int reservedBalance;
  final int nonWithdrawableBalance;
  final List<CreatorWalletTransaction> transactions;
  final List<CreatorWithdrawal> withdrawals;
  final List<PendingManualCouponPayment> pendingManualPayments;

  factory CreatorWallet.fromJson(Map<String, dynamic> json) {
    final transactionRows = json['transactions'];
    final withdrawalRows = json['withdrawals'];
    final pendingPaymentRows = json['pending_manual_payments'];
    if (transactionRows is! List || withdrawalRows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas l’historique du portefeuille.',
      );
    }
    return CreatorWallet(
      isCreator: json['is_creator'] == true || '${json['is_creator']}' == '1',
      availableBalance: int.tryParse('${json['available_balance'] ?? 0}') ?? 0,
      reservedBalance: int.tryParse('${json['reserved_balance'] ?? 0}') ?? 0,
      nonWithdrawableBalance:
          int.tryParse('${json['non_withdrawable_balance'] ?? 0}') ?? 0,
      transactions: transactionRows
          .whereType<Map>()
          .map(
            (row) => CreatorWalletTransaction.fromJson(
              Map<String, dynamic>.from(row),
            ),
          )
          .toList(),
      withdrawals: withdrawalRows
          .whereType<Map>()
          .map(
            (row) => CreatorWithdrawal.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList(),
      pendingManualPayments: pendingPaymentRows is List
          ? pendingPaymentRows
                .whereType<Map>()
                .map(
                  (row) => PendingManualCouponPayment.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
                )
                .toList()
          : const [],
    );
  }
}

class CouponComment {
  const CouponComment({
    required this.id,
    required this.userId,
    required this.authorName,
    required this.content,
    required this.createdAt,
  });

  final int id;
  final int userId;
  final String authorName;
  final String content;
  final String createdAt;

  factory CouponComment.fromJson(Map<String, dynamic> json) {
    return CouponComment(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      userId: int.tryParse('${json['user_id'] ?? 0}') ?? 0,
      authorName: '${json['author_name'] ?? ''}',
      content: '${json['content'] ?? ''}',
      createdAt: '${json['created_at'] ?? ''}',
    );
  }
}

class NetworkMessage {
  const NetworkMessage({
    required this.id,
    required this.userId,
    required this.senderName,
    required this.messageType,
    required this.createdAt,
    this.durationSeconds,
    this.content,
    this.audioFilename,
  });

  final int id;
  final int userId;
  final String senderName;
  final String messageType;
  final String createdAt;
  final int? durationSeconds;
  final String? content;
  final String? audioFilename;

  bool get isAudio => messageType == 'AUDIO';

  factory NetworkMessage.fromJson(Map<String, dynamic> json) {
    return NetworkMessage(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      userId: int.tryParse('${json['user_id'] ?? 0}') ?? 0,
      senderName: '${json['sender_name'] ?? ''}',
      messageType: '${json['message_type'] ?? 'TEXT'}',
      createdAt: '${json['created_at'] ?? ''}',
      durationSeconds: int.tryParse('${json['duration_seconds'] ?? ''}'),
      content: json['content'] as String?,
      audioFilename: json['audio_filename'] as String?,
    );
  }
}

class PublicMoment {
  const PublicMoment({
    required this.id,
    required this.userId,
    required this.authorName,
    required this.postType,
    required this.createdAt,
    this.content,
    this.mediaFilename,
  });

  final int id;
  final int userId;
  final String authorName;
  final String postType;
  final String createdAt;
  final String? content;
  final String? mediaFilename;

  bool get isImage => postType == 'IMAGE';
  bool get isVideo => postType == 'VIDEO';

  factory PublicMoment.fromJson(Map<String, dynamic> json) {
    return PublicMoment(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      userId: int.tryParse('${json['user_id'] ?? 0}') ?? 0,
      authorName: '${json['author_name'] ?? ''}',
      postType: '${json['post_type'] ?? 'TEXT'}',
      createdAt: '${json['created_at'] ?? ''}',
      content: json['content'] as String?,
      mediaFilename: json['media_filename'] as String?,
    );
  }
}

class SportsPrediction {
  const SportsPrediction({
    required this.source,
    required this.market,
    required this.recommendation,
    required this.confidencePercent,
    required this.probabilities,
    required this.expectedGoalsHome,
    required this.expectedGoalsAway,
    required this.underOrOver,
    required this.winOrDraw,
  });

  final String source;
  final String market;
  final String recommendation;
  final double confidencePercent;
  final Map<String, double> probabilities;
  final String expectedGoalsHome;
  final String expectedGoalsAway;
  final String underOrOver;
  final String winOrDraw;

  factory SportsPrediction.fromJson(Map<String, dynamic> json) {
    final rawProbabilities = json['probabilities'];
    return SportsPrediction(
      source: '${json['source'] ?? ''}',
      market: '${json['market'] ?? ''}',
      recommendation: '${json['recommendation'] ?? ''}',
      confidencePercent: (json['confidence_percent'] as num?)?.toDouble() ?? 0,
      expectedGoalsHome: '${json['expected_goals_home'] ?? ''}',
      expectedGoalsAway: '${json['expected_goals_away'] ?? ''}',
      underOrOver: '${json['under_over'] ?? ''}',
      winOrDraw: '${json['win_or_draw'] ?? ''}',
      probabilities: rawProbabilities is Map
          ? rawProbabilities.map(
              (key, value) => MapEntry(
                '$key',
                value is num
                    ? value.toDouble()
                    : double.tryParse('$value') ?? 0,
              ),
            )
          : const {},
    );
  }
}

class SportsOddsOption {
  const SportsOddsOption({required this.name, required this.odds});

  final String name;
  final double odds;

  factory SportsOddsOption.fromJson(Map<String, dynamic> json) {
    final rawOdds = json['odd'];
    return SportsOddsOption(
      name: '${json['name'] ?? ''}',
      odds: rawOdds is num
          ? rawOdds.toDouble()
          : double.tryParse('$rawOdds') ?? 0,
    );
  }
}

class SportsOddsMarket {
  const SportsOddsMarket({required this.name, required this.options});

  final String name;
  final List<SportsOddsOption> options;

  factory SportsOddsMarket.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    return SportsOddsMarket(
      name: '${json['name'] ?? ''}',
      options: rawOptions is List
          ? rawOptions
                .whereType<Map>()
                .map(
                  (option) => SportsOddsOption.fromJson(
                    Map<String, dynamic>.from(option),
                  ),
                )
                .where((option) => option.name.isNotEmpty && option.odds > 1)
                .toList()
          : const [],
    );
  }
}

class SportsBookmakerOdds {
  const SportsBookmakerOdds({required this.bookmaker, required this.markets});

  final String bookmaker;
  final List<SportsOddsMarket> markets;

  factory SportsBookmakerOdds.fromJson(Map<String, dynamic> json) {
    final rawMarkets = json['markets'];
    return SportsBookmakerOdds(
      bookmaker: '${json['bookmaker'] ?? ''}',
      markets: rawMarkets is List
          ? rawMarkets
                .whereType<Map>()
                .map(
                  (market) => SportsOddsMarket.fromJson(
                    Map<String, dynamic>.from(market),
                  ),
                )
                .where((market) => market.options.isNotEmpty)
                .toList()
          : const [],
    );
  }
}

class SportsMatch {
  const SportsMatch({
    required this.id,
    required this.kickoff,
    required this.eventType,
    required this.league,
    required this.leagueCountry,
    required this.leagueRound,
    required this.venue,
    required this.venueCity,
    required this.status,
    required this.homeTeam,
    required this.homeLogo,
    required this.awayTeam,
    required this.awayLogo,
    required this.sources,
    required this.predictions,
    required this.bookmakerOdds,
  });

  final String id;
  final String kickoff;
  final String eventType;
  final String league;
  final String leagueCountry;
  final String leagueRound;
  final String venue;
  final String venueCity;
  final String status;
  final String homeTeam;
  final String homeLogo;
  final String awayTeam;
  final String awayLogo;
  final List<String> sources;
  final List<SportsPrediction> predictions;
  final List<SportsBookmakerOdds> bookmakerOdds;

  factory SportsMatch.fromJson(Map<String, dynamic> json) {
    return SportsMatch(
      id: '${json['id'] ?? ''}',
      kickoff: '${json['kickoff'] ?? ''}',
      eventType: '${json['event_type'] ?? 'Match'}',
      league: '${json['league'] ?? ''}',
      leagueCountry: '${json['league_country'] ?? ''}',
      leagueRound: '${json['league_round'] ?? ''}',
      venue: '${json['venue'] ?? ''}',
      venueCity: '${json['venue_city'] ?? ''}',
      status: '${json['status'] ?? ''}',
      homeTeam: '${json['home_team'] ?? ''}',
      homeLogo: '${json['home_logo'] ?? ''}',
      awayTeam: '${json['away_team'] ?? ''}',
      awayLogo: '${json['away_logo'] ?? ''}',
      sources: (json['sources'] is List ? json['sources'] as List : const [])
          .whereType<String>()
          .toList(),
      predictions:
          (json['predictions'] is List ? json['predictions'] as List : const [])
              .whereType<Map>()
              .map(
                (prediction) => SportsPrediction.fromJson(
                  Map<String, dynamic>.from(prediction),
                ),
              )
              .toList(),
      bookmakerOdds:
          (json['bookmaker_odds'] is List
                  ? json['bookmaker_odds'] as List
                  : const [])
              .whereType<Map>()
              .map(
                (bookmaker) => SportsBookmakerOdds.fromJson(
                  Map<String, dynamic>.from(bookmaker),
                ),
              )
              .where((bookmaker) => bookmaker.markets.isNotEmpty)
              .toList(),
    );
  }
}

class SportsCouponPick {
  const SportsCouponPick({
    required this.matchId,
    required this.matchLabel,
    required this.league,
    required this.kickoff,
    required this.bookmaker,
    required this.market,
    required this.selection,
    required this.odds,
  });

  final String matchId;
  final String matchLabel;
  final String league;
  final String kickoff;
  final String bookmaker;
  final String market;
  final String selection;
  final double odds;
}

double calculateCombinedSportsOdds(List<SportsCouponPick> picks) {
  return picks.fold(1.0, (total, pick) => total * pick.odds);
}

class TodaySportsPredictions {
  const TodaySportsPredictions({
    required this.date,
    required this.timezone,
    required this.matches,
    required this.warnings,
    required this.cached,
    required this.stale,
  });

  final String date;
  final String timezone;
  final List<SportsMatch> matches;
  final List<String> warnings;
  final bool cached;
  final bool stale;

  factory TodaySportsPredictions.fromJson(Map<String, dynamic> json) {
    final rawMatches = json['matches'];
    final rawWarnings = json['warnings'];
    return TodaySportsPredictions(
      date: '${json['date'] ?? ''}',
      timezone: '${json['timezone'] ?? 'Africa/Lome'}',
      matches: rawMatches is List
          ? rawMatches
                .whereType<Map>()
                .map(
                  (match) =>
                      SportsMatch.fromJson(Map<String, dynamic>.from(match)),
                )
                .toList()
          : const [],
      warnings: rawWarnings is List
          ? rawWarnings.whereType<String>().toList()
          : const [],
      cached: json['cached'] == true,
      stale: json['stale'] == true,
    );
  }
}

class ApiService {
  ApiService({http.Client? client, Uri? endpoint})
    : _client = client ?? http.Client(),
      _endpoint = endpoint ?? Uri.parse(apiBaseUrl);

  final http.Client _client;
  final Uri _endpoint;

  Future<void> checkServerAvailable() async {
    await _get({
      'action': 'health_check',
    }, timeout: const Duration(seconds: 60));
  }

  Future<List<Coupon>> getCoupons() async {
    final result = await _get({'action': 'get_all'});
    final rows = result['coupons'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas la liste des coupons.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => Coupon.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<Coupon>> getFreeCoupons() async {
    final result = await _get({'action': 'get_free_coupons'});
    final rows = result['coupons'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => Coupon.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<CouponComment>> getCouponComments({
    required UserSession user,
    required int couponId,
  }) async {
    final result = await _get({
      'action': 'get_coupon_comments',
      'coupon_id': '$couponId',
    }, bearerToken: user.token);
    final rows = result['comments'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas les commentaires.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => CouponComment.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> addCouponComment({
    required UserSession user,
    required int couponId,
    required String content,
  }) async {
    await _post({
      'action': 'add_coupon_comment',
      'coupon_id': couponId,
      'content': content,
    }, bearerToken: user.token);
  }

  Future<void> deleteCouponComment({
    required UserSession user,
    required int commentId,
  }) async {
    await _post({
      'action': 'delete_coupon_comment',
      'comment_id': commentId,
    }, bearerToken: user.token);
  }

  Future<List<CommunityNetwork>> getNetworks({UserSession? user}) async {
    final result = await _get({
      'action': 'get_networks',
    }, bearerToken: user?.token);
    final rows = result['networks'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => CommunityNetwork.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<CouponPayment> requestCouponPayment({
    required UserSession user,
    required int couponId,
    required String provider,
    required String countryCode,
    required String phoneNumber,
  }) async {
    final result = await _post({
      'action': 'request_coupon_payment',
      'coupon_id': couponId,
      'provider': provider,
      'country_code': countryCode,
      'phone_number': phoneNumber,
    }, bearerToken: user.token);
    final payment = CouponPayment.fromJson(result);
    if (payment.id.isEmpty) {
      throw const ApiException(
        'Le serveur n’a pas confirmé la demande de paiement.',
      );
    }
    return payment;
  }

  Future<CouponPayment> requestManualCouponPayment({
    required UserSession user,
    required int couponId,
    required String provider,
    required String phoneNumber,
  }) async {
    final result = await _post({
      'action': 'request_manual_coupon_payment',
      'coupon_id': couponId,
      'provider': provider,
      'phone_number': phoneNumber,
    }, bearerToken: user.token);
    final payment = CouponPayment.fromJson(result);
    if (payment.id.isEmpty) {
      throw const ApiException(
        'Le serveur n’a pas confirmé la demande de transfert.',
      );
    }
    return payment;
  }

  Future<void> submitManualCouponPayment({
    required UserSession user,
    required String paymentId,
    required String buyerReference,
    String? receiptPath,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      _endpoint.replace(
        queryParameters: {'action': 'submit_manual_coupon_payment'},
      ),
    );
    request.headers['Accept'] = 'application/json';
    request.headers['Authorization'] = 'Bearer ${user.token}';
    request.fields['payment_id'] = paymentId;
    request.fields['buyer_reference'] = buyerReference;
    try {
      if (receiptPath != null) {
        request.files.add(
          await http.MultipartFile.fromPath('receipt', receiptPath),
        );
      }
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 45));
      _parseResponse(await http.Response.fromStream(response));
    } on http.ClientException {
      throw const ApiException(
        'Impossible d’envoyer le reçu. Vérifie ta connexion au serveur.',
      );
    } on FileSystemException {
      throw const ApiException('Impossible de lire la capture du reçu.');
    } on TimeoutException {
      throw const ApiException('L’envoi du reçu a expiré.');
    }
  }

  Future<Uint8List> getManualCouponPaymentReceipt({
    required UserSession user,
    required String paymentId,
  }) async {
    final result = await _get({
      'action': 'get_manual_coupon_payment_receipt',
      'payment_id': paymentId,
    }, bearerToken: user.token);
    final encodedImage = result['image_base64'];
    if (encodedImage is! String || encodedImage.isEmpty) {
      throw const ApiException('La réponse ne contient pas le reçu.');
    }
    try {
      return base64Decode(encodedImage);
    } on FormatException {
      throw const ApiException('Le reçu reçu du serveur est invalide.');
    }
  }

  Future<void> confirmManualCouponPayment({
    required UserSession user,
    required String paymentId,
  }) async {
    await _post({
      'action': 'confirm_manual_coupon_payment',
      'payment_id': paymentId,
    }, bearerToken: user.token);
  }

  Future<String> getCouponPaymentStatus({
    required UserSession user,
    required String paymentId,
  }) async {
    final result = await _get({
      'action': 'get_coupon_payment_status',
      'payment_id': paymentId,
    }, bearerToken: user.token);
    return '${result['payment_status'] ?? 'PENDING'}';
  }

  Future<Coupon> getPurchasedCoupon({
    required UserSession user,
    required int couponId,
  }) async {
    final result = await _get({
      'action': 'get_purchased_coupon',
      'coupon_id': '$couponId',
    }, bearerToken: user.token);
    final coupon = result['coupon'];
    if (coupon is! Map) {
      throw const ApiException('La réponse ne contient pas le coupon payé.');
    }
    return Coupon.fromJson(Map<String, dynamic>.from(coupon));
  }

  Future<CreatorWallet> getCreatorWallet({required UserSession user}) async {
    final result = await _get({
      'action': 'get_creator_wallet',
    }, bearerToken: user.token);
    return CreatorWallet.fromJson(result);
  }

  Future<CreatorWithdrawal> requestCreatorWithdrawal({
    required UserSession user,
    required int amount,
    required String provider,
    required String phoneNumber,
  }) async {
    final result = await _post({
      'action': 'request_creator_withdrawal',
      'amount': amount,
      'provider': provider,
      'phone_number': phoneNumber,
    }, bearerToken: user.token);
    final withdrawal = CreatorWithdrawal.fromJson(result);
    if (withdrawal.id < 1) {
      throw const ApiException(
        'Le serveur n’a pas confirmé la demande de retrait.',
      );
    }
    return withdrawal;
  }

  Future<List<CreatorWithdrawal>> getAdminWithdrawals({
    required UserSession user,
  }) async {
    final result = await _get({
      'action': 'get_admin_withdrawals',
    }, bearerToken: user.token);
    final rows = result['withdrawals'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas les demandes de retrait.',
      );
    }
    return rows
        .whereType<Map>()
        .map(
          (row) => CreatorWithdrawal.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList();
  }

  Future<String> reviewCreatorWithdrawal({
    required UserSession user,
    required int withdrawalId,
    required String decision,
  }) async {
    final result = await _post({
      'action': 'review_creator_withdrawal',
      'withdrawal_id': withdrawalId,
      'decision': decision,
    }, bearerToken: user.token);
    final status = '${result['withdrawal_status'] ?? ''}';
    if (status.isEmpty) {
      throw const ApiException(
        'Le serveur n’a pas confirmé la décision de retrait.',
      );
    }
    return status;
  }

  Future<List<Coupon>> getNetworkCoupons({
    required UserSession user,
    required String networkCode,
  }) async {
    final result = await _get({
      'action': 'get_network_coupons',
      'network_code': networkCode,
    }, bearerToken: user.token);
    final rows = result['coupons'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => Coupon.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<NetworkCouponWin>> getNetworkCouponWins({
    required UserSession user,
    required String networkCode,
  }) async {
    final result = await _get({
      'action': 'get_network_coupon_wins',
      'network_code': networkCode,
    }, bearerToken: user.token);
    final rows = result['wins'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas les coupons gagnés.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => NetworkCouponWin.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> publishNetworkCouponWin({
    required UserSession user,
    required String networkCode,
    required String couponTitle,
    required String comment,
    required String imagePath,
  }) async {
    final filename = await _uploadNetworkCouponWinImage(
      user: user,
      networkCode: networkCode,
      imagePath: imagePath,
    );
    await _post({
      'action': 'publish_network_coupon_win',
      'network_code': networkCode,
      'coupon_title': couponTitle,
      'comment': comment,
      'image_filename': filename,
    }, bearerToken: user.token);
  }

  Future<void> reactToNetworkCouponWin({
    required UserSession user,
    required int winId,
    required String emoji,
  }) async {
    await _post({
      'action': 'react_to_network_coupon_win',
      'win_id': winId,
      'emoji': emoji,
    }, bearerToken: user.token);
  }

  Future<bool> deleteNetworkCouponWin({
    required UserSession user,
    required int winId,
  }) async {
    final result = await _post({
      'action': 'delete_network_coupon_win',
      'win_id': winId,
    }, bearerToken: user.token);
    final imageRemoved = result['image_removed'];
    if (imageRemoved is! bool) {
      throw const ApiException(
        'Le serveur n’a pas confirmé le nettoyage de la capture.',
      );
    }
    return imageRemoved;
  }

  Uri networkCouponWinImageUri({
    required String networkCode,
    required String filename,
  }) {
    return _endpoint.replace(
      queryParameters: {
        'action': 'get_network_coupon_win_image',
        'network_code': networkCode,
        'filename': filename,
      },
    );
  }

  Future<String> _uploadNetworkCouponWinImage({
    required UserSession user,
    required String networkCode,
    required String imagePath,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      _endpoint.replace(
        queryParameters: {'action': 'upload_network_coupon_win_image'},
      ),
    );
    request.headers['Accept'] = 'application/json';
    request.headers['Authorization'] = 'Bearer ${user.token}';
    request.fields['network_code'] = networkCode;
    try {
      request.files.add(await http.MultipartFile.fromPath('image', imagePath));
      final streamedResponse = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamedResponse);
      final result = _parseResponse(response);
      final filename = result['filename'];
      if (filename is! String || filename.isEmpty) {
        throw const ApiException(
          'Le serveur n’a pas confirmé le téléversement de l’image.',
        );
      }
      return filename;
    } on http.ClientException {
      throw const ApiException(
        'Impossible de téléverser la capture du gain. Vérifie la connexion.',
      );
    } on FileSystemException {
      throw const ApiException('Impossible de lire la capture sélectionnée.');
    } on TimeoutException {
      throw const ApiException('Le téléversement de la capture a expiré.');
    }
  }

  Future<ReferralInfo> getReferralInfo({required UserSession user}) async {
    final result = await _get({
      'action': 'get_referral_info',
    }, bearerToken: user.token);
    return ReferralInfo.fromJson(result);
  }

  Future<({List<AppNotification> notifications, int unreadCount})>
  getNotifications({required UserSession user}) async {
    final result = await _get({
      'action': 'get_notifications',
    }, bearerToken: user.token);
    final rows = result['notifications'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas les notifications.',
      );
    }
    return (
      notifications: rows
          .whereType<Map>()
          .map(
            (row) => AppNotification.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList(),
      unreadCount: int.tryParse('${result['unread_count'] ?? 0}') ?? 0,
    );
  }

  Future<List<UserHistoryEntry>> getUserHistory({
    required UserSession user,
  }) async {
    final result = await _get({
      'action': 'get_user_history',
    }, bearerToken: user.token);
    final rows = result['history'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas l’historique du compte.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => UserHistoryEntry.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> deleteUserHistoryEntry({
    required UserSession user,
    required String historyKey,
  }) async {
    await _post({
      'action': 'delete_user_history_entry',
      'history_key': historyKey,
    }, bearerToken: user.token);
  }

  Future<void> markNotificationsRead({
    required UserSession user,
    int? notificationId,
  }) async {
    await _post({
      'action': 'mark_notifications_read',
      'notification_id': ?notificationId,
    }, bearerToken: user.token);
  }

  Future<void> deleteNotification({
    required UserSession user,
    required int notificationId,
  }) async {
    await _post({
      'action': 'delete_notification',
      'notification_id': notificationId,
    }, bearerToken: user.token);
  }

  Future<bool> deleteNetworkMessage({
    required UserSession user,
    required int messageId,
  }) async {
    final result = await _post({
      'action': 'delete_network_message',
      'message_id': messageId,
    }, bearerToken: user.token);
    return switch (result['scope']) {
      'everyone' => true,
      'self' => false,
      _ => throw const ApiException(
        'Le serveur n’a pas confirmé la suppression du message.',
      ),
    };
  }

  Future<LiveKitCallCredentials> claimNetworkCallJoin({
    required UserSession user,
    required int notificationId,
  }) async {
    final result = await _post({
      'action': 'claim_network_call_join',
      'notification_id': notificationId,
    }, bearerToken: user.token);
    return LiveKitCallCredentials.fromJson(result);
  }

  Future<List<NetworkMessage>> getNetworkMessages({
    required UserSession user,
    required String networkCode,
  }) async {
    final result = await _get({
      'action': 'get_network_messages',
      'network_code': networkCode,
    }, bearerToken: user.token);
    final rows = result['messages'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas la discussion.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => NetworkMessage.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<PublicMoment>> getPublicMoments() async {
    final result = await _get({'action': 'get_public_moments'});
    final rows = result['moments'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas les publications.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => PublicMoment.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> deletePublicMoment({
    required UserSession user,
    required int momentId,
  }) async {
    await _post({
      'action': 'delete_public_moment',
      'moment_id': momentId,
    }, bearerToken: user.token);
  }

  Future<TodaySportsPredictions> getTodaySportsPredictions() async {
    final result = await _get({
      'action': 'get_today_sports_predictions',
    }, timeout: const Duration(seconds: 90));
    final data = result['data'];
    if (data is! Map) {
      throw const ApiException(
        'La réponse de l’API ne contient pas les pronostics du jour.',
      );
    }
    return TodaySportsPredictions.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> publishPublicMoment({
    required UserSession user,
    required String postType,
    String? content,
    String? mediaPath,
  }) async {
    if (mediaPath == null) {
      await _post({
        'action': 'publish_public_moment',
        'post_type': postType,
        'content': content ?? '',
      }, bearerToken: user.token);
      return;
    }

    final request = http.MultipartRequest(
      'POST',
      _endpoint.replace(queryParameters: {'action': 'publish_public_moment'}),
    );
    request.headers['Accept'] = 'application/json';
    request.headers['Authorization'] = 'Bearer ${user.token}';
    request.fields['post_type'] = postType;
    request.fields['content'] = content ?? '';
    try {
      request.files.add(await http.MultipartFile.fromPath('media', mediaPath));
      final response = await _client
          .send(request)
          .timeout(const Duration(minutes: 3));
      _parseResponse(await http.Response.fromStream(response));
    } on http.ClientException {
      throw const ApiException(
        'Impossible de publier le média. Vérifiez votre connexion.',
      );
    } on FileSystemException {
      throw const ApiException('Impossible de lire le fichier sélectionné.');
    } on TimeoutException {
      throw const ApiException('Le téléversement du média a expiré.');
    }
  }

  Uri publicMomentMediaUri(String filename) => _endpoint.replace(
    queryParameters: {
      'action': 'get_public_moment_media',
      'filename': filename,
    },
  );

  Future<void> sendNetworkTextMessage({
    required UserSession user,
    required String networkCode,
    required String content,
  }) async {
    await _post({
      'action': 'send_network_message',
      'network_code': networkCode,
      'message_type': 'TEXT',
      'content': content,
    }, bearerToken: user.token);
  }

  Future<void> sendNetworkVoiceMessage({
    required UserSession user,
    required String networkCode,
    required String audioPath,
    required int durationSeconds,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      _endpoint.replace(queryParameters: {'action': 'upload_network_audio'}),
    );
    request.headers['Accept'] = 'application/json';
    request.headers['Authorization'] = 'Bearer ${user.token}';
    request.fields['network_code'] = networkCode;
    try {
      request.files.add(await http.MultipartFile.fromPath('audio', audioPath));
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      final result = _parseResponse(await http.Response.fromStream(response));
      final filename = result['filename'];
      if (filename is! String || filename.isEmpty) {
        throw const ApiException('Le serveur n’a pas confirmé le vocal.');
      }
      await _post({
        'action': 'send_network_message',
        'network_code': networkCode,
        'message_type': 'AUDIO',
        'audio_filename': filename,
        'duration_seconds': durationSeconds,
      }, bearerToken: user.token);
    } on http.ClientException {
      throw const ApiException(
        'Impossible d’envoyer le vocal. Vérifiez la connexion au serveur.',
      );
    } on FileSystemException {
      throw const ApiException('Impossible de lire l’enregistrement vocal.');
    } on TimeoutException {
      throw const ApiException('L’envoi du vocal a expiré.');
    }
  }

  Future<Uint8List> downloadNetworkVoiceMessage({
    required UserSession user,
    required String networkCode,
    required String filename,
  }) async {
    final uri = _endpoint.replace(
      queryParameters: {
        'action': 'get_network_audio',
        'network_code': networkCode,
        'filename': filename,
      },
    );
    try {
      final response = await _client
          .get(uri, headers: {'Authorization': 'Bearer ${user.token}'})
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          'Impossible de récupérer le vocal (${response.statusCode}).',
        );
      }
      return response.bodyBytes;
    } on http.ClientException {
      throw const ApiException('Impossible de récupérer le vocal.');
    } on TimeoutException {
      throw const ApiException('Le téléchargement du vocal a expiré.');
    }
  }

  Future<LiveKitCallCredentials> startNetworkCall({
    required UserSession user,
    required String networkCode,
    required String callType,
  }) async {
    final result = await _post({
      'action': 'start_network_call',
      'network_code': networkCode,
      'call_type': callType,
    }, bearerToken: user.token);
    return LiveKitCallCredentials.fromJson(result);
  }

  Future<UserSession> login(String phone, String password) async {
    final result = await _post({
      'action': 'login',
      'phone': phone,
      'password': password,
    });
    return _sessionFromResult(result);
  }

  Future<UserSession> register({
    required String name,
    required String phone,
    required String password,
    String? referralCode,
  }) async {
    final payload = <String, dynamic>{
      'action': 'register',
      'name': name,
      'phone': phone,
      'password': password,
    };
    if (referralCode != null && referralCode.trim().isNotEmpty) {
      payload['referral_code'] = referralCode.trim();
    }
    final result = await _post(payload);
    return _sessionFromResult(result);
  }

  Future<void> publishCoupon({
    required UserSession user,
    required String title,
    required String sport,
    required String bookingCode,
    required String bookmaker,
    required double odds,
    required String price,
    required String matchDetails,
    required String description,
    required String imagePath,
    String? networkCode,
  }) async {
    final photoFilename = await _uploadCouponImage(
      user: user,
      imagePath: imagePath,
    );
    final payload = <String, dynamic>{
      'action': 'add_coupon',
      'title': title,
      'sport': sport,
      'booking_code': bookingCode,
      'bookmaker': bookmaker,
      'odds': odds,
      'price': price,
      'match_details': matchDetails,
      'description': description,
      'photo_filename': photoFilename,
    };
    if (networkCode != null) payload['network_code'] = networkCode;
    await _post(payload, bearerToken: user.token);
  }

  Future<String> _uploadCouponImage({
    required UserSession user,
    required String imagePath,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      _endpoint.replace(queryParameters: {'action': 'upload_coupon_image'}),
    );
    request.headers['Accept'] = 'application/json';
    request.headers['Authorization'] = 'Bearer ${user.token}';
    try {
      request.files.add(await http.MultipartFile.fromPath('image', imagePath));
      final streamedResponse = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamedResponse);
      final result = _parseResponse(response);
      final filename = result['filename'];
      if (filename is! String || filename.isEmpty) {
        throw const ApiException(
          'Le serveur n’a pas confirmé le téléversement de l’image.',
        );
      }
      return filename;
    } on http.ClientException {
      throw const ApiException(
        'Impossible de téléverser la capture. Vérifiez la connexion au serveur.',
      );
    } on FileSystemException {
      throw const ApiException('Impossible de lire la capture sélectionnée.');
    } on TimeoutException {
      throw const ApiException('Le téléversement de la capture a expiré.');
    }
  }

  Future<String> createNetwork({
    required UserSession user,
    required String name,
    required String description,
    int? maxMembers,
  }) async {
    final result = await _post({
      'action': 'add_network',
      'network_name': name,
      'description': description,
      'max_members': maxMembers,
    }, bearerToken: user.token);
    final code = result['network_code'];
    if (code is! String || code.isEmpty) {
      throw const ApiException(
        'Le serveur n’a pas renvoyé le code d’invitation du réseau.',
      );
    }
    return code;
  }

  Future<void> joinNetwork({
    required UserSession user,
    required String code,
  }) async {
    await _post({
      'action': 'join_network',
      'network_code': code,
    }, bearerToken: user.token);
  }

  Future<({bool isFollowing, int followerCount})> followNetwork({
    required UserSession user,
    required String code,
  }) => _setNetworkFollow(user: user, code: code, follow: true);

  Future<({bool isFollowing, int followerCount})> unfollowNetwork({
    required UserSession user,
    required String code,
  }) => _setNetworkFollow(user: user, code: code, follow: false);

  Future<({bool isFollowing, int followerCount})> _setNetworkFollow({
    required UserSession user,
    required String code,
    required bool follow,
  }) async {
    final result = await _post({
      'action': follow ? 'follow_network' : 'unfollow_network',
      'network_code': code,
    }, bearerToken: user.token);
    return (
      isFollowing:
          result['is_following'] == true || '${result['is_following']}' == '1',
      followerCount: int.tryParse('${result['follower_count'] ?? 0}') ?? 0,
    );
  }

  Future<List<NetworkFollower>> getNetworkFollowers({
    required UserSession user,
    required String networkCode,
  }) async {
    final result = await _get({
      'action': 'get_network_followers',
      'network_code': networkCode,
    }, bearerToken: user.token);
    final rows = result['followers'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas la liste des abonnés.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => NetworkFollower.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<NetworkMember>> getNetworkMembers({
    required UserSession user,
    required String networkCode,
  }) async {
    final result = await _get({
      'action': 'get_network_members',
      'network_code': networkCode,
    }, bearerToken: user.token);
    final rows = result['members'];
    if (rows is! List) {
      throw const ApiException(
        'La réponse de l’API ne contient pas les membres du réseau.',
      );
    }
    return rows
        .whereType<Map>()
        .map((row) => NetworkMember.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> blockNetworkMember({
    required UserSession user,
    required String networkCode,
    required int memberUserId,
  }) async {
    await _post({
      'action': 'block_network_member',
      'network_code': networkCode,
      'user_id': memberUserId,
    }, bearerToken: user.token);
  }

  Future<bool> setNetworkClosed({
    required UserSession user,
    required String networkCode,
    required bool isClosed,
  }) async {
    final result = await _post({
      'action': 'set_network_closed',
      'network_code': networkCode,
      'is_closed': isClosed,
    }, bearerToken: user.token);
    return result['is_closed'] == true || '${result['is_closed']}' == '1';
  }

  Future<void> deleteNetwork({
    required UserSession user,
    required String networkCode,
  }) async {
    await _post({
      'action': 'delete_network',
      'network_code': networkCode,
    }, bearerToken: user.token);
  }

  Future<void> deleteCoupon({
    required UserSession user,
    required int couponId,
  }) async {
    await _post({
      'action': 'delete_coupon',
      'coupon_id': couponId,
    }, bearerToken: user.token);
  }

  Future<UserSession> updateProfile({
    required UserSession user,
    required String name,
    required bool notificationsEnabled,
  }) async {
    final result = await _post({
      'action': 'update_profile',
      'name': name,
      'notifications_enabled': notificationsEnabled ? 1 : 0,
    }, bearerToken: user.token);
    final profile = result['user'];
    if (profile is! Map) return user;
    return UserSession.fromJson(Map<String, dynamic>.from(profile), user.token);
  }

  Future<UserSession> uploadProfilePhoto({
    required UserSession user,
    required String imagePath,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      _endpoint.replace(queryParameters: {'action': 'upload_profile_photo'}),
    );
    request.headers['Accept'] = 'application/json';
    request.headers['Authorization'] = 'Bearer ${user.token}';
    try {
      request.files.add(await http.MultipartFile.fromPath('image', imagePath));
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 45));
      final result = _parseResponse(await http.Response.fromStream(response));
      final profile = result['user'];
      if (profile is! Map) {
        throw const ApiException(
          'Le serveur n’a pas confirmé la mise à jour de la photo.',
        );
      }
      return UserSession.fromJson(
        Map<String, dynamic>.from(profile),
        user.token,
      );
    } on http.ClientException {
      throw const ApiException(
        'Impossible de téléverser la photo. Vérifiez la connexion au serveur.',
      );
    } on FileSystemException {
      throw const ApiException('Impossible de lire la photo sélectionnée.');
    } on TimeoutException {
      throw const ApiException('Le téléversement de la photo a expiré.');
    }
  }

  Future<int?> updateNetworkMemberLimit({
    required UserSession user,
    required String networkCode,
    required int? maxMembers,
  }) async {
    final result = await _post({
      'action': 'update_network_settings',
      'network_code': networkCode,
      'max_members': maxMembers,
    }, bearerToken: user.token);
    return int.tryParse('${result['max_members'] ?? ''}');
  }

  Future<void> changePassword({
    required UserSession user,
    required String currentPassword,
    required String newPassword,
  }) async {
    await _post({
      'action': 'change_password',
      'current_password': currentPassword,
      'new_password': newPassword,
    }, bearerToken: user.token);
  }

  Future<void> deleteAccount({
    required UserSession user,
    required String password,
  }) async {
    await _post({
      'action': 'delete_account',
      'password': password,
    }, bearerToken: user.token);
  }

  Future<void> logout(UserSession user) async {
    await _post({'action': 'logout'}, bearerToken: user.token);
  }

  Future<UserSession> restoreSession(UserSession session) async {
    final result = await _get({
      'action': 'get_current_user',
    }, bearerToken: session.token);
    final user = result['user'];
    if (user is! Map) {
      throw const ApiException(
        'La réponse de l’API ne contient pas le profil utilisateur.',
      );
    }
    return UserSession.fromJson(Map<String, dynamic>.from(user), session.token);
  }

  UserSession _sessionFromResult(Map<String, dynamic> result) {
    final user = result['user'];
    final token = result['session_token'];
    if (user is! Map || token is! String || token.isEmpty) {
      throw const ApiException(
        'La réponse de l’API ne contient pas une session valide.',
      );
    }
    return UserSession.fromJson(Map<String, dynamic>.from(user), token);
  }

  Future<Map<String, dynamic>> _get(
    Map<String, String> query, {
    String? bearerToken,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final uri = _endpoint.replace(queryParameters: query);
    final headers = <String, String>{'Accept': 'application/json'};
    if (bearerToken != null) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }
    try {
      final response = await _client
          .get(uri, headers: headers)
          .timeout(timeout);
      return _parseResponse(response);
    } on http.ClientException {
      throw const ApiException(
        'Impossible de joindre le serveur. Vérifiez votre connexion et l’adresse de l’API.',
      );
    } on TimeoutException {
      throw const ApiException('Le serveur met trop de temps à répondre.');
    }
  }

  Future<Map<String, dynamic>> _post(
    Map<String, dynamic> payload, {
    String? bearerToken,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json; charset=UTF-8',
    };
    if (bearerToken != null) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }

    try {
      final response = await _client
          .post(_endpoint, headers: headers, body: jsonEncode(payload))
          .timeout(const Duration(seconds: 15));
      return _parseResponse(response);
    } on http.ClientException {
      throw const ApiException(
        'Impossible de joindre le serveur. Vérifiez votre connexion et l’adresse de l’API.',
      );
    } on TimeoutException {
      throw const ApiException('Le serveur met trop de temps à répondre.');
    }
  }

  Map<String, dynamic> _parseResponse(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      try {
        final error = jsonDecode(utf8.decode(response.bodyBytes));
        if (error is Map && error['message'] is String) {
          throw ApiException(
            error['message'] as String,
            statusCode: response.statusCode,
          );
        }
      } on FormatException {
        throw ApiException(
          'Erreur du serveur (${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      throw ApiException(
        'Erreur du serveur (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ApiException('Le serveur a renvoyé une réponse invalide.');
    }

    if (decoded is! Map) {
      throw const ApiException('Le serveur a renvoyé une réponse invalide.');
    }
    final result = Map<String, dynamic>.from(decoded);
    if (result['status'] != 'success') {
      throw ApiException('${result['message'] ?? 'La requête a échoué.'}');
    }
    return result;
  }
}
