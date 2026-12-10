import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'api_service.dart';
import 'history_page.dart';
import 'livekit_call_page.dart';
import 'moments_page.dart';
import 'network_chat_page.dart';
import 'notifications_page.dart';
import 'sports_predictions_page.dart';

const _ink = Color(0xFF1B2B3B);
const _muted = Color(0xFF6D7E8E);
const _appBarBlue = Color(0xFF0B2A58);
const _navigationIndicatorBlue = Color(0xFF244A7D);
const _actionGreen = Color(0xFF16833E);
const _emptyCouponPanelBackground = Color(0xFFE7F1F8);
const _networksTabIndex = 4;
const _accountTabIndex = 5;
const _secureStorage = FlutterSecureStorage();
const _userSessionStorageKey = 'ukb_user_session';
const _hasAuthenticatedKey = 'ukb_has_authenticated_before';

String _appPasscodeKeyFor(int userId) => 'ukb_app_lock_code_$userId';
String _appPasscodeEnabledKeyFor(int userId) => 'ukb_app_lock_enabled_$userId';

Color _panelSurface(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return scheme.brightness == Brightness.dark
      ? scheme.surfaceContainerLow
      : Colors.white;
}

String _formatCfa(int amount) {
  final digits = amount.abs().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ' ',
  );
  return '${amount < 0 ? '-' : ''}$digits FCFA';
}

String _networkInviteLink(String code) =>
    Uri(scheme: 'ukbservice', host: 'network', pathSegments: [code]).toString();

Future<void> _copyCode(
  BuildContext context,
  String code,
  String description,
) async {
  try {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$description copié.')));
  } on PlatformException {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Impossible de copier ce code.')),
    );
  } on MissingPluginException {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('La copie n’est pas disponible.')),
    );
  }
}

class _CircularBrandLogo extends StatelessWidget {
  const _CircularBrandLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final borderWidth = size > 60 ? 2.0 : 1.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF2D7CFF), width: borderWidth),
        boxShadow: size > 60
            ? const [
                BoxShadow(
                  color: Color(0x662D7CFF),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: ClipOval(
        child: ColoredBox(
          color: _appBarBlue,
          child: Center(
            child: ClipOval(
              child: Image.asset(
                'assets/branding/ukb_service_logo.jpeg',
                width: size * .84,
                height: size * .84,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _creationFlowBackground(Widget child) {
  return Stack(
    children: [
      Positioned.fill(
        child: ClipRect(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
            child: Image.asset(
              'assets/create_publish_background.jpeg',
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
      const Positioned.fill(
        child: ColoredBox(color: Color.fromRGBO(255, 255, 255, 0.68)),
      ),
      child,
    ],
  );
}

class _AppearancePalette {
  const _AppearancePalette({required this.label, required this.seed});

  final String label;
  final Color seed;
}

const _appearancePalettes = <String, _AppearancePalette>{
  'blue': _AppearancePalette(label: 'Bleu clair', seed: Color(0xFF4D789B)),
  'green': _AppearancePalette(label: 'Vert', seed: Color(0xFF4A7D6E)),
  'purple': _AppearancePalette(label: 'Violet', seed: Color(0xFF716E91)),
};

const _backgroundColors = <String, Color>{
  'blue': Color(0xFFF2F7FB),
  'mint': Color(0xFFF2F8F3),
  'sand': Color(0xFFFAF7F0),
};

const _countryPaymentMethods = <String, List<(String, IconData)>>{
  '225': [
    ('Orange Money', Icons.phone_android_rounded),
    ('MTN Mobile Money', Icons.phone_android_rounded),
    ('Moov Money', Icons.phone_android_rounded),
    ('Wave', Icons.account_balance_wallet_outlined),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '221': [
    ('Orange Money', Icons.phone_android_rounded),
    ('Wave', Icons.account_balance_wallet_outlined),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '223': [
    ('Orange Money', Icons.phone_android_rounded),
    ('Moov Money', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '226': [
    ('Orange Money', Icons.phone_android_rounded),
    ('Moov Money', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '229': [
    ('MTN Mobile Money', Icons.phone_android_rounded),
    ('Moov Money', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '228': [
    ('TMoney', Icons.phone_android_rounded),
    ('Flooz', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '237': [
    ('Orange Money', Icons.phone_android_rounded),
    ('MTN Mobile Money', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '233': [
    ('MTN Mobile Money', Icons.phone_android_rounded),
    ('Telecel Cash', Icons.phone_android_rounded),
    ('AT Money', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '234': [
    ('OPay', Icons.account_balance_wallet_outlined),
    ('PalmPay', Icons.account_balance_wallet_outlined),
    ('Virement bancaire', Icons.account_balance_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '254': [
    ('M-Pesa', Icons.phone_android_rounded),
    ('Airtel Money', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
  '256': [
    ('MTN Mobile Money', Icons.phone_android_rounded),
    ('Airtel Money', Icons.phone_android_rounded),
    ('Visa / Mastercard', Icons.credit_card_rounded),
  ],
};

List<(String, IconData)> paymentMethodsForPhone(String phone) {
  var normalized = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (normalized.startsWith('00')) normalized = normalized.substring(2);
  final countryCode =
      _countryPaymentMethods.keys.where(normalized.startsWith).toList()
        ..sort((left, right) => right.length.compareTo(left.length));
  if (countryCode.isNotEmpty) {
    return _countryPaymentMethods[countryCode.first]!;
  }
  return const [
    ('Visa / Mastercard', Icons.credit_card_rounded),
    ('Virement bancaire', Icons.account_balance_rounded),
  ];
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.user, this.radius = 24});

  final UserSession user;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final photoUri = user.profilePhotoUri.isEmpty
        ? null
        : resolveCouponPhotoUri(user.profilePhotoUri);
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFE7F1F8),
      backgroundImage: photoUri == null
          ? null
          : NetworkImage(photoUri.toString()),
      child: photoUri == null
          ? Text(
              user.name.isEmpty ? 'U' : user.name[0].toUpperCase(),
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontSize: radius * .72,
                fontWeight: FontWeight.w800,
              ),
            )
          : null,
    );
  }
}

void main() {
  runApp(const UkbServiceApp());
}

class UkbServiceApp extends StatefulWidget {
  const UkbServiceApp({super.key, this.apiService});

  final ApiService? apiService;

  @override
  State<UkbServiceApp> createState() => _UkbServiceAppState();
}

class _UkbServiceAppState extends State<UkbServiceApp> {
  final _preferences = SharedPreferences.getInstance();
  String _palette = 'blue';
  String _background = 'blue';
  bool _darkMode = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAppearance());
  }

  Future<void> _loadAppearance() async {
    try {
      final preferences = await _preferences;
      final palette = preferences.getString('appearance_palette');
      final background = preferences.getString('appearance_background');
      final darkMode = preferences.getBool('appearance_dark_mode') ?? false;
      if (!mounted) return;
      setState(() {
        if (_appearancePalettes.containsKey(palette)) _palette = palette!;
        if (_backgroundColors.containsKey(background)) {
          _background = background!;
        }
        _darkMode = darkMode;
      });
    } on MissingPluginException {
      debugPrint('Appearance preferences are unavailable in this runtime.');
    }
  }

  Future<void> _saveAppearance({
    required String palette,
    required String background,
    required bool darkMode,
  }) async {
    final preferences = await _preferences;
    await preferences.setString('appearance_palette', palette);
    await preferences.setString('appearance_background', background);
    await preferences.setBool('appearance_dark_mode', darkMode);
    if (mounted) {
      setState(() {
        _palette = palette;
        _background = background;
        _darkMode = darkMode;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = _appearancePalettes[_palette]!;
    return MaterialApp(
      title: 'Ukb_Service',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: _darkMode ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: _darkMode
            ? const Color(0xFF101010)
            : _backgroundColors[_background],
        colorScheme: ColorScheme.fromSeed(
          seedColor: palette.seed,
          brightness: _darkMode ? Brightness.dark : Brightness.light,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _actionGreen,
            foregroundColor: Colors.white,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: _actionGreen,
            foregroundColor: Colors.white,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: _actionGreen.withValues(alpha: 0.08),
            foregroundColor: _actionGreen,
            side: const BorderSide(color: _actionGreen),
          ),
        ),
        fontFamily: 'Roboto',
        appBarTheme: AppBarTheme(
          backgroundColor: _appBarBlue,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: _appBarBlue,
          indicatorColor: _navigationIndicatorBlue,
          iconTheme: WidgetStateProperty.resolveWith((states) {
            return const IconThemeData(color: Colors.white);
          }),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            return const TextStyle(
              color: Colors.white,
              fontSize: 11,
              height: 1,
              letterSpacing: -0.2,
              fontWeight: FontWeight.w500,
            );
          }),
        ),
      ),
      home: _AppShell(
        api: widget.apiService ?? ApiService(),
        palette: _palette,
        background: _background,
        darkMode: _darkMode,
        onAppearanceChanged: _saveAppearance,
      ),
    );
  }
}

class _AppShell extends StatefulWidget {
  const _AppShell({
    required this.api,
    required this.palette,
    required this.background,
    required this.darkMode,
    required this.onAppearanceChanged,
  });

  final ApiService api;
  final String palette;
  final String background;
  final bool darkMode;
  final Future<void> Function({
    required String palette,
    required String background,
    required bool darkMode,
  })
  onAppearanceChanged;

  @override
  State<_AppShell> createState() => _AppShellState();
}

enum _DiscoverSection {
  dashboard,
  coupons,
  sportsPredictions,
  games,
  rewards,
  referrals,
}

class _AppShellState extends State<_AppShell>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final AnimationController _startupAnimationController;
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _appLinkSubscription;
  bool _startupReady = false;
  bool _startupCheckInProgress = false;
  String? _startupError;
  bool _mustAuthenticate = false;
  bool _appLocked = false;
  bool _wasBackgrounded = false;
  int _tabIndex = 0;
  int _previousTabIndex = 0;
  _DiscoverSection _discoverSection = _DiscoverSection.dashboard;
  bool _accountFormInitiallyRegistering = false;
  bool _showRegistrationAd = false;
  UserSession? _user;
  List<Coupon> _coupons = [];
  List<Coupon> _freeCoupons = [];
  List<CommunityNetwork> _networks = [];
  bool _loadingCoupons = true;
  String? _loadError;
  int _unreadNotifications = 0;
  bool _refreshingNotifications = false;
  bool _showServicesPromotion = false;
  bool _showNetworksPromotion = false;
  bool _networksLoaded = false;
  Timer? _notificationTimer;
  String? _pendingReferralCode;
  String? _pendingNetworkCode;
  ReferralInfo? _referralInfo;

  @override
  void initState() {
    super.initState();
    _startupAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..forward();
    WidgetsBinding.instance.addObserver(this);
    _listenForAppLinks();
    unawaited(_runStartupCheck());
  }

  void _listenForAppLinks() {
    _appLinkSubscription = _appLinks.uriLinkStream.listen(
      (uri) => unawaited(_handleAppLink(uri)),
      onError: (Object error) =>
          debugPrint('Could not receive an app link: $error'),
    );
    unawaited(_handleInitialAppLink());
  }

  Future<void> _handleInitialAppLink() async {
    try {
      final uri = await _appLinks.getInitialLink();
      if (uri != null) await _handleAppLink(uri);
    } on PlatformException catch (error) {
      debugPrint('Could not read the initial app link: $error');
    } on MissingPluginException catch (error) {
      debugPrint('App links are unavailable in this runtime: $error');
    }
  }

  Future<void> _handleAppLink(Uri uri) async {
    if (uri.scheme != 'ukbservice') return;
    final code = uri.pathSegments.isEmpty
        ? uri.queryParameters['code']?.trim() ?? ''
        : uri.pathSegments.first.trim();
    if (uri.host == 'referral' &&
        RegExp(r'^[A-Za-z0-9]{3,24}$').hasMatch(code)) {
      if (_user != null) return;
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString('ukb_pending_referral_code', code);
      } on MissingPluginException {
        debugPrint('Pending referral could not be saved in this runtime.');
      } on PlatformException catch (error) {
        debugPrint('Could not save the pending referral: $error');
      }
      if (!mounted) return;
      setState(() {
        _pendingReferralCode = code.toUpperCase();
        _previousTabIndex = _tabIndex;
        _tabIndex = _accountTabIndex;
        _accountFormInitiallyRegistering = true;
        _showRegistrationAd = false;
      });
      return;
    }
    if (uri.host == 'network' &&
        RegExp(r'^[A-Za-z0-9_-]{1,50}$').hasMatch(code)) {
      _pendingNetworkCode = code.toUpperCase();
      if (_startupReady) {
        unawaited(_refreshNetworks());
      } else {
        _openPendingNetwork();
      }
    }
  }

  void _openPendingNetwork() {
    final code = _pendingNetworkCode;
    if (code == null || !_startupReady || !_networksLoaded || !mounted) {
      return;
    }
    CommunityNetwork? network;
    for (final item in _networks) {
      if (item.code == code) {
        network = item;
        break;
      }
    }
    if (network == null) {
      _pendingNetworkCode = null;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ce réseau est introuvable.')),
      );
      return;
    }
    _pendingNetworkCode = null;
    final foundNetwork = network;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNetwork(foundNetwork);
    });
  }

  Future<void> _runStartupCheck() async {
    if (_startupCheckInProgress || _startupReady) return;
    _startupAnimationController.forward(from: 0);
    setState(() {
      _startupCheckInProgress = true;
      _startupError = null;
    });
    final minimumDuration = Future<void>.delayed(const Duration(seconds: 5));
    String? errorMessage;
    String? savedReferralCode;
    try {
      await widget.api.checkServerAvailable();
    } on ApiException catch (error) {
      errorMessage = error.message;
    } on Exception catch (error) {
      debugPrint('Startup API check failed: $error');
      errorMessage =
          'Impossible de vérifier le serveur. Vérifiez votre connexion.';
    }
    await minimumDuration;
    if (!mounted) return;
    if (errorMessage == null) {
      final restoredUser = await _restoreUserSession();
      var hasAuthenticatedBefore = false;
      var shouldLockWithPasscode = false;
      try {
        final preferences = await SharedPreferences.getInstance();
        savedReferralCode = preferences.getString('ukb_pending_referral_code');
        hasAuthenticatedBefore =
            preferences.getBool(_hasAuthenticatedKey) ?? false;
        if (restoredUser != null) {
          final savedCode = await _secureStorage.read(
            key: _appPasscodeKeyFor(restoredUser.id),
          );
          final passcodeEnabled = await _secureStorage.read(
            key: _appPasscodeEnabledKeyFor(restoredUser.id),
          );
          shouldLockWithPasscode =
              savedCode?.isNotEmpty == true && passcodeEnabled == 'true';
        }
      } on MissingPluginException {
        debugPrint('Authentication state is unavailable in this runtime.');
      } on PlatformException catch (error) {
        debugPrint('Could not restore app authentication settings: $error');
      }
      if (!mounted) return;
      setState(() {
        _startupReady = true;
        _startupCheckInProgress = false;
        _user = restoredUser;
        _mustAuthenticate = restoredUser == null && hasAuthenticatedBefore;
        _appLocked = restoredUser != null && shouldLockWithPasscode;
        if (restoredUser == null &&
            savedReferralCode != null &&
            RegExp(r'^[A-Za-z0-9]{3,24}$').hasMatch(savedReferralCode)) {
          _pendingReferralCode = savedReferralCode.toUpperCase();
          _tabIndex = _accountTabIndex;
          _accountFormInitiallyRegistering = true;
        }
      });
      _startAppDataLoading();
      if (restoredUser != null) unawaited(_refreshNotifications());
    } else {
      setState(() {
        _startupCheckInProgress = false;
        _startupError = errorMessage;
      });
    }
  }

  Future<UserSession?> _restoreUserSession() async {
    final storedValue = await _readStoredSession();
    if (storedValue == null) return null;

    final UserSession storedSession;
    try {
      final decoded = jsonDecode(storedValue);
      if (decoded is! Map) throw const FormatException();
      final sessionData = Map<String, dynamic>.from(decoded);
      final token = sessionData['session_token'];
      if (token is! String || token.isEmpty) throw const FormatException();
      storedSession = UserSession.fromJson(sessionData, token);
    } on FormatException {
      debugPrint('Discarding an invalid locally stored user session.');
      await _deleteStoredSession();
      return null;
    }

    try {
      return await widget.api.restoreSession(storedSession);
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
        await _deleteStoredSession();
        return null;
      }
      debugPrint('Could not refresh the stored user session: $error');
      return storedSession;
    }
  }

  Future<String?> _readStoredSession() async {
    try {
      return await _secureStorage.read(key: _userSessionStorageKey);
    } on PlatformException catch (error) {
      debugPrint('Could not read the stored user session: $error');
    } on MissingPluginException catch (error) {
      debugPrint('Secure session storage is unavailable: $error');
    }
    return null;
  }

  Future<bool> _deleteStoredSession() async {
    try {
      await _secureStorage.delete(key: _userSessionStorageKey);
      return true;
    } on PlatformException catch (error) {
      debugPrint('Could not delete the stored user session: $error');
    } on MissingPluginException catch (error) {
      debugPrint('Secure session storage is unavailable: $error');
    }
    return false;
  }

  Future<void> _storeUserSession(UserSession user) async {
    try {
      await _secureStorage.write(
        key: _userSessionStorageKey,
        value: jsonEncode(user.toJson()),
      );
    } on PlatformException catch (error) {
      debugPrint('Could not save the user session: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Impossible de conserver la session sur cet appareil.',
            ),
          ),
        );
      }
    } on MissingPluginException catch (error) {
      debugPrint('Secure session storage is unavailable: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Le stockage sécurisé est indisponible.'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationTimer?.cancel();
    unawaited(_appLinkSubscription?.cancel());
    _startupAnimationController.dispose();
    super.dispose();
  }

  Widget _startupScreen() {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RotationTransition(
                  turns: _startupAnimationController,
                  child: const _CircularBrandLogo(
                    key: ValueKey('startup-brand-logo'),
                    size: 140,
                  ),
                ),
                const SizedBox(height: 32),
                AnimatedBuilder(
                  animation: _startupAnimationController,
                  builder: (context, _) {
                    final activeDot = (_startupAnimationController.value * 5)
                        .floor()
                        .clamp(0, 4);
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var index = 0; index < 5; index++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 9,
                            height: 9,
                            margin: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(
                              color: index == activeDot
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).colorScheme.primary
                                        .withValues(alpha: .25),
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 20),
                Text(
                  _startupError == null
                      ? 'Connexion au serveur…'
                      : 'Connexion à l’API impossible',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (_startupError case final error?) ...[
                  const SizedBox(height: 8),
                  Text(error, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _startupCheckInProgress
                        ? null
                        : () => unawaited(_runStartupCheck()),
                    child: Text(
                      _startupCheckInProgress ? 'Connexion…' : 'Réessayer',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _startAppDataLoading() {
    unawaited(_refreshCoupons());
    unawaited(_refreshFreeCoupons());
    unawaited(_refreshNetworks());
    if (_user != null) unawaited(_refreshReferralInfo());
    _notificationTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_refreshNotifications()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _wasBackgrounded = true;
    }
    if (state == AppLifecycleState.resumed && _user != null) {
      unawaited(_refreshNotifications());
    }
    if (state == AppLifecycleState.resumed) {
      final wasBackgrounded = _wasBackgrounded;
      _wasBackgrounded = false;
      if (wasBackgrounded) unawaited(_lockAfterBackground());
    }
  }

  Future<void> _lockAfterBackground() async {
    final user = _user;
    if (!mounted || user == null) return;
    try {
      final savedCode = await _secureStorage.read(
        key: _appPasscodeKeyFor(user.id),
      );
      final enabled = await _secureStorage.read(
        key: _appPasscodeEnabledKeyFor(user.id),
      );
      if (!mounted || savedCode?.isNotEmpty != true || enabled != 'true') {
        return;
      }
      setState(() => _appLocked = true);
    } on PlatformException catch (error) {
      debugPrint('Could not check the app PIN after backgrounding: $error');
      if (mounted) _showSecureStorageError();
    } on MissingPluginException catch (error) {
      debugPrint('Secure storage is unavailable for the app PIN: $error');
      if (mounted) _showSecureStorageError();
    }
  }

  Future<bool> _verifyAppPasscode(String enteredCode) async {
    final user = _user;
    if (user == null) return false;
    try {
      final savedCode = await _secureStorage.read(
        key: _appPasscodeKeyFor(user.id),
      );
      final enabled = await _secureStorage.read(
        key: _appPasscodeEnabledKeyFor(user.id),
      );
      if (!mounted || enabled != 'true' || savedCode != enteredCode) {
        return false;
      }
      setState(() => _appLocked = false);
      return true;
    } on PlatformException catch (error) {
      debugPrint('Could not verify the app PIN: $error');
      return false;
    } on MissingPluginException catch (error) {
      debugPrint('Secure storage is unavailable for the app PIN: $error');
      return false;
    }
  }

  Future<void> _requireLoginInsteadOfPasscode() async {
    final userId = _user?.id;
    try {
      if (!await _deleteStoredSession()) {
        _showSecureStorageError();
        return;
      }
      if (userId != null) {
        await _secureStorage.delete(key: _appPasscodeKeyFor(userId));
        await _secureStorage.delete(key: _appPasscodeEnabledKeyFor(userId));
      }
      if (!mounted) return;
      setState(() {
        _appLocked = false;
        _mustAuthenticate = true;
        _user = null;
        _tabIndex = 0;
      });
    } on PlatformException catch (error) {
      debugPrint('Could not clear the forgotten app PIN: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de réinitialiser le PIN.')),
        );
      }
    } on MissingPluginException catch (error) {
      debugPrint('Secure storage is unavailable for the app PIN: $error');
    }
  }

  Future<void> _refreshFreeCoupons() async {
    try {
      final coupons = await widget.api.getFreeCoupons();
      if (mounted) setState(() => _freeCoupons = coupons);
    } on ApiException {
      // Keep the existing list visible if the free-coupon refresh fails.
    }
  }

  Future<void> _refreshNetworks() async {
    try {
      final networks = await widget.api.getNetworks(user: _user);
      if (mounted) {
        setState(() {
          _networks = networks;
          _networksLoaded = true;
        });
      }
      _openPendingNetwork();
    } on ApiException catch (error) {
      if (_pendingNetworkCode != null && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
      // Keep the existing list visible if the network refresh fails.
    }
  }

  Future<void> _refreshReferralInfo() async {
    final user = _user;
    if (user == null) return;
    try {
      final info = await widget.api.getReferralInfo(user: user);
      if (mounted) setState(() => _referralInfo = info);
    } on ApiException catch (error) {
      debugPrint('Could not load referral information: ${error.message}');
    }
  }

  Future<void> _refreshNotifications() async {
    final user = _user;
    if (user == null || !user.notificationsEnabled) {
      if (mounted && _unreadNotifications != 0) {
        setState(() => _unreadNotifications = 0);
      }
      return;
    }
    if (_refreshingNotifications) return;
    _refreshingNotifications = true;
    try {
      final result = await widget.api.getNotifications(user: user);
      if (mounted && _user?.id == user.id && _user?.token == user.token) {
        setState(() => _unreadNotifications = result.unreadCount);
      }
    } on ApiException catch (error) {
      debugPrint('Could not refresh notification count: $error');
    } finally {
      _refreshingNotifications = false;
    }
  }

  Future<void> _refreshCoupons() async {
    setState(() {
      _loadingCoupons = true;
      _loadError = null;
    });
    try {
      final coupons = await widget.api.getCoupons();
      if (!mounted) return;
      setState(() {
        _coupons = coupons;
        _loadingCoupons = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.message;
        _loadingCoupons = false;
      });
    }
  }

  void _onAuthenticated(UserSession user) {
    setState(() {
      if (_user?.id != user.id) _referralInfo = null;
      _user = user;
      _pendingReferralCode = null;
      _mustAuthenticate = false;
      _appLocked = false;
      _accountFormInitiallyRegistering = false;
      _discoverSection = _DiscoverSection.dashboard;
      _tabIndex = 0;
      _showServicesPromotion = user.isNewlyRegistered;
    });
    unawaited(_clearPendingReferralCode());
    unawaited(_persistAuthenticatedUser(user));
    unawaited(_refreshNetworks());
    unawaited(_refreshNotifications());
    unawaited(_refreshReferralInfo());
  }

  Future<void> _clearPendingReferralCode() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove('ukb_pending_referral_code');
    } on MissingPluginException catch (error) {
      debugPrint('Pending referral storage is unavailable: $error');
    } on PlatformException catch (error) {
      debugPrint('Could not clear the pending referral: $error');
    }
  }

  void _onProfileUpdated(UserSession user) {
    setState(() => _user = user);
    unawaited(_storeUserSession(user));
  }

  Future<void> _onAccountDeleted() async {
    final userId = _user?.id;
    final sessionRemoved = await _deleteStoredSession();
    var passcodeRemoved = true;
    if (userId != null) {
      try {
        await _secureStorage.delete(key: _appPasscodeKeyFor(userId));
        await _secureStorage.delete(key: _appPasscodeEnabledKeyFor(userId));
      } on PlatformException catch (error) {
        debugPrint('Could not remove app PIN after account deletion: $error');
        passcodeRemoved = false;
      } on MissingPluginException catch (error) {
        debugPrint('Secure storage unavailable after account deletion: $error');
        passcodeRemoved = false;
      }
    }

    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(_hasAuthenticatedKey);
    } on MissingPluginException {
      debugPrint('Authentication state could not be cleared in this runtime.');
    } on PlatformException catch (error) {
      debugPrint('Could not clear the authentication state: $error');
    }

    if (!mounted) return;
    setState(() {
      _user = null;
      _mustAuthenticate = false;
      _appLocked = false;
      _unreadNotifications = 0;
      _referralInfo = null;
      _discoverSection = _DiscoverSection.dashboard;
      _accountFormInitiallyRegistering = false;
      _tabIndex = 0;
      _previousTabIndex = 0;
    });
    if (!sessionRemoved || !passcodeRemoved) _showSecureStorageError();
  }

  void _showSecureStorageError() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Impossible de modifier la session sécurisée sur cet appareil.',
        ),
      ),
    );
  }

  Future<void> _persistAuthenticatedUser(UserSession user) async {
    await _storeUserSession(user);
    await _saveAuthenticatedState();
  }

  Future<void> _saveAuthenticatedState() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_hasAuthenticatedKey, true);
    } on MissingPluginException {
      debugPrint('Authentication state could not be saved in this runtime.');
    } on PlatformException catch (error) {
      debugPrint('Could not save the authentication state: $error');
    }
  }

  void _openAccount({bool startWithRegistration = false}) {
    if (startWithRegistration) {
      _startRegistration();
      return;
    }
    if (_tabIndex != _accountTabIndex) _previousTabIndex = _tabIndex;
    setState(() {
      _accountFormInitiallyRegistering = false;
      _tabIndex = _accountTabIndex;
    });
  }

  void _startRegistration() {
    if (_pendingReferralCode != null) {
      setState(() {
        _showRegistrationAd = false;
        _accountFormInitiallyRegistering = true;
        _tabIndex = _accountTabIndex;
      });
      return;
    }
    if (_tabIndex != _accountTabIndex) _previousTabIndex = _tabIndex;
    setState(() {
      _accountFormInitiallyRegistering = false;
      _showRegistrationAd = true;
    });
  }

  void _continueToRegistration() {
    setState(() {
      _showRegistrationAd = false;
      _accountFormInitiallyRegistering = true;
      _tabIndex = _accountTabIndex;
    });
  }

  void _cancelRegistrationAd() {
    setState(() {
      _showRegistrationAd = false;
      _accountFormInitiallyRegistering = false;
    });
  }

  void _closeAccount() {
    setState(() {
      _accountFormInitiallyRegistering = false;
      _tabIndex = _previousTabIndex;
    });
  }

  Future<void> _logout() async {
    final user = _user;
    if (user == null) return;

    String? errorMessage;
    try {
      await widget.api.logout(user);
    } on ApiException catch (error) {
      errorMessage = error.message;
    }

    if (!await _deleteStoredSession()) {
      if (mounted) _showSecureStorageError();
      return;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(_hasAuthenticatedKey);
    } on MissingPluginException {
      debugPrint('Authentication state could not be cleared in this runtime.');
    } on PlatformException catch (error) {
      debugPrint('Could not clear the authentication state: $error');
    }
    if (!mounted) return;
    setState(() {
      _user = null;
      _mustAuthenticate = false;
      _appLocked = false;
      _unreadNotifications = 0;
      _referralInfo = null;
      _discoverSection = _DiscoverSection.dashboard;
      _tabIndex = 0;
      _previousTabIndex = 0;
    });
    if (errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Déconnecté localement : $errorMessage')),
      );
    }
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer la déconnexion'),
        content: const Text('Es-tu sûr de vouloir te déconnecter ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _logout();
  }

  void _showCoupon(Coupon coupon, {bool purchased = false}) {
    if (_user == null) {
      _showRegistrationRequired();
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CouponDetailsSheet(
        coupon: coupon,
        api: widget.api,
        user: _user!,
        purchased: purchased,
        onPurchase: () {
          Navigator.pop(context);
          _showPaymentMethods(coupon);
        },
      ),
    );
  }

  void _showRegistrationRequired() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Inscription nécessaire'),
        content: const Text(
          'Crée un compte ou connecte-toi pour voir les détails, le code et la capture des coupons.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Plus tard'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _openAccount();
            },
            child: const Text('S’inscrire'),
          ),
        ],
      ),
    );
  }

  void _showPaymentMethods(Coupon coupon) {
    final methods = paymentMethodsForPhone(_user?.phone ?? '');
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Modes de paiement • ${coupon.price}',
                style: const TextStyle(
                  color: _ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Choisis ton mode de transfert. Le montant sera envoyé directement '
                'au numéro de téléphone enregistré par l’auteur du coupon.',
                style: TextStyle(color: _muted),
              ),
              const SizedBox(height: 12),
              for (final method in methods) ...[
                Builder(
                  builder: (context) {
                    final provider = switch (method.$1) {
                      'TMoney' => 'tmoney_tg',
                      'Flooz' => 'moov_tg',
                      _ => null,
                    };
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        method.$2,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      title: Text(method.$1),
                      trailing: Text(
                        provider == null ? 'Bientôt' : 'Payer',
                        style: TextStyle(
                          color: provider == null
                              ? _muted
                              : Theme.of(context).colorScheme.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onTap: provider == null
                          ? null
                          : () {
                              Navigator.pop(context);
                              unawaited(
                                _openCouponPaymentPage(
                                  coupon,
                                  provider,
                                  method.$1,
                                ),
                              );
                            },
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCouponPaymentPage(
    Coupon coupon,
    String provider,
    String providerLabel,
  ) async {
    final user = _user;
    if (user == null) return;
    final purchased = await Navigator.of(context).push<Coupon>(
      MaterialPageRoute<Coupon>(
        builder: (_) => _CouponPaymentPage(
          api: widget.api,
          user: user,
          coupon: coupon,
          provider: provider,
          providerLabel: providerLabel,
        ),
      ),
    );
    if (purchased != null && mounted) {
      _showCoupon(purchased, purchased: true);
    }
  }

  void _openNotifications() {
    Navigator.of(context)
        .push<void>(
          MaterialPageRoute<void>(
            builder: (_) => NotificationsPage(
              api: widget.api,
              user: _user,
              onChanged: _refreshNotifications,
              onOpenCoupon: _showCoupon,
            ),
          ),
        )
        .then((_) => _refreshNotifications());
  }

  void _openSearch() {
    final coupons = <String, Coupon>{
      for (final coupon in [..._coupons, ..._freeCoupons]) coupon.id: coupon,
    }.values.toList();
    unawaited(
      showSearch<void>(
        context: context,
        delegate: _AppSearchDelegate(
          coupons: coupons,
          networks: _networks,
          onCouponTap: _showCoupon,
          onNetworkTap: _openNetwork,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_startupReady) return _startupScreen();
    if (_appLocked) {
      return _AppLockPage(
        onSubmit: _verifyAppPasscode,
        onForgotCode: _requireLoginInsteadOfPasscode,
      );
    }
    if (_showRegistrationAd) {
      return _RegistrationVideoAdPage(
        onCancel: _cancelRegistrationAd,
        onContinue: _continueToRegistration,
      );
    }
    if (_mustAuthenticate && _user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Connexion requise')),
        body: SafeArea(
          child: AccountForm(
            api: widget.api,
            onAuthenticated: _onAuthenticated,
            initiallyRegistering: _accountFormInitiallyRegistering,
            referralCode: _pendingReferralCode,
            onRegistrationRequested: _startRegistration,
          ),
        ),
      );
    }
    final pages = [
      _user == null ? _guestWelcomePage() : _homePage(),
      _historyPage(),
      _publishPage(),
      MomentsPage(api: widget.api, user: _user, onLogin: _openAccount),
      _networksPage(),
      _accountPage(),
    ];
    final showGuestLanding = _user == null && _tabIndex == 0;
    final showGuestBranding =
        _user == null && _tabIndex != _accountTabIndex && !showGuestLanding;

    return Stack(
      children: [
        Scaffold(
          appBar: showGuestLanding
              ? null
              : AppBar(
                  automaticallyImplyLeading: false,
                  centerTitle: showGuestBranding,
                  leading: IconButton(
                    tooltip: _tabIndex == _accountTabIndex
                        ? 'Retour'
                        : 'Mon compte',
                    onPressed: _tabIndex == _accountTabIndex
                        ? _closeAccount
                        : _openAccount,
                    icon: _tabIndex == _accountTabIndex
                        ? const Icon(Icons.arrow_back_rounded)
                        : _user == null
                        ? const Icon(Icons.account_circle_outlined, size: 29)
                        : _UserAvatar(user: _user!, radius: 15),
                  ),
                  title: showGuestBranding
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _CircularBrandLogo(
                              key: ValueKey('header-brand-logo'),
                              size: 30,
                            ),
                            const SizedBox(height: 1),
                            const Text(
                              'Ukb_Service',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          _tabIndex == _accountTabIndex
                              ? 'Mon compte'
                              : _user!.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                  actions: [
                    IconButton(
                      tooltip: 'Rechercher',
                      onPressed: _openSearch,
                      icon: const Icon(Icons.search_rounded),
                    ),
                    IconButton(
                      tooltip: 'Notifications',
                      onPressed: _openNotifications,
                      icon: Badge(
                        isLabelVisible: _unreadNotifications > 0,
                        label: Text(
                          _unreadNotifications > 99
                              ? '99+'
                              : '$_unreadNotifications',
                        ),
                        child: const Icon(Icons.notifications_none_rounded),
                      ),
                    ),
                  ],
                ),
          body: SafeArea(child: pages[_tabIndex]),
          bottomNavigationBar: _tabIndex == _accountTabIndex
              ? null
              : NavigationBar(
                  selectedIndex: _tabIndex,
                  onDestinationSelected: (index) {
                    setState(() {
                      _previousTabIndex = index;
                      _tabIndex = index;
                      _showNetworksPromotion = index == _networksTabIndex;
                    });
                  },
                  backgroundColor: _appBarBlue,
                  indicatorColor: _navigationIndicatorBlue,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.grid_view_rounded),
                      label: 'Découvrir',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.history_rounded),
                      label: 'Historique',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.add_circle_outline_rounded),
                      label: 'Publier',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.photo_library_outlined),
                      label: 'Moments',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.groups_rounded),
                      label: 'Réseaux',
                    ),
                  ],
                ),
        ),
        if (_showServicesPromotion) ...[
          const ModalBarrier(
            key: ValueKey('services-promotion-barrier'),
            dismissible: false,
            color: Colors.black54,
          ),
          Align(
            alignment: Alignment.center,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: _ImagePromotionCard(
                  assetPath: 'assets/services_promotion.jpeg',
                  cardKey: const ValueKey('services-promotion-card'),
                  imageKey: const ValueKey('services-promotion-image'),
                  semanticLabel:
                      'Publicité Ukb_Service pour publier des coupons',
                  onDismiss: () {
                    setState(() => _showServicesPromotion = false);
                  },
                ),
              ),
            ),
          ),
        ],
        if (_showNetworksPromotion) ...[
          const ModalBarrier(
            key: ValueKey('network-promotion-barrier'),
            dismissible: false,
            color: Colors.black54,
          ),
          Align(
            alignment: Alignment.center,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: _ImagePromotionCard(
                  assetPath: 'assets/network_promotion.jpeg',
                  cardKey: const ValueKey('network-promotion-card'),
                  imageKey: const ValueKey('network-promotion-image'),
                  semanticLabel: 'Publicité Ukb_Service pour les réseaux',
                  onDismiss: () {
                    setState(() => _showNetworksPromotion = false);
                  },
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _homePage() {
    return switch (_discoverSection) {
      _DiscoverSection.dashboard => _discoverDashboard(),
      _DiscoverSection.coupons => _publishedCouponsPage(),
      _DiscoverSection.sportsPredictions => _sportsPredictionsPage(),
      _DiscoverSection.games => _emptyDiscoverCategoryPage(
        title: 'Jeux & Activités',
        subtitle: 'Les jeux et activités proposés par l’application.',
        message: 'Aucun jeu ni activité disponible pour le moment.',
        icon: Icons.sports_esports_rounded,
      ),
      _DiscoverSection.rewards => _emptyDiscoverCategoryPage(
        title: 'Récompenses',
        subtitle: 'Tes récompenses apparaîtront ici.',
        message: 'Aucune récompense disponible pour le moment.',
        icon: Icons.card_giftcard_rounded,
      ),
      _DiscoverSection.referrals => _referralPage(),
    };
  }

  Widget _sportsPredictionsPage() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => _discoverSection = _DiscoverSection.dashboard),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Découvrir'),
              style: TextButton.styleFrom(alignment: Alignment.centerLeft),
            ),
          ),
        ),
        Expanded(
          child: SportsPredictionsPage(
            api: widget.api,
            user: _user,
            onLogin: _openAccount,
            onPublished: () {
              setState(() => _discoverSection = _DiscoverSection.coupons);
              unawaited(_refreshCoupons());
              unawaited(_refreshFreeCoupons());
            },
          ),
        ),
      ],
    );
  }

  Widget _referralPage() {
    final user = _user;
    if (user == null) {
      return _LoginPrompt(
        onLogin: () => setState(() => _tabIndex = _accountTabIndex),
      );
    }
    return _ReferralPage(
      api: widget.api,
      user: user,
      initialInfo: _referralInfo,
      onLoaded: (info) {
        if (mounted) setState(() => _referralInfo = info);
      },
    );
  }

  Widget _discoverDashboard() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const _SectionHeading(
          title: 'Découvrir',
          subtitle: 'Choisis ce que tu souhaites consulter.',
        ),
        const SizedBox(height: 18),
        GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 0.96,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _DiscoverTile(
              title: 'Mes coupons',
              subtitle: 'Tous les coupons publiés',
              icon: Icons.confirmation_number_rounded,
              colors: const [Color(0xFF1687E8), Color(0xFF0756B5)],
              onTap: () =>
                  setState(() => _discoverSection = _DiscoverSection.coupons),
            ),
            _DiscoverTile(
              title: 'Jeux & Activités',
              icon: Icons.sports_esports_rounded,
              colors: const [Color(0xFFFFB52E), Color(0xFFE97812)],
              onTap: () =>
                  setState(() => _discoverSection = _DiscoverSection.games),
            ),
            _DiscoverTile(
              title: 'Nos pronostics',
              icon: Icons.query_stats_rounded,
              colors: const [Color(0xFF31B653), Color(0xFF13883B)],
              onTap: () => setState(
                () => _discoverSection = _DiscoverSection.sportsPredictions,
              ),
            ),
            _DiscoverTile(
              title: 'Mon Réseau',
              subtitle: 'Mes communautés',
              icon: Icons.groups_rounded,
              colors: const [Color(0xFF31B653), Color(0xFF13883B)],
              onTap: () => setState(() {
                _previousTabIndex = _networksTabIndex;
                _tabIndex = _networksTabIndex;
              }),
            ),
            _DiscoverTile(
              title: 'Récompenses',
              subtitle: 'Tes avantages',
              icon: Icons.card_giftcard_rounded,
              colors: const [Color(0xFFAC55D8), Color(0xFF7135B5)],
              onTap: () =>
                  setState(() => _discoverSection = _DiscoverSection.rewards),
            ),
            _DiscoverTile(
              title: 'Parrainage',
              subtitle:
                  '${_referralInfo?.invitedCount ?? 0} parrainé(s) inscrit(s)',
              icon: Icons.people_alt_rounded,
              colors: const [Color(0xFF16A6A1), Color(0xFF08736F)],
              onTap: () =>
                  setState(() => _discoverSection = _DiscoverSection.referrals),
            ),
          ],
        ),
      ],
    );
  }

  Widget _publishedCouponsPage() {
    final visibleCoupons = _coupons;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
              child: Image.asset(
                'assets/discover_background.jpeg',
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ColoredBox(
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color.fromRGBO(0, 0, 0, 0.62)
                : const Color.fromRGBO(255, 255, 255, 0.78),
          ),
        ),
        RefreshIndicator(
          onRefresh: _refreshCoupons,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              TextButton.icon(
                onPressed: () => setState(
                  () => _discoverSection = _DiscoverSection.dashboard,
                ),
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Découvrir'),
                style: TextButton.styleFrom(alignment: Alignment.centerLeft),
              ),
              const SizedBox(height: 8),
              const _SectionHeading(
                title: 'Mes coupons',
                subtitle: 'Tous les coupons publiés par la communauté',
              ),
              const SizedBox(height: 14),
              if (_loadingCoupons && visibleCoupons.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 52),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_loadError != null && visibleCoupons.isEmpty)
                _ErrorPanel(message: _loadError!, onRetry: _refreshCoupons)
              else if (visibleCoupons.isEmpty)
                const _EmptyPanel(
                  title: 'Pas encore de coupon',
                  message:
                      'Revenez bientôt ou publiez votre première sélection.',
                  icon: Icons.confirmation_number_outlined,
                  backgroundColor: _emptyCouponPanelBackground,
                )
              else
                ...visibleCoupons.map(
                  (coupon) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: CouponCard(
                      coupon: coupon,
                      onTap: () => _showCoupon(coupon),
                      guestPreview: _user == null,
                      onDelete: _user?.id == coupon.authorUserId
                          ? () => unawaited(_deleteCoupon(coupon))
                          : null,
                    ),
                  ),
                ),
              if (_loadError != null && visibleCoupons.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 12),
                  child: Text(
                    'Actualisation impossible : $_loadError',
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              const SizedBox(height: 4),
              const _ResponsiblePlayNote(),
              if (_user == null) ...[
                const SizedBox(height: 24),
                const _SocialLinksFooter(),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _emptyDiscoverCategoryPage({
    required String title,
    required String subtitle,
    required String message,
    required IconData icon,
  }) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        TextButton.icon(
          onPressed: () =>
              setState(() => _discoverSection = _DiscoverSection.dashboard),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Découvrir'),
          style: TextButton.styleFrom(alignment: Alignment.centerLeft),
        ),
        const SizedBox(height: 8),
        _SectionHeading(title: title, subtitle: subtitle),
        const SizedBox(height: 18),
        _EmptyPanel(
          title: 'Bientôt disponible',
          message: message,
          icon: icon,
          backgroundColor: _emptyCouponPanelBackground,
        ),
      ],
    );
  }

  Widget _guestWelcomePage() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 32,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _CircularBrandLogo(
                        key: ValueKey('landing-brand-logo'),
                        size: 184,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Ukb_Service',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              color: _ink,
                              fontWeight: FontWeight.w900,
                            ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Crée ton compte ou connecte-toi pour rejoindre la communauté.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: _muted,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 30),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () =>
                              _openAccount(startWithRegistration: true),
                          icon: const Icon(Icons.person_add_alt_1_rounded),
                          label: const Text('Créer mon compte'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _openAccount,
                          icon: const Icon(Icons.login_rounded),
                          label: const Text('Se connecter'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _historyPage() {
    final user = _user;
    if (user == null) {
      return _LoginPrompt(
        onLogin: () => setState(() => _tabIndex = _accountTabIndex),
      );
    }
    return UserHistoryPage(api: widget.api, user: user);
  }

  Widget _networksPage() {
    return RefreshIndicator(
      onRefresh: _refreshNetworks,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          Row(
            children: [
              const Expanded(
                child: _SectionHeading(
                  title: 'Mes réseaux',
                  subtitle: 'Crée ou rejoins une communauté',
                ),
              ),
              IconButton.filled(
                onPressed: _user == null
                    ? () => setState(() => _tabIndex = _accountTabIndex)
                    : () => _showCreateNetwork(),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_networks.isEmpty)
            const _EmptyPanel(
              title: 'Aucun réseau',
              message: 'Crée le premier réseau de tipsters.',
              icon: Icons.groups_rounded,
            )
          else
            ..._networks.map(
              (network) => _NetworkCard(
                network: network,
                onOpen: () => _openNetwork(network),
                onJoin: _user == null
                    ? null
                    : () => unawaited(_joinNetwork(network)),
                onFollow: _user == null || network.isOwner
                    ? null
                    : () => unawaited(_toggleFollowNetwork(network)),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _joinNetwork(CommunityNetwork network) async {
    try {
      await widget.api.joinNetwork(user: _user!, code: network.code);
      await _refreshNetworks();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vous avez rejoint le réseau.')),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _toggleFollowNetwork(CommunityNetwork network) async {
    final user = _user;
    if (user == null || network.isOwner) return;
    try {
      final result = network.isFollowing
          ? await widget.api.unfollowNetwork(user: user, code: network.code)
          : await widget.api.followNetwork(user: user, code: network.code);
      await _refreshNetworks();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.isFollowing
                ? 'Vous suivez maintenant ce réseau.'
                : 'Vous ne suivez plus ce réseau.',
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  void _openNetwork(CommunityNetwork network) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _NetworkDetailPage(
          api: widget.api,
          user: _user,
          network: network,
          onMembershipChanged: _refreshNetworks,
          onCouponTap: _showCoupon,
          onCouponDeleted: _deleteCoupon,
        ),
      ),
    );
  }

  Future<void> _deleteCoupon(Coupon coupon) async {
    final user = _user;
    final couponId = int.tryParse(coupon.id);
    if (user == null || couponId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer le coupon ?'),
        content: Text('« ${coupon.title} » sera supprimé définitivement.'),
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
      await widget.api.deleteCoupon(user: user, couponId: couponId);
      await Future.wait([
        _refreshCoupons(),
        _refreshFreeCoupons(),
        _refreshNetworks(),
      ]);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Coupon supprimé.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  void _showCreateNetwork() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _CreateNetworkSheet(
        api: widget.api,
        user: _user!,
        onCreated: () {
          Navigator.pop(context);
          unawaited(_refreshNetworks());
        },
      ),
    );
  }

  Widget _publishPage() {
    if (_user == null) {
      return _LoginPrompt(
        onLogin: () => setState(() => _tabIndex = _accountTabIndex),
      );
    }
    return CouponPublishForm(
      api: widget.api,
      user: _user!,
      onPublished: () {
        setState(() => _tabIndex = 0);
        unawaited(_refreshCoupons());
        unawaited(_refreshFreeCoupons());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Votre coupon a été publié.')),
        );
      },
    );
  }

  Widget _accountPage() {
    if (_user != null) {
      return _AccountSummary(
        api: widget.api,
        user: _user!,
        networks: _networks,
        onLogout: () => unawaited(_confirmLogout()),
        onUpdated: _onProfileUpdated,
        onDeleted: _onAccountDeleted,
        palette: widget.palette,
        background: widget.background,
        darkMode: widget.darkMode,
        onAppearanceChanged: widget.onAppearanceChanged,
      );
    }
    return AccountForm(
      api: widget.api,
      onAuthenticated: _onAuthenticated,
      initiallyRegistering: _accountFormInitiallyRegistering,
      referralCode: _pendingReferralCode,
      onRegistrationRequested: _startRegistration,
    );
  }
}

class _AppSearchDelegate extends SearchDelegate<void> {
  _AppSearchDelegate({
    required this.coupons,
    required this.networks,
    required this.onCouponTap,
    required this.onNetworkTap,
  });

  final List<Coupon> coupons;
  final List<CommunityNetwork> networks;
  final ValueChanged<Coupon> onCouponTap;
  final ValueChanged<CommunityNetwork> onNetworkTap;

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(
        tooltip: 'Effacer',
        onPressed: () => query = '',
        icon: const Icon(Icons.clear_rounded),
      ),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    tooltip: 'Retour',
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back_rounded),
  );

  @override
  Widget buildResults(BuildContext context) => _buildMatches(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildMatches(context);

  Widget _buildMatches(BuildContext context) {
    final normalizedQuery = query.trim().toLowerCase();
    if (normalizedQuery.isEmpty) {
      return const Center(child: Text('Recherche un coupon ou un réseau.'));
    }

    final matchingCoupons = coupons.where((coupon) {
      final searchableText = [
        coupon.title,
        coupon.sport,
        coupon.bookmaker,
        coupon.publisherName,
        coupon.matchDetails,
        coupon.description,
      ].join(' ').toLowerCase();
      return searchableText.contains(normalizedQuery);
    }).toList();
    final matchingNetworks = networks.where((network) {
      final searchableText = [
        network.name,
        network.description,
        network.ownerName,
        network.code,
      ].join(' ').toLowerCase();
      return searchableText.contains(normalizedQuery);
    }).toList();

    if (matchingCoupons.isEmpty && matchingNetworks.isEmpty) {
      return const Center(child: Text('Aucun résultat trouvé.'));
    }

    return ListView(
      children: [
        if (matchingCoupons.isNotEmpty) ...[
          const ListTile(
            title: Text(
              'Coupons',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          for (final coupon in matchingCoupons)
            ListTile(
              leading: const Icon(Icons.confirmation_number_outlined),
              title: Text(coupon.title),
              subtitle: Text('${coupon.sport} • ${coupon.publisherName}'),
              onTap: () {
                close(context, null);
                onCouponTap(coupon);
              },
            ),
        ],
        if (matchingNetworks.isNotEmpty) ...[
          const ListTile(
            title: Text(
              'Réseaux',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          for (final network in matchingNetworks)
            ListTile(
              leading: const Icon(Icons.groups_rounded),
              title: Text(network.name),
              subtitle: Text(network.description),
              onTap: () {
                close(context, null);
                onNetworkTap(network);
              },
            ),
        ],
      ],
    );
  }
}

class _ImagePromotionCard extends StatelessWidget {
  const _ImagePromotionCard({
    required this.assetPath,
    required this.cardKey,
    required this.imageKey,
    required this.semanticLabel,
    required this.onDismiss,
  });

  final String assetPath;
  final Key cardKey;
  final Key imageKey;
  final String semanticLabel;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, progress, child) => Transform.translate(
        offset: Offset(0, 8 * (1 - progress)),
        child: Transform.scale(scale: 0.96 + (0.04 * progress), child: child),
      ),
      child: ConstrainedBox(
        key: cardKey,
        constraints: const BoxConstraints(maxWidth: 280),
        child: AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.8),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.32),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    assetPath,
                    key: imageKey,
                    fit: BoxFit.cover,
                    semanticLabel: semanticLabel,
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: onDismiss,
                        tooltip: 'Fermer la publicité',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SocialLinksFooter extends StatelessWidget {
  const _SocialLinksFooter();

  Future<void> _openLink(BuildContext context, String url) async {
    try {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (opened || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible d’ouvrir ce réseau social.')),
      );
    } on PlatformException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible d’ouvrir le lien : ${error.message}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Retrouve UKB_SERVICE',
            style: TextStyle(
              color: _ink,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _openLink(
                  context,
                  'https://www.tiktok.com/@urbain_71?_r=1&_t=ZS-9BqGR3HPbJo',
                ),
                icon: const Icon(Icons.music_note_rounded),
                label: const Text('TikTok'),
              ),
              OutlinedButton.icon(
                onPressed: () => _openLink(
                  context,
                  'https://www.facebook.com/share/1BRJXZyLxj/',
                ),
                icon: const Icon(Icons.facebook_rounded),
                label: const Text('Facebook'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReferralPage extends StatefulWidget {
  const _ReferralPage({
    required this.api,
    required this.user,
    required this.initialInfo,
    required this.onLoaded,
  });

  final ApiService api;
  final UserSession user;
  final ReferralInfo? initialInfo;
  final ValueChanged<ReferralInfo> onLoaded;

  @override
  State<_ReferralPage> createState() => _ReferralPageState();
}

class _ReferralPageState extends State<_ReferralPage> {
  ReferralInfo? _info;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _info = widget.initialInfo;
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final info = await widget.api.getReferralInfo(user: widget.user);
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
      });
      widget.onLoaded(info);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  Uri _referralLink(ReferralInfo info) =>
      Uri(scheme: 'ukbservice', host: 'referral', pathSegments: [info.code]);

  Future<void> _copyLink(Uri link) async {
    try {
      await Clipboard.setData(ClipboardData(text: link.toString()));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Lien copié.')));
    } on PlatformException catch (error) {
      debugPrint('Could not copy the referral link: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de copier le lien.')),
      );
    }
  }

  Future<void> _shareLink(Uri link) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: 'Rejoins UKB_Service avec mon lien de parrainage : $link',
        ),
      );
    } on PlatformException catch (error) {
      debugPrint('Could not share the referral link: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de partager le lien.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          const _SectionHeading(
            title: 'Parrainage',
            subtitle: 'Partage ton lien et retrouve les inscrits ici.',
          ),
          const SizedBox(height: 18),
          if (info != null) ...[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: _panelSurface(context),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${info.invitedCount} parrainé(s) inscrit(s)',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SelectableText(
                    _referralLink(info).toString(),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _copyLink(_referralLink(info)),
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('Copier'),
                      ),
                      FilledButton.icon(
                        onPressed: () => _shareLink(_referralLink(info)),
                        icon: const Icon(Icons.share_rounded),
                        label: const Text('Partager'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Mes filleuls inscrits',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (info.invitees.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.people_outline_rounded,
                        size: 38,
                        color: _muted,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Aucun filleul inscrit',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Les personnes qui créent leur compte avec ton lien apparaîtront ici.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _muted),
                      ),
                    ],
                  ),
                ),
              )
            else
              ...info.invitees.map(
                (invitee) => Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_outline_rounded),
                    ),
                    title: Text(invitee.name),
                    subtitle: Text('Inscrit le ${invitee.createdAt}'),
                  ),
                ),
              ),
          ],
          if (_loading && info == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_loading && info != null) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

class _DiscoverTile extends StatelessWidget {
  const _DiscoverTile({
    required this.title,
    this.subtitle,
    required this.icon,
    required this.colors,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: colors.last.withValues(alpha: 0.24),
                blurRadius: 14,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(icon, size: 34, color: Colors.white),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

void _showImageViewer(BuildContext context, ImageProvider<Object> image) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(12),
      child: InteractiveViewer(
        minScale: 0.8,
        maxScale: 5,
        child: Image(
          image: image,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.white),
          ),
        ),
      ),
    ),
  );
}

class _CouponPhoto extends StatelessWidget {
  const _CouponPhoto({required this.photoUri, required this.height});

  final String photoUri;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ImageProvider<Object> provider;
    if (photoUri.startsWith('data:')) {
      final match = RegExp(
        r'^data:image/(?:jpeg|png|webp);base64,([A-Za-z0-9+/=]+)$',
      ).firstMatch(photoUri);
      if (match == null) return const SizedBox.shrink();
      try {
        provider = MemoryImage(base64Decode(match.group(1)!));
      } on FormatException {
        return const SizedBox.shrink();
      }
    } else {
      final uri = resolveCouponPhotoUri(photoUri);
      if (uri == null) return const SizedBox.shrink();
      provider = NetworkImage(uri.toString());
    }
    return GestureDetector(
      onTap: () => _showImageViewer(context, provider),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image(
          image: provider,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            height: height,
            color: const Color(0xFFE7F1F8),
            alignment: Alignment.center,
            child: const Icon(Icons.broken_image_outlined, color: _muted),
          ),
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return SizedBox(
              height: height,
              child: const Center(child: CircularProgressIndicator()),
            );
          },
        ),
      ),
    );
  }
}

class _CouponPhotoOrLocked extends StatelessWidget {
  const _CouponPhotoOrLocked({required this.coupon, required this.height});

  final Coupon coupon;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (_isFree(coupon.price) || coupon.isUnlocked) {
      return _CouponPhoto(photoUri: coupon.photoUri, height: height);
    }
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.lock_outline_rounded, color: _muted, size: 28),
          SizedBox(height: 8),
          Text(
            'Capture masquée pour ce coupon payant',
            style: TextStyle(color: _muted),
          ),
        ],
      ),
    );
  }
}

class CouponCard extends StatelessWidget {
  const CouponCard({
    super.key,
    required this.coupon,
    required this.onTap,
    this.guestPreview = false,
    this.onDelete,
  });

  final Coupon coupon;
  final VoidCallback onTap;
  final bool guestPreview;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    if (guestPreview) return _buildGuestPreview(context);
    final locked = !_isFree(coupon.price);
    return Material(
      color: _panelSurface(context),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CouponPhotoOrLocked(coupon: coupon, height: 160),
              if (!_isFree(coupon.price) ||
                  resolveCouponPhotoUri(coupon.photoUri) != null)
                const SizedBox(height: 13),
              Row(
                children: [
                  _SportIcon(sport: coupon.sport),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          coupon.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${coupon.sport}  •  ${coupon.bookmaker}',
                          style: const TextStyle(color: _muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (coupon.isVip) const _Badge(label: 'VIP', premium: true),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 15),
                child: Divider(height: 1, color: Color(0xFFEDF1EE)),
              ),
              Row(
                children: [
                  Expanded(
                    child: _Metric(
                      label: 'COTE TOTALE',
                      value: coupon.odds.toStringAsFixed(2),
                    ),
                  ),
                  Expanded(
                    child: _Metric(
                      label: coupon.isGeneratedSportsCoupon
                          ? 'SÉLECTION UKB'
                          : 'CODE',
                      value: locked
                          ? '••••••••'
                          : coupon.isGeneratedSportsCoupon
                          ? 'À reproduire chez le bookmaker'
                          : _shortCode(coupon.bookingCode),
                      onTap: locked || coupon.isGeneratedSportsCoupon
                          ? null
                          : () => unawaited(
                              _copyCode(
                                context,
                                coupon.bookingCode,
                                'Code du coupon',
                              ),
                            ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'PRIX',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 9,
                          letterSpacing: 0.8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        coupon.price,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Row(
                children: [
                  const Icon(
                    Icons.person_outline_rounded,
                    size: 15,
                    color: _muted,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      coupon.publisherName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6F4EA),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          locked ? 'Voir le coupon' : 'Détails',
                          style: const TextStyle(
                            color: Color(0xFF187A3D),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF187A3D),
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                  if (onDelete != null)
                    IconButton(
                      tooltip: 'Supprimer mon coupon',
                      onPressed: onDelete,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Colors.redAccent,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGuestPreview(BuildContext context) {
    return Material(
      color: _panelSurface(context),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.lock_outline_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      coupon.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${coupon.sport} • ${coupon.bookmaker}',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Inscris-toi pour voir les informations du coupon.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: Theme.of(context).colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SportIcon extends StatelessWidget {
  const _SportIcon({required this.sport});

  final String sport;

  @override
  Widget build(BuildContext context) {
    final icon = sport.toLowerCase().contains('basket')
        ? Icons.sports_basketball_rounded
        : sport.toLowerCase().contains('tennis')
        ? Icons.sports_tennis_rounded
        : Icons.sports_soccer_rounded;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: const Color(0xFFE4F2F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: Theme.of(context).colorScheme.primary, size: 21),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 9,
            letterSpacing: 0.8,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        if (onTap == null)
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          )
        else
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.copy_rounded, size: 13, color: _muted),
              ],
            ),
          ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, this.premium = false});

  final String label;
  final bool premium;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: premium ? const Color(0xFFFFF1D5) : const Color(0xFFE4F2F6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: premium
              ? const Color(0xFF9A6900)
              : Theme.of(context).colorScheme.primary,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _AppLockPage extends StatefulWidget {
  const _AppLockPage({required this.onSubmit, required this.onForgotCode});

  final Future<bool> Function(String code) onSubmit;
  final Future<void> Function() onForgotCode;

  @override
  State<_AppLockPage> createState() => _AppLockPageState();
}

class _AppLockPageState extends State<_AppLockPage> {
  final _codeController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_codeController.text.length != 6 || _busy) {
      setState(() => _error = 'Saisis les six chiffres de ton code PIN.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final valid = await widget.onSubmit(_codeController.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!valid) {
        _error = 'Code PIN incorrect.';
        _codeController.clear();
      }
    });
  }

  Future<void> _forgotCode() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Code PIN oublié ?'),
        content: const Text(
          'Tu devras te reconnecter. Le code PIN enregistré sur cet appareil sera supprimé.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Se reconnecter'),
          ),
        ],
      ),
    );
    if (confirmed == true) await widget.onForgotCode();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 56,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Application verrouillée',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Saisis ton code PIN pour continuer.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _codeController,
                    autofocus: true,
                    enabled: !_busy,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                      labelText: 'Code PIN',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(_busy ? 'Vérification…' : 'Déverrouiller'),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _forgotCode,
                    child: const Text('Code oublié ? Se reconnecter'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CouponPaymentPage extends StatefulWidget {
  const _CouponPaymentPage({
    required this.api,
    required this.user,
    required this.coupon,
    required this.provider,
    required this.providerLabel,
  });

  final ApiService api;
  final UserSession user;
  final Coupon coupon;
  final String provider;
  final String providerLabel;

  @override
  State<_CouponPaymentPage> createState() => _CouponPaymentPageState();
}

class _CouponPaymentPageState extends State<_CouponPaymentPage> {
  late final TextEditingController _phoneController;
  late final TextEditingController _referenceController;
  XFile? _receiptImage;
  String _countryCode = 'TG';
  String _savedReference = '';
  CouponPayment? _payment;
  bool _busy = false;
  bool _buyerConfirmed = false;
  bool _receiptAvailable = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _phoneController = TextEditingController(text: widget.user.phone);
    _referenceController = TextEditingController();
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _referenceController.dispose();
    super.dispose();
  }

  String _normalizePhone() {
    var digits = _phoneController.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (!digits.startsWith('228') && digits.length == 8) {
      digits = '228$digits';
    }
    return digits;
  }

  Future<void> _pickReceiptImage() async {
    if (_busy) return;
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2048,
        imageQuality: 85,
      );
      if (image != null && mounted) {
        setState(() {
          _receiptImage = image;
          _error = null;
        });
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = 'Impossible d’ouvrir la galerie : ${error.message}',
        );
      }
    }
  }

  Future<void> _viewReceipt(String paymentId) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final imageBytes = await widget.api.getManualCouponPaymentReceipt(
        user: widget.user,
        paymentId: paymentId,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: InteractiveViewer(
              child: Image.memory(imageBytes, fit: BoxFit.contain),
            ),
          ),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitPayment() async {
    final couponId = int.tryParse(widget.coupon.id);
    if (couponId == null) {
      setState(() => _error = 'Identifiant du coupon invalide.');
      return;
    }

    if (_payment != null) {
      final reference = _referenceController.text.trim();
      if (_buyerConfirmed &&
          reference == _savedReference &&
          _receiptImage == null) {
        await _checkManualPaymentStatus(couponId);
        return;
      }
      if (reference.length < 4 || reference.length > 100) {
        setState(
          () => _error =
              'Saisis la référence de transaction (4 à 100 caractères).',
        );
        return;
      }
      if (_receiptImage == null && !_receiptAvailable) {
        setState(
          () => _error = 'Ajoute la capture du reçu avant de continuer.',
        );
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await widget.api.submitManualCouponPayment(
          user: widget.user,
          paymentId: _payment!.id,
          buyerReference: reference,
          receiptPath: _receiptImage?.path,
        );
        if (mounted) {
          setState(() {
            _buyerConfirmed = true;
            _savedReference = reference;
            _receiptAvailable = true;
            _receiptImage = null;
          });
        }
      } on ApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }

    final phoneNumber = _normalizePhone();
    if (_countryCode != 'TG' ||
        !phoneNumber.startsWith('228') ||
        phoneNumber.length != 11) {
      setState(
        () => _error =
            'Saisis un numéro togolais complet avec son indicatif +228.',
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payment = await widget.api.requestManualCouponPayment(
        user: widget.user,
        couponId: couponId,
        provider: widget.provider,
        phoneNumber: phoneNumber,
      );
      if (!mounted) return;
      if (payment.status == 'SUCCESSFUL') {
        final coupon = await widget.api.getPurchasedCoupon(
          user: widget.user,
          couponId: couponId,
        );
        if (mounted) Navigator.of(context).pop(coupon);
        return;
      }
      setState(() {
        _payment = payment;
        _buyerConfirmed = payment.buyerConfirmed;
        _receiptAvailable = payment.receiptAvailable;
        _savedReference = payment.buyerReference;
        _referenceController.text = payment.buyerReference;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkManualPaymentStatus(int couponId) async {
    final payment = _payment;
    if (payment == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await widget.api.getCouponPaymentStatus(
        user: widget.user,
        paymentId: payment.id,
      );
      if (status == 'SUCCESSFUL') {
        final coupon = await widget.api.getPurchasedCoupon(
          user: widget.user,
          couponId: couponId,
        );
        if (mounted) Navigator.of(context).pop(coupon);
      } else if (mounted) {
        setState(
          () => _error =
              'Le créateur n’a pas encore confirmé la réception. Réessaie plus tard.',
        );
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final payment = _payment;
    return Scaffold(
      appBar: AppBar(title: Text('Transfert ${widget.providerLabel}')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            widget.coupon.title,
            style: const TextStyle(
              color: _ink,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text('Montant à payer : ${widget.coupon.price}'),
          const SizedBox(height: 20),
          if (payment == null) ...[
            DropdownButtonFormField<String>(
              initialValue: _countryCode,
              decoration: const InputDecoration(
                labelText: 'Pays du numéro qui paie',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'TG', child: Text('Togo (+228)')),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => _countryCode = value);
                    },
            ),
            const SizedBox(height: 14),
          ],
          TextField(
            controller: _phoneController,
            enabled: !_busy && payment == null,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Ton numéro Mobile Money',
              hintText: '+228 90 00 00 00',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.phone_android_rounded),
            ),
          ),
          if (payment == null) ...[
            const SizedBox(height: 10),
            const Text(
              'Le numéro de réception sera celui utilisé par l’auteur lors de son inscription.',
              style: TextStyle(color: _muted),
            ),
          ] else ...[
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payment.sellerName.isEmpty
                          ? 'Destinataire du transfert'
                          : 'Destinataire : ${payment.sellerName}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      'Numéro à payer : +${payment.recipientPhone}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          await Clipboard.setData(
                            ClipboardData(text: '+${payment.recipientPhone}'),
                          );
                          if (!context.mounted) return;
                          messenger.showSnackBar(
                            const SnackBar(content: Text('Numéro copié.')),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('Copier'),
                      ),
                    ),
                    Text(
                      'Envoie exactement ${widget.coupon.price} via ${widget.providerLabel}, puis saisis la référence de la transaction.',
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _referenceController,
                      enabled: !_busy,
                      onChanged: (_) => setState(() {}),
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Référence de la transaction',
                        hintText: 'Ex. numéro de reçu Mobile Money',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _pickReceiptImage,
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: Text(
                        _receiptImage == null
                            ? _receiptAvailable
                                  ? 'Remplacer la capture du reçu'
                                  : 'Ajouter la capture du reçu'
                            : 'Choisir une autre capture',
                      ),
                    ),
                    if (_receiptImage != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(
                          File(_receiptImage!.path),
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ] else if (_receiptAvailable) ...[
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _viewReceipt(payment.id),
                        icon: const Icon(Icons.visibility_outlined),
                        label: const Text('Voir le reçu envoyé'),
                      ),
                    ],
                    if (_buyerConfirmed) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Ton transfert a été signalé. Tu peux corriger la référence tant que l’auteur n’a pas confirmé le paiement.',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed:
                _busy ||
                    (payment != null &&
                        !_receiptAvailable &&
                        _receiptImage == null)
                ? null
                : _submitPayment,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    payment == null
                        ? Icons.account_balance_wallet_outlined
                        : _buyerConfirmed
                        ? Icons.refresh_rounded
                        : Icons.check_circle_outline_rounded,
                  ),
            label: Text(
              _busy
                  ? 'Traitement…'
                  : payment == null
                  ? 'Afficher le numéro du créateur'
                  : _buyerConfirmed &&
                        _referenceController.text.trim() == _savedReference
                  ? 'Vérifier le déblocage'
                  : _buyerConfirmed
                  ? 'Mettre à jour la référence'
                  : 'J’ai envoyé le paiement',
            ),
          ),
        ],
      ),
    );
  }
}

class _CouponPaymentStatusDialog extends StatefulWidget {
  const _CouponPaymentStatusDialog({
    required this.api,
    required this.user,
    required this.paymentId,
  });

  final ApiService api;
  final UserSession user;
  final String paymentId;

  @override
  State<_CouponPaymentStatusDialog> createState() =>
      _CouponPaymentStatusDialogState();
}

class _CouponPaymentStatusDialogState
    extends State<_CouponPaymentStatusDialog> {
  Timer? _pollTimer;
  int _pollCount = 0;
  bool _checking = false;
  String _status = 'PENDING';
  String? _error;

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_checkStatus()),
    );
    unawaited(_checkStatus());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkStatus() async {
    if (_checking || _status == 'FAILED' || _pollCount >= 36) return;
    setState(() {
      _checking = true;
      _error = null;
      _pollCount++;
    });
    try {
      final status = await widget.api.getCouponPaymentStatus(
        user: widget.user,
        paymentId: widget.paymentId,
      );
      if (!mounted) return;
      if (status == 'SUCCESSFUL') {
        _pollTimer?.cancel();
        Navigator.of(context).pop(true);
        return;
      }
      if (status == 'FAILED') {
        _pollTimer?.cancel();
        setState(() => _status = status);
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _checking = false);
      if (_pollCount >= 36) _pollTimer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final failed = _status == 'FAILED';
    return AlertDialog(
      title: Text(failed ? 'Paiement non confirmé' : 'Confirmez le paiement'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!failed && _pollCount < 36)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: CircularProgressIndicator(),
            ),
          Text(
            failed
                ? 'FeexPay a indiqué que la transaction a échoué.'
                : _pollCount >= 36
                ? 'Le paiement est toujours en attente. Vous pouvez vérifier plus tard.'
                : 'Validez la demande TMoney ou Flooz sur votre téléphone. '
                      'Le coupon sera débloqué après confirmation.',
            textAlign: TextAlign.center,
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Fermer'),
        ),
        if (!failed && _pollCount < 36)
          FilledButton(
            onPressed: _checking ? null : _checkStatus,
            child: Text(_checking ? 'Vérification…' : 'Vérifier maintenant'),
          ),
      ],
    );
  }
}

class CouponDetailsSheet extends StatelessWidget {
  const CouponDetailsSheet({
    super.key,
    required this.coupon,
    required this.api,
    required this.user,
    required this.onPurchase,
    this.purchased = false,
  });

  final Coupon coupon;
  final ApiService api;
  final UserSession user;
  final VoidCallback onPurchase;
  final bool purchased;

  @override
  Widget build(BuildContext context) {
    final locked = !_isFree(coupon.price) && !purchased;
    final couponId = int.tryParse(coupon.id);
    return Container(
      padding: EdgeInsets.fromLTRB(
        22,
        12,
        22,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: _panelSurface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDE4E0),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              _CouponPhotoOrLocked(coupon: coupon, height: 220),
              if (!_isFree(coupon.price) ||
                  resolveCouponPhotoUri(coupon.photoUri) != null)
                const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      coupon.title,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (coupon.isVip) const _Badge(label: 'VIP', premium: true),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${coupon.sport}  •  ${coupon.bookmaker}',
                style: const TextStyle(color: _muted, fontSize: 13),
              ),
              if (coupon.matchDetails.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  coupon.matchDetails,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _Metric(
                        label: 'COTE TOTALE',
                        value: coupon.odds.toStringAsFixed(2),
                      ),
                    ),
                    Expanded(
                      child: _Metric(
                        label: coupon.isGeneratedSportsCoupon
                            ? 'SÉLECTION UKB'
                            : 'CODE DE PARI',
                        value: locked
                            ? '••••••••'
                            : coupon.isGeneratedSportsCoupon
                            ? 'À reproduire chez le bookmaker'
                            : coupon.bookingCode,
                        onTap: locked || coupon.isGeneratedSportsCoupon
                            ? null
                            : () => unawaited(
                                _copyCode(
                                  context,
                                  coupon.bookingCode,
                                  'Code du coupon',
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              if (coupon.description.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  coupon.description,
                  style: const TextStyle(color: _muted, height: 1.45),
                ),
              ],
              const SizedBox(height: 21),
              if (locked)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onPurchase,
                    icon: const Icon(Icons.lock_outline_rounded),
                    label: Text('Débloquer • ${coupon.price}'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  ),
                )
              else
                const _ResponsiblePlayNote(),
              const SizedBox(height: 22),
              if (couponId != null)
                _CouponCommentsSection(
                  api: api,
                  user: user,
                  couponId: couponId,
                  couponAuthorUserId: coupon.authorUserId,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CouponCommentsSection extends StatefulWidget {
  const _CouponCommentsSection({
    required this.api,
    required this.user,
    required this.couponId,
    required this.couponAuthorUserId,
  });

  final ApiService api;
  final UserSession user;
  final int couponId;
  final int? couponAuthorUserId;

  @override
  State<_CouponCommentsSection> createState() => _CouponCommentsSectionState();
}

class _CouponCommentsSectionState extends State<_CouponCommentsSection> {
  final _controller = TextEditingController();
  List<CouponComment> _comments = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  final Set<int> _deletingComments = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadComments());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadComments() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final comments = await widget.api.getCouponComments(
        user: widget.user,
        couponId: widget.couponId,
      );
      if (mounted) setState(() => _comments = comments);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendComment() async {
    final content = _controller.text.trim();
    if (content.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.addCouponComment(
        user: widget.user,
        couponId: widget.couponId,
        content: content,
      );
      _controller.clear();
      await _loadComments();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  bool _canDelete(CouponComment comment) {
    return comment.userId == widget.user.id ||
        widget.couponAuthorUserId == widget.user.id ||
        widget.user.role.toUpperCase() == 'ADMIN';
  }

  Future<void> _deleteComment(CouponComment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ce commentaire ?'),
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
    if (confirmed != true || !mounted) return;

    setState(() => _deletingComments.add(comment.id));
    try {
      await widget.api.deleteCouponComment(
        user: widget.user,
        commentId: comment.id,
      );
      if (mounted) {
        setState(() => _comments.removeWhere((item) => item.id == comment.id));
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _deletingComments.remove(comment.id));
    }
  }

  String _formatDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    final local = date.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} à $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Commentaires (${_comments.length})',
          style: const TextStyle(
            color: _ink,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 190,
          child: _loading && _comments.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: _loadComments,
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                )
              : _comments.isEmpty
              ? const Center(child: Text('Aucun commentaire pour le moment.'))
              : ListView.separated(
                  itemCount: _comments.length,
                  separatorBuilder: (_, _) => const Divider(height: 12),
                  itemBuilder: (context, index) {
                    final comment = _comments[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  comment.authorName,
                                  style: const TextStyle(
                                    color: _ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                _formatDate(comment.createdAt),
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 11,
                                ),
                              ),
                              if (_canDelete(comment))
                                IconButton(
                                  tooltip: 'Supprimer le commentaire',
                                  visualDensity: VisualDensity.compact,
                                  onPressed:
                                      _deletingComments.contains(comment.id)
                                      ? null
                                      : () => _deleteComment(comment),
                                  icon: _deletingComments.contains(comment.id)
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.delete_outline_rounded,
                                        ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(comment.content),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (_error == null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  maxLength: 4000,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'Écrire un commentaire…',
                    counterText: '',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _sending ? null : _sendComment,
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded),
                tooltip: 'Envoyer le commentaire',
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class CouponPublishForm extends StatefulWidget {
  const CouponPublishForm({
    super.key,
    required this.api,
    required this.user,
    required this.onPublished,
    this.networkCode,
  });

  final ApiService api;
  final UserSession user;
  final VoidCallback onPublished;
  final String? networkCode;

  @override
  State<CouponPublishForm> createState() => _CouponPublishFormState();
}

class _CouponPublishFormState extends State<CouponPublishForm> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _code = TextEditingController();
  final _sport = TextEditingController(text: 'Football');
  final _bookmaker = TextEditingController(text: '1xBet');
  final _odds = TextEditingController();
  final _price = TextEditingController(text: 'Gratuit');
  final _networkCode = TextEditingController();
  final _matches = TextEditingController();
  final _description = TextEditingController();
  XFile? _couponImage;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _networkCode.text = widget.networkCode ?? '';
  }

  @override
  void dispose() {
    _title.dispose();
    _code.dispose();
    _sport.dispose();
    _bookmaker.dispose();
    _odds.dispose();
    _price.dispose();
    _networkCode.dispose();
    _matches.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_couponImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ajoutez la capture du coupon.')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.publishCoupon(
        user: widget.user,
        title: _title.text.trim(),
        sport: _sport.text.trim(),
        bookingCode: _code.text.trim(),
        bookmaker: _bookmaker.text.trim(),
        odds: double.parse(_odds.text.trim().replaceAll(',', '.')),
        price: _price.text.trim(),
        matchDetails: _matches.text.trim(),
        description: _description.text.trim(),
        imagePath: _couponImage!.path,
        networkCode: _networkCode.text.trim().isEmpty
            ? null
            : _networkCode.text.trim(),
      );
      if (!mounted) return;
      widget.onPublished();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickCouponImage() async {
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2048,
        imageQuality: 85,
      );
      if (mounted && image != null) {
        setState(() => _couponImage = image);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Impossible de choisir l’image : ${error.message ?? error.code}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _creationFlowBackground(
      ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          const _SectionHeading(
            title: 'Publier un coupon',
            subtitle: 'Partage ta sélection avec la communauté',
          ),
          const SizedBox(height: 20),
          Form(
            key: _formKey,
            child: Column(
              children: [
                _FormField(
                  controller: _title,
                  label: 'Titre du coupon',
                  hint: 'Ex. Les affiches du week-end',
                  validator: _required,
                ),
                const SizedBox(height: 13),
                Row(
                  children: [
                    Expanded(
                      child: _FormField(
                        controller: _sport,
                        label: 'Sport',
                        hint: 'Football',
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _FormField(
                        controller: _bookmaker,
                        label: 'Bookmaker',
                        hint: '1xBet',
                        validator: _required,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickCouponImage,
                  icon: const Icon(Icons.image_search_rounded),
                  label: Text(
                    _couponImage == null
                        ? 'Ajouter la capture du bookmaker (obligatoire)'
                        : 'Changer la capture du coupon',
                  ),
                ),
                if (_couponImage != null) ...[
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: () => _showImageViewer(
                      context,
                      FileImage(File(_couponImage!.path)),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(_couponImage!.path),
                        height: 190,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 13),
                Row(
                  children: [
                    Expanded(
                      child: _FormField(
                        controller: _code,
                        label: 'Code de pari',
                        hint: 'Ex. AB123CD',
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _FormField(
                        controller: _odds,
                        label: 'Cote totale',
                        hint: '2.50',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(
                            (value ?? '').replaceAll(',', '.'),
                          );
                          return parsed == null || parsed <= 0
                              ? 'Cote invalide'
                              : null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                _FormField(
                  controller: _price,
                  label: 'Prix affiché',
                  hint: '2 000 FCFA ou Gratuit',
                  validator: _required,
                ),
                const SizedBox(height: 13),
                if (widget.networkCode == null) ...[
                  _FormField(
                    controller: _networkCode,
                    label: 'Code réseau (optionnel)',
                    hint: 'Laisse vide pour publier publiquement',
                  ),
                  const SizedBox(height: 13),
                ] else ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Chip(
                      avatar: const Icon(Icons.groups_rounded, size: 18),
                      label: Text('Réseau ${widget.networkCode}'),
                    ),
                  ),
                  const SizedBox(height: 13),
                ],
                _FormField(
                  controller: _matches,
                  label: 'Matchs / détails',
                  hint: 'Équipes, marchés, horaires…',
                  maxLines: 2,
                ),
                const SizedBox(height: 13),
                _FormField(
                  controller: _description,
                  label: 'Description',
                  hint: 'Ajoute une note sur ta sélection',
                  maxLines: 3,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _submit,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.publish_rounded),
                    label: Text(_busy ? 'Publication…' : 'Publier le coupon'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      padding: const EdgeInsets.symmetric(vertical: 15),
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

String? _required(String? value) {
  return value == null || value.trim().isEmpty ? 'Champ obligatoire' : null;
}

class _FormField extends StatelessWidget {
  const _FormField({
    required this.controller,
    required this.label,
    this.hint,
    this.validator,
    this.keyboardType,
    this.maxLines = 1,
    this.obscureText = false,
    this.suffixIcon,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool obscureText;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      validator: validator,
      keyboardType: keyboardType,
      maxLines: maxLines,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFFE2E9E5)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFFE2E9E5)),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 14,
        ),
      ),
    );
  }
}

class _RegistrationVideoAdPage extends StatefulWidget {
  const _RegistrationVideoAdPage({
    required this.onCancel,
    required this.onContinue,
  });

  final VoidCallback onCancel;
  final VoidCallback onContinue;

  @override
  State<_RegistrationVideoAdPage> createState() =>
      _RegistrationVideoAdPageState();
}

class _RegistrationVideoAdPageState extends State<_RegistrationVideoAdPage> {
  VideoPlayerController? _controller;
  String? _error;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initializeVideo());
  }

  Future<void> _initializeVideo() async {
    final controller = VideoPlayerController.asset(
      'assets/advertising/UKB_SERVICE_Pub_Legere.mp4',
    );
    _controller = controller;
    controller.addListener(_onVideoUpdate);
    try {
      await controller.initialize();
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !identical(_controller, controller)) return;
      await controller.setLooping(false);
      await controller.play();
    } on UnimplementedError catch (error) {
      _setVideoError(error.message);
    } on PlatformException catch (error) {
      _setVideoError(error.message ?? 'Impossible de lire la vidéo.');
    } on MissingPluginException catch (error) {
      _setVideoError(error.message);
    }
  }

  void _setVideoError(String? message) {
    if (!mounted || _error != null) return;
    setState(() {
      _error = message == null || message.isEmpty
          ? 'Impossible de lire la vidéo publicitaire.'
          : 'Lecture impossible : $message';
    });
  }

  void _onVideoUpdate() {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    if (value.hasError) {
      _setVideoError(value.errorDescription);
      return;
    }
    if (!_completed &&
        value.isInitialized &&
        (value.isCompleted ||
            (value.duration > Duration.zero &&
                value.position >= value.duration))) {
      setState(() => _completed = true);
    }
  }

  Future<void> _retryVideo() async {
    final previous = _controller;
    if (previous != null) {
      previous.removeListener(_onVideoUpdate);
      await previous.dispose();
    }
    if (!mounted) return;
    setState(() {
      _controller = null;
      _error = null;
      _completed = false;
    });
    await _initializeVideo();
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      controller.removeListener(_onVideoUpdate);
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Annuler',
          onPressed: widget.onCancel,
          icon: const Icon(Icons.close_rounded),
        ),
        title: const Text('Publicité avant inscription'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Text(
                'Regarde cette vidéo avant de créer ton compte.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: Center(
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 440),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _error != null
                        ? Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: Colors.white,
                                  size: 40,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: () => unawaited(_retryVideo()),
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Réessayer'),
                                ),
                              ],
                            ),
                          )
                        : controller == null || !controller.value.isInitialized
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          )
                        : Center(
                            child: AspectRatio(
                              aspectRatio: controller.value.aspectRatio,
                              child: VideoPlayer(controller),
                            ),
                          ),
                  ),
                ),
              ),
              if (controller case final videoController?
                  when videoController.value.isInitialized &&
                      _error == null) ...[
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: videoController,
                  builder: (context, value, _) {
                    final progress = value.duration.inMilliseconds == 0
                        ? 0.0
                        : (value.position.inMilliseconds /
                                  value.duration.inMilliseconds)
                              .clamp(0.0, 1.0);
                    return Column(
                      children: [
                        LinearProgressIndicator(value: progress),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: value.isPlaying
                                  ? 'Mettre en pause'
                                  : 'Reprendre la vidéo',
                              onPressed: value.isCompleted
                                  ? null
                                  : () => value.isPlaying
                                        ? videoController.pause()
                                        : videoController.play(),
                              icon: Icon(
                                value.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                            Text(
                              _completed
                                  ? 'Vidéo terminée'
                                  : 'Lecture de la publicité',
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _completed ? widget.onContinue : null,
                  child: const Text('Continuer vers la création du compte'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccountForm extends StatefulWidget {
  const AccountForm({
    super.key,
    required this.api,
    required this.onAuthenticated,
    this.initiallyRegistering = false,
    this.referralCode,
    this.onRegistrationRequested,
  });

  final ApiService api;
  final ValueChanged<UserSession> onAuthenticated;
  final bool initiallyRegistering;
  final String? referralCode;
  final VoidCallback? onRegistrationRequested;

  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _passwordVisible = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _register = widget.initiallyRegistering;
  }

  @override
  void didUpdateWidget(covariant AccountForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initiallyRegistering != widget.initiallyRegistering) {
      _register = widget.initiallyRegistering;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final user = _register
          ? await widget.api.register(
              name: _name.text.trim(),
              phone: _phone.text.trim(),
              password: _password.text,
              referralCode: widget.referralCode,
            )
          : await widget.api.login(_phone.text.trim(), _password.text);
      if (mounted) widget.onAuthenticated(user);
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      children: [
        _SectionHeading(
          title: 'Ton compte UKB',
          subtitle: _register
              ? 'Crée ton compte pour rejoindre la communauté'
              : 'Connecte-toi pour publier tes sélections',
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: _panelSurface(context),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                if (_register) ...[
                  _FormField(
                    controller: _name,
                    label: 'Nom complet',
                    hint: 'Nom et prénom',
                    validator: _required,
                  ),
                  const SizedBox(height: 13),
                ],
                _FormField(
                  controller: _phone,
                  label: 'Numéro de téléphone',
                  hint: '+228 90 00 00 00',
                  keyboardType: TextInputType.phone,
                  validator: _required,
                ),
                const SizedBox(height: 13),
                _FormField(
                  controller: _password,
                  label: 'Mot de passe',
                  hint: '••••••••',
                  obscureText: !_passwordVisible,
                  suffixIcon: IconButton(
                    tooltip: _passwordVisible
                        ? 'Masquer le mot de passe'
                        : 'Afficher le mot de passe',
                    onPressed: () {
                      setState(() => _passwordVisible = !_passwordVisible);
                    },
                    icon: Icon(
                      _passwordVisible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Mot de passe obligatoire';
                    }
                    if (value.length < 6) {
                      return '6 caractères minimum';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_register ? 'Créer mon compte' : 'Se connecter'),
                  ),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () {
                          if (!_register &&
                              widget.onRegistrationRequested != null) {
                            widget.onRegistrationRequested!();
                            return;
                          }
                          setState(() {
                            _register = !_register;
                            _passwordVisible = false;
                          });
                        },
                  child: Text(
                    _register
                        ? 'Déjà inscrit ? Se connecter'
                        : 'Nouveau ici ? Créer un compte',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const _ResponsiblePlayNote(),
      ],
    );
  }
}

enum _NetworkMenuAction {
  followers,
  memberLimit,
  publishCoupon,
  manageMembers,
  closeNetwork,
  openNetwork,
  deleteNetwork,
  discussion,
  audioCall,
  videoCall,
  share,
}

class _NetworkDetailPage extends StatefulWidget {
  const _NetworkDetailPage({
    required this.api,
    required this.user,
    required this.network,
    required this.onMembershipChanged,
    required this.onCouponTap,
    required this.onCouponDeleted,
  });

  final ApiService api;
  final UserSession? user;
  final CommunityNetwork network;
  final Future<void> Function() onMembershipChanged;
  final ValueChanged<Coupon> onCouponTap;
  final Future<void> Function(Coupon coupon) onCouponDeleted;

  @override
  State<_NetworkDetailPage> createState() => _NetworkDetailPageState();
}

class _NetworkDetailPageState extends State<_NetworkDetailPage> {
  late bool _isMember = widget.network.isMember;
  late bool _isFollowing = widget.network.isFollowing;
  late bool _isClosed = widget.network.isClosed;
  late int _memberCount = widget.network.memberCount;
  late int _followerCount = widget.network.followerCount;
  late int? _maxMembers = widget.network.maxMembers;
  List<Coupon> _coupons = [];
  List<NetworkCouponWin> _couponWins = [];
  final Set<int> _reactingWinIds = {};
  bool _loading = false;
  bool _loadingWins = false;
  bool _followBusy = false;
  String? _error;
  String? _winsError;

  @override
  void initState() {
    super.initState();
    if (_isMember) {
      unawaited(_loadCoupons());
      unawaited(_loadCouponWins());
    }
  }

  Future<void> _refreshNetworkContent() async {
    await Future.wait<void>([_loadCoupons(), _loadCouponWins()]);
  }

  Future<void> _loadCoupons() async {
    final user = widget.user;
    if (user == null || !_isMember) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final coupons = await widget.api.getNetworkCoupons(
        user: user,
        networkCode: widget.network.code,
      );
      if (mounted) setState(() => _coupons = coupons);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadCouponWins() async {
    final user = widget.user;
    if (user == null || !_isMember) return;
    setState(() {
      _loadingWins = true;
      _winsError = null;
    });
    try {
      final wins = await widget.api.getNetworkCouponWins(
        user: user,
        networkCode: widget.network.code,
      );
      if (mounted) setState(() => _couponWins = wins);
    } on ApiException catch (error) {
      if (mounted) setState(() => _winsError = error.message);
    } finally {
      if (mounted) setState(() => _loadingWins = false);
    }
  }

  Future<void> _reactToCouponWin(NetworkCouponWin win, String emoji) async {
    final user = widget.user;
    if (user == null || _reactingWinIds.contains(win.id)) return;
    setState(() => _reactingWinIds.add(win.id));
    try {
      await widget.api.reactToNetworkCouponWin(
        user: user,
        winId: win.id,
        emoji: emoji,
      );
      await _loadCouponWins();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _reactingWinIds.remove(win.id));
    }
  }

  void _publishCouponWin() {
    final user = widget.user;
    if (user == null || !widget.network.isOwner) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _PublishNetworkWinSheet(
        api: widget.api,
        user: user,
        networkCode: widget.network.code,
        onPublished: () {
          Navigator.pop(context);
          unawaited(_loadCouponWins());
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Preuve du gain publiée.')),
          );
        },
      ),
    );
  }

  Future<void> _deleteCouponWin(NetworkCouponWin win) async {
    final user = widget.user;
    if (user == null || user.id != win.ownerUserId) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer cette preuve ?'),
        content: const Text(
          'La publication, ses réactions et sa capture seront supprimées.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final imageRemoved = await widget.api.deleteNetworkCouponWin(
        user: user,
        winId: win.id,
      );
      await _loadCouponWins();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            imageRemoved
                ? 'Preuve supprimée.'
                : 'Preuve supprimée, mais la capture n’a pas pu être effacée.',
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _joinNetwork() async {
    final user = widget.user;
    if (user == null) return;
    try {
      await widget.api.joinNetwork(user: user, code: widget.network.code);
      if (!mounted) return;
      setState(() {
        _isMember = true;
        _memberCount++;
      });
      await widget.onMembershipChanged();
      await _refreshNetworkContent();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _toggleFollow() async {
    final user = widget.user;
    if (user == null || widget.network.isOwner || _followBusy) return;
    setState(() => _followBusy = true);
    try {
      final result = _isFollowing
          ? await widget.api.unfollowNetwork(
              user: user,
              code: widget.network.code,
            )
          : await widget.api.followNetwork(
              user: user,
              code: widget.network.code,
            );
      if (!mounted) return;
      setState(() {
        _isFollowing = result.isFollowing;
        _followerCount = result.followerCount;
      });
      await widget.onMembershipChanged();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  Future<void> _editMemberLimit() async {
    final user = widget.user;
    if (user == null || !widget.network.isOwner) return;
    final controller = TextEditingController(
      text: _maxMembers?.toString() ?? '',
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Limite de membres'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Nombre maximum',
            hintText: 'Laisser vide pour illimité',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (!mounted) {
      controller.dispose();
      return;
    }
    controller.dispose();
    if (value == null) return;

    final limit = value.isEmpty ? null : int.tryParse(value);
    if (value.isNotEmpty && (limit == null || limit < 1)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saisissez un nombre positif valide.')),
      );
      return;
    }

    try {
      final savedLimit = await widget.api.updateNetworkMemberLimit(
        user: user,
        networkCode: widget.network.code,
        maxMembers: limit,
      );
      if (!mounted) return;
      setState(() => _maxMembers = savedLimit);
      await widget.onMembershipChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Limite du réseau mise à jour.')),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  void _showFollowers() {
    final user = widget.user;
    if (user == null || !widget.network.isOwner) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NetworkFollowersSheet(
        api: widget.api,
        user: user,
        network: widget.network,
      ),
    );
  }

  void _showNetworkMembers() {
    final user = widget.user;
    if (user == null || !widget.network.isOwner) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NetworkMembersSheet(
        api: widget.api,
        user: user,
        network: widget.network,
        onMemberBlocked: () async {
          if (mounted) {
            setState(() {
              if (_memberCount > 0) _memberCount--;
            });
          }
          await widget.onMembershipChanged();
        },
      ),
    );
  }

  Future<void> _toggleNetworkClosed() async {
    final user = widget.user;
    if (user == null) return;
    final isClosed = !_isClosed;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isClosed ? 'Fermer le réseau ?' : 'Rouvrir le réseau ?'),
        content: Text(
          isClosed
              ? 'Les nouveaux membres ne pourront plus rejoindre. Les membres actuels garderont leur accès.'
              : 'Les nouveaux membres pourront de nouveau rejoindre le réseau.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(isClosed ? 'Fermer' : 'Rouvrir'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final savedState = await widget.api.setNetworkClosed(
        user: user,
        networkCode: widget.network.code,
        isClosed: isClosed,
      );
      if (!mounted) return;
      setState(() => _isClosed = savedState);
      await widget.onMembershipChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedState ? 'Le réseau est fermé.' : 'Le réseau est rouvert.',
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _confirmDeleteNetwork() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ce réseau ?'),
        content: const Text(
          'Le réseau, ses coupons, commentaires et discussions seront supprimés définitivement. Les paiements validés resteront conservés dans l’historique.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    final user = widget.user;
    if (confirmed != true || user == null) return;

    try {
      await widget.api.deleteNetwork(
        user: user,
        networkCode: widget.network.code,
      );
      await widget.onMembershipChanged();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('Réseau supprimé.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _shareNetwork() async {
    await SharePlus.instance.share(
      ShareParams(
        text:
            'Rejoins le réseau ${widget.network.name} sur UKB_Service.\n'
            'Ouvre ce lien dans l’application : '
            '${_networkInviteLink(widget.network.code)}',
      ),
    );
  }

  void _handleNetworkMenuAction(_NetworkMenuAction action) {
    switch (action) {
      case _NetworkMenuAction.followers:
        _showFollowers();
      case _NetworkMenuAction.memberLimit:
        unawaited(_editMemberLimit());
      case _NetworkMenuAction.publishCoupon:
        unawaited(_publishInNetwork());
      case _NetworkMenuAction.manageMembers:
        _showNetworkMembers();
      case _NetworkMenuAction.closeNetwork:
      case _NetworkMenuAction.openNetwork:
        unawaited(_toggleNetworkClosed());
      case _NetworkMenuAction.deleteNetwork:
        unawaited(_confirmDeleteNetwork());
      case _NetworkMenuAction.discussion:
        _openDiscussion();
      case _NetworkMenuAction.audioCall:
        unawaited(_startNetworkCall('audio'));
      case _NetworkMenuAction.videoCall:
        unawaited(_startNetworkCall('video'));
      case _NetworkMenuAction.share:
        unawaited(_shareNetwork());
    }
  }

  Future<void> _publishInNetwork() async {
    final user = widget.user;
    if (user == null || !widget.network.isOwner) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (publishContext) => Scaffold(
          appBar: AppBar(title: Text('Publier dans ${widget.network.name}')),
          body: CouponPublishForm(
            api: widget.api,
            user: user,
            networkCode: widget.network.code,
            onPublished: () => Navigator.of(publishContext).pop(),
          ),
        ),
      ),
    );
    await _loadCoupons();
  }

  Future<void> _deleteCoupon(Coupon coupon) async {
    await widget.onCouponDeleted(coupon);
    if (mounted) await _loadCoupons();
  }

  void _openDiscussion() {
    final user = widget.user;
    if (user == null || !_isMember) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NetworkChatPage(
          api: widget.api,
          user: user,
          networkCode: widget.network.code,
          networkName: widget.network.name,
        ),
      ),
    );
  }

  Future<void> _startNetworkCall(String callType) async {
    final user = widget.user;
    if (user == null || !_isMember) return;
    try {
      final call = await widget.api.startNetworkCall(
        user: user,
        networkCode: widget.network.code,
        callType: callType,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) =>
              LiveKitCallPage(call: call, networkName: widget.network.name),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible de lancer l’appel : ${error.message}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFull = _maxMembers != null && _memberCount >= _maxMembers!;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.network.name),
        actions: [
          PopupMenuButton<_NetworkMenuAction>(
            tooltip: 'Menu du réseau',
            icon: const Icon(Icons.menu_rounded),
            onSelected: _handleNetworkMenuAction,
            itemBuilder: (context) => [
              if (widget.network.isOwner) ...[
                PopupMenuItem(
                  value: _NetworkMenuAction.followers,
                  child: Row(
                    children: [
                      const Icon(Icons.people_alt_outlined),
                      const SizedBox(width: 12),
                      Text('Voir les $_followerCount abonnés'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _NetworkMenuAction.memberLimit,
                  child: Row(
                    children: [
                      Icon(Icons.group_add_outlined),
                      SizedBox(width: 12),
                      Text('Régler la limite de membres'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _NetworkMenuAction.publishCoupon,
                  child: Row(
                    children: [
                      Icon(Icons.add_rounded),
                      SizedBox(width: 12),
                      Text('Publier un coupon'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _NetworkMenuAction.manageMembers,
                  child: Row(
                    children: [
                      Icon(Icons.manage_accounts_outlined),
                      SizedBox(width: 12),
                      Text('Gérer les membres'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: _isClosed
                      ? _NetworkMenuAction.openNetwork
                      : _NetworkMenuAction.closeNetwork,
                  child: Row(
                    children: [
                      Icon(
                        _isClosed
                            ? Icons.lock_open_outlined
                            : Icons.lock_outline_rounded,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _isClosed ? 'Rouvrir le réseau' : 'Fermer le réseau',
                      ),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _NetworkMenuAction.deleteNetwork,
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded, color: Colors.red),
                      SizedBox(width: 12),
                      Text(
                        'Supprimer le réseau',
                        style: TextStyle(color: Colors.red),
                      ),
                    ],
                  ),
                ),
              ],
              if (_isMember) ...[
                const PopupMenuItem(
                  value: _NetworkMenuAction.discussion,
                  child: Row(
                    children: [
                      Icon(Icons.forum_outlined),
                      SizedBox(width: 12),
                      Text('Discussion'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _NetworkMenuAction.audioCall,
                  child: Row(
                    children: [
                      Icon(Icons.call_rounded),
                      SizedBox(width: 12),
                      Text('Appel audio'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _NetworkMenuAction.videoCall,
                  child: Row(
                    children: [
                      Icon(Icons.video_call_rounded),
                      SizedBox(width: 12),
                      Text('Appel vidéo'),
                    ],
                  ),
                ),
              ],
              const PopupMenuItem(
                value: _NetworkMenuAction.share,
                child: Row(
                  children: [
                    Icon(Icons.share_rounded),
                    SizedBox(width: 12),
                    Text('Partager le réseau'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshNetworkContent,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                _NetworkLogo(
                  isFollowing: _isFollowing,
                  onFollow: widget.user == null || widget.network.isOwner
                      ? null
                      : _followBusy
                      ? null
                      : _toggleFollow,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.network.name,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_followBusy)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              widget.network.description,
              style: const TextStyle(color: _muted, height: 1.4),
            ),
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => unawaited(
                  _copyCode(
                    context,
                    _networkInviteLink(widget.network.code),
                    'Lien du réseau',
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Code d’invitation : ${widget.network.code}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Icon(Icons.link_rounded, size: 16, color: _muted),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$_memberCount membre${_memberCount == 1 ? '' : 's'}'
              '${_maxMembers == null ? '' : ' / $_maxMembers'}'
              ' • $_followerCount abonné${_followerCount == 1 ? '' : 's'}',
              style: const TextStyle(color: _muted),
            ),
            if (_isClosed) ...[
              const SizedBox(height: 8),
              const Chip(
                avatar: Icon(Icons.lock_outline_rounded, size: 16),
                label: Text('Fermé aux nouveaux membres'),
              ),
            ],
            const SizedBox(height: 16),
            if (!_isMember)
              FilledButton.icon(
                onPressed: widget.user == null || isFull || _isClosed
                    ? null
                    : _joinNetwork,
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                ),
                icon: const Icon(Icons.group_add_rounded),
                label: Text(
                  _isClosed
                      ? 'Réseau fermé'
                      : isFull
                      ? 'Réseau complet'
                      : widget.user == null
                      ? 'Connectez-vous pour rejoindre'
                      : 'Rejoindre ce réseau',
                ),
              ),
            const SizedBox(height: 22),
            Row(
              children: [
                const Expanded(
                  child: _SectionHeading(
                    title: 'Coupons gagnés',
                    subtitle: 'Partage des preuves et réagis avec des emojis',
                  ),
                ),
                if (widget.network.isOwner && _isMember)
                  IconButton.filled(
                    tooltip: 'Publier un coupon gagné',
                    onPressed: _publishCouponWin,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (!_isMember)
              const _EmptyPanel(
                title: 'Réservé aux membres',
                message: 'Rejoins ce réseau pour voir les coupons gagnés.',
                icon: Icons.lock_outline_rounded,
              )
            else if (_loadingWins && _couponWins.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_winsError != null)
              _ErrorPanel(message: _winsError!, onRetry: _loadCouponWins)
            else if (_couponWins.isEmpty)
              const _EmptyPanel(
                title: 'Aucun gain publié',
                message: 'Les preuves de coupons gagnés apparaîtront ici.',
                icon: Icons.emoji_events_outlined,
              )
            else
              ..._couponWins.map(_couponWinCard),
            const SizedBox(height: 22),
            const _SectionHeading(
              title: 'Coupons du réseau',
              subtitle: 'Visibles uniquement par les membres',
            ),
            const SizedBox(height: 14),
            if (!_isMember)
              const _EmptyPanel(
                title: 'Réservé aux membres',
                message: 'Rejoignez ce réseau pour voir ses coupons.',
                icon: Icons.lock_outline_rounded,
              )
            else if (_loading && _coupons.isEmpty)
              const Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _ErrorPanel(message: _error!, onRetry: _loadCoupons)
            else if (_coupons.isEmpty)
              const _EmptyPanel(
                title: 'Aucun coupon publié',
                message: 'Les coupons de ce réseau apparaîtront ici.',
                icon: Icons.confirmation_number_outlined,
              )
            else
              ..._coupons.map(
                (coupon) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: CouponCard(
                    coupon: coupon,
                    onTap: () => widget.onCouponTap(coupon),
                    onDelete: widget.user?.id == coupon.authorUserId
                        ? () => unawaited(_deleteCoupon(coupon))
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _couponWinCard(NetworkCouponWin win) {
    const emojis = ['👍', '❤️', '😂', '😮', '🔥', '👏'];
    final user = widget.user;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    win.couponTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (user?.id == win.ownerUserId)
                  IconButton(
                    tooltip: 'Supprimer cette preuve',
                    onPressed: () => unawaited(_deleteCouponWin(win)),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              '${win.publisherName} • ${win.createdAt}',
              style: const TextStyle(color: _muted, fontSize: 12),
            ),
            if (win.comment.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(win.comment),
            ],
            const SizedBox(height: 10),
            if (user != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  widget.api
                      .networkCouponWinImageUri(
                        networkCode: win.networkCode,
                        filename: win.imageFilename,
                      )
                      .toString(),
                  headers: {'Authorization': 'Bearer ${user.token}'},
                  width: double.infinity,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const SizedBox(
                      height: 190,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  },
                  errorBuilder: (context, error, stackTrace) => const SizedBox(
                    height: 160,
                    child: Center(
                      child: Text('Impossible de charger cette image.'),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final emoji in emojis)
                  FilterChip(
                    showCheckmark: false,
                    selected: win.myReaction == emoji,
                    avatar: Text(emoji),
                    label: Text('${win.reactionCounts[emoji] ?? 0}'),
                    onSelected: user == null || _reactingWinIds.contains(win.id)
                        ? null
                        : (_) => unawaited(_reactToCouponWin(win, emoji)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PublishNetworkWinSheet extends StatefulWidget {
  const _PublishNetworkWinSheet({
    required this.api,
    required this.user,
    required this.networkCode,
    required this.onPublished,
  });

  final ApiService api;
  final UserSession user;
  final String networkCode;
  final VoidCallback onPublished;

  @override
  State<_PublishNetworkWinSheet> createState() =>
      _PublishNetworkWinSheetState();
}

class _PublishNetworkWinSheetState extends State<_PublishNetworkWinSheet> {
  final _titleController = TextEditingController();
  final _commentController = TextEditingController();
  XFile? _image;
  bool _busy = false;

  @override
  void dispose() {
    _titleController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _selectImage() async {
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );
      if (mounted && image != null) setState(() => _image = image);
    } on PlatformException catch (error) {
      debugPrint('Could not select the winning coupon image: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de sélectionner l’image.')),
      );
    }
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    final image = _image;
    if (title.isEmpty || image == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ajoute le titre du coupon et sa capture.'),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.publishNetworkCouponWin(
        user: widget.user,
        networkCode: widget.networkCode,
        couponTitle: title,
        comment: _commentController.text.trim(),
        imagePath: image.path,
      );
      if (mounted) widget.onPublished();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: _panelSurface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              'Publier un coupon gagné',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _titleController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nom du coupon',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _commentController,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Commentaire (facultatif)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (image != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(image.path),
                  height: 190,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              onPressed: _busy ? null : _selectImage,
              icon: const Icon(Icons.image_outlined),
              label: Text(
                image == null ? 'Choisir la capture' : 'Changer l’image',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.publish_rounded),
              label: Text(_busy ? 'Publication…' : 'Publier'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NetworkLogo extends StatelessWidget {
  const _NetworkLogo({required this.isFollowing, this.onFollow});

  final bool isFollowing;
  final VoidCallback? onFollow;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.groups_rounded, color: primary),
          ),
          if (onFollow != null)
            Positioned(
              right: 0,
              bottom: 0,
              child: Tooltip(
                message: isFollowing ? 'Ne plus suivre' : 'Suivre ce réseau',
                child: Material(
                  color: isFollowing ? primary : Colors.white,
                  shape: const CircleBorder(),
                  elevation: 2,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onFollow,
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: Icon(
                        isFollowing ? Icons.check_rounded : Icons.add_rounded,
                        size: 17,
                        color: isFollowing ? Colors.white : primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NetworkCard extends StatelessWidget {
  const _NetworkCard({
    required this.network,
    required this.onOpen,
    required this.onJoin,
    required this.onFollow,
  });

  final CommunityNetwork network;
  final VoidCallback onOpen;
  final VoidCallback? onJoin;
  final VoidCallback? onFollow;

  @override
  Widget build(BuildContext context) {
    final isFull =
        network.maxMembers != null &&
        network.memberCount >= network.maxMembers!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: _panelSurface(context),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _NetworkLogo(
                      isFollowing: network.isFollowing,
                      onFollow: onFollow,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        network.name,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Text(
                      '${network.memberCount}'
                      '${network.maxMembers == null ? '' : ' / ${network.maxMembers}'}'
                      ' membre${network.memberCount > 1 ? 's' : ''}',
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                ),
                if (network.followerCount > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${network.followerCount} abonné${network.followerCount == 1 ? '' : 's'}',
                    style: const TextStyle(color: _muted, fontSize: 11),
                  ),
                ],
                if (network.description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    network.description,
                    style: const TextStyle(color: _muted),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: onOpen,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Code: ${network.code}',
                                    style: TextStyle(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 15,
                                  color: _muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: network.isMember || isFull || network.isClosed
                          ? null
                          : onJoin,
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                      ),
                      child: Text(
                        network.isMember
                            ? 'Rejoint'
                            : network.isClosed
                            ? 'Fermé'
                            : isFull
                            ? 'Complet'
                            : 'Rejoindre',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NetworkFollowersSheet extends StatefulWidget {
  const _NetworkFollowersSheet({
    required this.api,
    required this.user,
    required this.network,
  });

  final ApiService api;
  final UserSession user;
  final CommunityNetwork network;

  @override
  State<_NetworkFollowersSheet> createState() => _NetworkFollowersSheetState();
}

class _NetworkFollowersSheetState extends State<_NetworkFollowersSheet> {
  List<NetworkFollower> _followers = [];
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
      final followers = await widget.api.getNetworkFollowers(
        user: widget.user,
        networkCode: widget.network.code,
      );
      if (mounted) setState(() => _followers = followers);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.72,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        color: _panelSurface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Abonnés de ${widget.network.name}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading && _followers.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Réessayer'),
                        ),
                      ],
                    ),
                  )
                : _followers.isEmpty
                ? const Center(
                    child: Text('Personne ne suit encore ce réseau.'),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      itemCount: _followers.length,
                      itemBuilder: (context, index) {
                        final follower = _followers[index];
                        return ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              follower.name.isEmpty
                                  ? '?'
                                  : follower.name[0].toUpperCase(),
                            ),
                          ),
                          title: Text(follower.name),
                          subtitle: const Text('Abonné au réseau'),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _NetworkMembersSheet extends StatefulWidget {
  const _NetworkMembersSheet({
    required this.api,
    required this.user,
    required this.network,
    required this.onMemberBlocked,
  });

  final ApiService api;
  final UserSession user;
  final CommunityNetwork network;
  final Future<void> Function() onMemberBlocked;

  @override
  State<_NetworkMembersSheet> createState() => _NetworkMembersSheetState();
}

class _NetworkMembersSheetState extends State<_NetworkMembersSheet> {
  List<NetworkMember> _members = [];
  bool _loading = true;
  String? _error;
  int? _blockingUserId;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMembers());
  }

  Future<void> _loadMembers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final members = await widget.api.getNetworkMembers(
        user: widget.user,
        networkCode: widget.network.code,
      );
      if (mounted) setState(() => _members = members);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmBlock(NetworkMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bloquer ce membre ?'),
        content: Text(
          '${member.name} sera retiré du réseau et ne pourra plus le rejoindre ni le suivre.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Bloquer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _blockingUserId = member.userId);
    try {
      await widget.api.blockNetworkMember(
        user: widget.user,
        networkCode: widget.network.code,
        memberUserId: member.userId,
      );
      if (!mounted) return;
      setState(() {
        _members.removeWhere((item) => item.userId == member.userId);
        _blockingUserId = null;
      });
      await widget.onMemberBlocked();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _blockingUserId = null);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.72,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        color: _panelSurface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Membres de ${widget.network.name}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading && _members.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        TextButton(
                          onPressed: _loadMembers,
                          child: const Text('Réessayer'),
                        ),
                      ],
                    ),
                  )
                : _members.isEmpty
                ? const Center(child: Text('Aucun membre dans ce réseau.'))
                : RefreshIndicator(
                    onRefresh: _loadMembers,
                    child: ListView.builder(
                      itemCount: _members.length,
                      itemBuilder: (context, index) {
                        final member = _members[index];
                        return ListTile(
                          leading: CircleAvatar(
                            foregroundImage: member.profilePhotoUri.isEmpty
                                ? null
                                : NetworkImage(member.profilePhotoUri),
                            child: Text(
                              member.name.isEmpty
                                  ? '?'
                                  : member.name[0].toUpperCase(),
                            ),
                          ),
                          title: Text(member.name),
                          subtitle: Text(
                            member.isOwner ? 'Créateur' : 'Membre',
                          ),
                          trailing: member.isOwner
                              ? const Icon(Icons.verified_user_outlined)
                              : IconButton(
                                  onPressed: _blockingUserId == null
                                      ? () => _confirmBlock(member)
                                      : null,
                                  tooltip: 'Bloquer ce membre',
                                  icon: _blockingUserId == member.userId
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.block_rounded,
                                          color: Colors.red,
                                        ),
                                ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CreateNetworkSheet extends StatefulWidget {
  const _CreateNetworkSheet({
    required this.api,
    required this.user,
    required this.onCreated,
  });

  final ApiService api;
  final UserSession user;
  final VoidCallback onCreated;

  @override
  State<_CreateNetworkSheet> createState() => _CreateNetworkSheetState();
}

class _CreateNetworkSheetState extends State<_CreateNetworkSheet> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _maxMembers = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _maxMembers.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) return;
    final limit = _maxMembers.text.trim().isEmpty
        ? null
        : int.tryParse(_maxMembers.text.trim());
    if (_maxMembers.text.trim().isNotEmpty && (limit == null || limit < 1)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saisissez une limite positive valide.')),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final code = await widget.api.createNetwork(
        user: widget.user,
        name: _name.text.trim(),
        description: _description.text.trim(),
        maxMembers: limit,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Réseau créé'),
          content: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => unawaited(
              _copyCode(context, _networkInviteLink(code), 'Lien du réseau'),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      'Code d’invitation : $code',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const Icon(Icons.copy_rounded),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Continuer'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      widget.onCreated();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: _creationFlowBackground(
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Créer un réseau',
                style: TextStyle(
                  color: _ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              _FormField(
                controller: _name,
                label: 'Nom du réseau',
                hint: 'Ex. Équipe LDC',
              ),
              const SizedBox(height: 12),
              const Text(
                'Un code d’invitation sera généré automatiquement.',
                style: TextStyle(color: _muted),
              ),
              const SizedBox(height: 12),
              _FormField(
                controller: _maxMembers,
                label: 'Nombre maximum de membres (facultatif)',
                hint: 'Vide = nombre illimité',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              _FormField(
                controller: _description,
                label: 'Description',
                hint: 'Présente ton réseau',
                maxLines: 3,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                  ),
                  child: Text(_busy ? 'Création…' : 'Créer le réseau'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccountSettingsSheet extends StatefulWidget {
  const AccountSettingsSheet({
    super.key,
    required this.api,
    required this.user,
    required this.onUpdated,
    required this.onDeleted,
  });

  final ApiService api;
  final UserSession user;
  final ValueChanged<UserSession> onUpdated;
  final Future<void> Function() onDeleted;

  @override
  State<AccountSettingsSheet> createState() => AccountSettingsSheetState();
}

class AccountSettingsSheetState extends State<AccountSettingsSheet> {
  late UserSession _profileUser;
  late final TextEditingController _name;
  late final TextEditingController _currentPassword;
  late final TextEditingController _newPassword;
  late bool _notifications;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _profileUser = widget.user;
    _name = TextEditingController(text: widget.user.name);
    _currentPassword = TextEditingController();
    _newPassword = TextEditingController();
    _notifications = widget.user.notificationsEnabled;
  }

  @override
  void dispose() {
    _name.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    setState(() => _busy = true);
    try {
      final updated = await widget.api.updateProfile(
        user: _profileUser,
        name: _name.text.trim(),
        notificationsEnabled: _notifications,
      );
      if (!mounted) return;
      setState(() => _profileUser = updated);
      widget.onUpdated(updated);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Paramètres enregistrés.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickProfilePhoto() async {
    if (_busy) return;
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (image == null || !mounted) return;
      setState(() => _busy = true);
      final updated = await widget.api.uploadProfilePhoto(
        user: _profileUser,
        imagePath: image.path,
      );
      if (!mounted) return;
      setState(() => _profileUser = updated);
      widget.onUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Photo de profil mise à jour.')),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Impossible d’ouvrir la galerie : ${error.message}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePassword() async {
    if (_currentPassword.text.isEmpty || _newPassword.text.length < 6) return;
    setState(() => _busy = true);
    try {
      await widget.api.changePassword(
        user: widget.user,
        currentPassword: _currentPassword.text,
        newPassword: _newPassword.text,
      );
      if (!mounted) return;
      _currentPassword.clear();
      _newPassword.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Mot de passe modifié.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAccount() async {
    var password = '';
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Supprimer définitivement le compte ?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tes coupons, preuves, commentaires et messages seront supprimés. '
                  'Les historiques de paiement et de retrait seront conservés '
                  'avec les données personnelles anonymisées.',
                ),
                const SizedBox(height: 12),
                const Text(
                  'Supprime d’abord tes réseaux détenus et règle tout solde, '
                  'paiement ou retrait en cours. Les réseaux ne seront jamais '
                  'effacés automatiquement avec le compte.',
                ),
                const SizedBox(height: 16),
                TextField(
                  obscureText: true,
                  onChanged: (value) => setDialogState(() => password = value),
                  decoration: const InputDecoration(
                    labelText: 'Mot de passe actuel',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annuler'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
              ),
              onPressed: password.isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: const Text('Supprimer mon compte'),
            ),
          ],
        ),
      ),
    );
    if (shouldDelete != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await widget.api.deleteAccount(user: widget.user, password: password);

      await widget.onDeleted();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ton compte a été supprimé.')),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.86,
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: _panelSurface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: ListView(
        children: [
          Text(
            'Paramètres du compte',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Column(
              children: [
                _UserAvatar(user: _profileUser, radius: 38),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickProfilePhoto,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(_busy ? 'Mise à jour…' : 'Changer la photo'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _FormField(controller: _name, label: 'Nom'),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Téléphone'),
            subtitle: Text(_profileUser.phone),
          ),
          Material(
            color: _panelSurface(context),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notifications'),
              subtitle: const Text('Recevoir les annonces de l’application'),
              value: _notifications,
              onChanged: (value) => setState(() => _notifications = value),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy ? null : _saveProfile,
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
            ),
            child: const Text('Enregistrer mes réglages'),
          ),
          const SizedBox(height: 24),
          Text(
            'Sécurité',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          _FormField(
            controller: _currentPassword,
            label: 'Mot de passe actuel',
            obscureText: true,
          ),
          const SizedBox(height: 12),
          _FormField(
            controller: _newPassword,
            label: 'Nouveau mot de passe',
            obscureText: true,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _busy ? null : _savePassword,
            child: const Text('Modifier le mot de passe'),
          ),
          const SizedBox(height: 28),
          Text(
            'Suppression du compte',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Cette action définitive supprime tes publications et anonymise '
            'tes données personnelles.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _deleteAccount,
            icon: const Icon(Icons.delete_forever_outlined),
            label: const Text('Supprimer mon compte'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red.shade700,
              side: BorderSide(color: Colors.red.shade700),
            ),
          ),
        ],
      ),
    );
  }
}

class AppearanceSettingsSheet extends StatefulWidget {
  const AppearanceSettingsSheet({
    super.key,
    required this.palette,
    required this.background,
    required this.darkMode,
    required this.onAppearanceChanged,
  });

  final String palette;
  final String background;
  final bool darkMode;
  final Future<void> Function({
    required String palette,
    required String background,
    required bool darkMode,
  })
  onAppearanceChanged;

  @override
  State<AppearanceSettingsSheet> createState() =>
      _AppearanceSettingsSheetState();
}

class _AppearanceSettingsSheetState extends State<AppearanceSettingsSheet> {
  late String _palette = widget.palette;
  late String _background = widget.background;
  late bool _darkMode = widget.darkMode;

  Future<void> _save({
    String? palette,
    String? background,
    bool? darkMode,
  }) async {
    final nextPalette = palette ?? _palette;
    final nextBackground = background ?? _background;
    final nextDarkMode = darkMode ?? _darkMode;
    try {
      await widget.onAppearanceChanged(
        palette: nextPalette,
        background: nextBackground,
        darkMode: nextDarkMode,
      );
      if (mounted) {
        setState(() {
          _palette = nextPalette;
          _background = nextBackground;
          _darkMode = nextDarkMode;
        });
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossible d’enregistrer : ${error.message}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              'Apparence et fond d’écran',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 18),
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Thème noir'),
                subtitle: const Text(
                  'Activer le thème sombre de l’application',
                ),
                value: _darkMode,
                onChanged: (value) => unawaited(_save(darkMode: value)),
              ),
            ),
            const Text('Thème de couleur'),
            Wrap(
              spacing: 8,
              children: [
                for (final entry in _appearancePalettes.entries)
                  ChoiceChip(
                    avatar: CircleAvatar(
                      radius: 8,
                      backgroundColor: entry.value.seed,
                    ),
                    label: Text(entry.value.label),
                    selected: _palette == entry.key,
                    onSelected: (selected) {
                      if (selected) unawaited(_save(palette: entry.key));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Fond d’écran'),
            Wrap(
              spacing: 8,
              children: [
                for (final entry in _backgroundColors.entries)
                  ChoiceChip(
                    avatar: CircleAvatar(
                      radius: 8,
                      backgroundColor: entry.value,
                    ),
                    label: Text(switch (entry.key) {
                      'blue' => 'Bleu ciel',
                      'mint' => 'Vert doux',
                      _ => 'Sable',
                    }),
                    selected: _background == entry.key,
                    onSelected: (selected) {
                      if (selected) unawaited(_save(background: entry.key));
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AppPasscodeSettingsPage extends StatefulWidget {
  const _AppPasscodeSettingsPage({required this.userId});

  final int userId;

  @override
  State<_AppPasscodeSettingsPage> createState() =>
      _AppPasscodeSettingsPageState();
}

class _AppPasscodeSettingsPageState extends State<_AppPasscodeSettingsPage> {
  final _passcodeController = TextEditingController();
  final _confirmPasscodeController = TextEditingController();
  bool _hasPasscode = false;
  bool _enabled = false;
  bool _needsSetup = false;
  bool _editingPasscode = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _passcodeController.dispose();
    _confirmPasscodeController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final passcode = await _secureStorage.read(
        key: _appPasscodeKeyFor(widget.userId),
      );
      final enabled = await _secureStorage.read(
        key: _appPasscodeEnabledKeyFor(widget.userId),
      );
      if (!mounted) return;
      setState(() {
        _hasPasscode = passcode?.isNotEmpty == true;
        _enabled = _hasPasscode && enabled == 'true';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      _showError('Impossible de lire le réglage PIN : ${error.message}');
    } on MissingPluginException {
      if (!mounted) return;
      _showError('Le stockage sécurisé est indisponible.');
    }
  }

  Future<void> _setEnabled(bool enabled) async {
    if (_saving) return;
    if (enabled && !_hasPasscode) {
      setState(() {
        _needsSetup = true;
        _editingPasscode = false;
      });
      return;
    }
    if (!enabled && _needsSetup) {
      setState(() => _needsSetup = false);
      return;
    }

    setState(() => _saving = true);
    try {
      await _secureStorage.write(
        key: _appPasscodeEnabledKeyFor(widget.userId),
        value: enabled ? 'true' : 'false',
      );
      if (mounted) setState(() => _enabled = enabled);
    } on PlatformException catch (error) {
      if (mounted) {
        _showError('Impossible de modifier le réglage PIN : ${error.message}');
      }
    } on MissingPluginException {
      if (mounted) _showError('Le stockage sécurisé est indisponible.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePasscode() async {
    final passcode = _passcodeController.text;
    if (!RegExp(r'^\d{6}$').hasMatch(passcode)) {
      _showError('Le code PIN doit contenir six chiffres.');
      return;
    }
    if (passcode != _confirmPasscodeController.text) {
      _showError('Les deux codes PIN ne correspondent pas.');
      return;
    }

    setState(() => _saving = true);
    try {
      await _secureStorage.write(
        key: _appPasscodeKeyFor(widget.userId),
        value: passcode,
      );
      final enableAfterSave = _enabled || _needsSetup;
      if (_needsSetup) {
        await _secureStorage.write(
          key: _appPasscodeEnabledKeyFor(widget.userId),
          value: 'true',
        );
      }
      if (!mounted) return;
      setState(() {
        _hasPasscode = true;
        _enabled = enableAfterSave;
        _needsSetup = false;
        _editingPasscode = false;
      });
      _passcodeController.clear();
      _confirmPasscodeController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enableAfterSave
                ? 'Code PIN enregistré et activé.'
                : 'Code PIN enregistré.',
          ),
        ),
      );
    } on PlatformException catch (error) {
      if (mounted) {
        _showError('Impossible d’enregistrer le code PIN : ${error.message}');
      }
    } on MissingPluginException {
      if (mounted) _showError('Le stockage sécurisé est indisponible.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final showingForm = _needsSetup || _editingPasscode;
    return Scaffold(
      appBar: AppBar(title: const Text('Verrouillage par code PIN')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(
              Icons.lock_outline_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: const Text('Activer le code PIN'),
            subtitle: Text(
              _enabled
                  ? 'Un code sera demandé au retour dans l’application.'
                  : 'Tu peux activer ou désactiver ce verrouillage à tout moment.',
            ),
            value: _enabled || _needsSetup,
            onChanged: _saving ? null : _setEnabled,
          ),
          if (showingForm) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _passcodeController,
              enabled: !_saving,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(
                labelText: 'Code PIN à six chiffres',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _confirmPasscodeController,
              enabled: !_saving,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(
                labelText: 'Confirmer le code PIN',
                border: OutlineInputBorder(),
              ),
            ),
            FilledButton(
              onPressed: _saving ? null : _savePasscode,
              child: Text(_saving ? 'Enregistrement…' : 'Enregistrer le PIN'),
            ),
          ] else if (_hasPasscode) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _saving
                  ? null
                  : () => setState(() => _editingPasscode = true),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Modifier le code PIN'),
            ),
          ],
        ],
      ),
    );
  }
}

class _AccountSummary extends StatelessWidget {
  const _AccountSummary({
    required this.api,
    required this.user,
    required this.networks,
    required this.onLogout,
    required this.onUpdated,
    required this.onDeleted,
    required this.palette,
    required this.background,
    required this.darkMode,
    required this.onAppearanceChanged,
  });

  final ApiService api;
  final UserSession user;
  final List<CommunityNetwork> networks;
  final VoidCallback onLogout;
  final ValueChanged<UserSession> onUpdated;
  final Future<void> Function() onDeleted;
  final String palette;
  final String background;
  final bool darkMode;
  final Future<void> Function({
    required String palette,
    required String background,
    required bool darkMode,
  })
  onAppearanceChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      children: [
        const _SectionHeading(
          title: 'Mon compte',
          subtitle: 'Gère ta présence sur Ukb_Service',
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: _panelSurface(context),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            children: [
              _UserAvatar(user: user, radius: 32),
              const SizedBox(height: 12),
              Text(
                user.name,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                user.phone,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              if (user.isVip) const _Badge(label: 'MEMBRE VIP', premium: true),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onLogout,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Se déconnecter'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: _panelSurface(context),
          borderRadius: BorderRadius.circular(18),
          child: ListTile(
            leading: Icon(
              Icons.settings_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: const Text('Paramètres du compte'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => AccountSettingsSheet(
                  api: api,
                  user: user,
                  onUpdated: onUpdated,
                  onDeleted: onDeleted,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Material(
          color: _panelSurface(context),
          borderRadius: BorderRadius.circular(18),
          child: ListTile(
            leading: Icon(
              Icons.palette_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: const Text('Apparence et fond d’écran'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => AppearanceSettingsSheet(
                  palette: palette,
                  background: background,
                  darkMode: darkMode,
                  onAppearanceChanged: onAppearanceChanged,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Material(
          color: _panelSurface(context),
          borderRadius: BorderRadius.circular(18),
          child: ListTile(
            leading: Icon(
              Icons.lock_outline_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: const Text('Verrouillage par code PIN'),
            subtitle: const Text(
              'Activer, désactiver ou modifier le code PIN de l’application',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _AppPasscodeSettingsPage(userId: user.id),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        if (networks.any((network) => network.isOwner))
          _CreatorWalletCard(api: api, user: user),
        if (user.role.toUpperCase() == 'ADMIN') ...[
          const SizedBox(height: 8),
          _AdminWithdrawalsCard(api: api, user: user),
        ],
        const SizedBox(height: 20),
        const _SectionHeading(
          title: 'Mes réseaux',
          subtitle: 'Le nombre de personnes qui suivent tes réseaux',
        ),
        const SizedBox(height: 12),
        ...networks
            .where((network) => network.isOwner)
            .map(
              (network) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(network.name),
                  subtitle: Text(
                    '${network.followerCount} abonné${network.followerCount == 1 ? '' : 's'}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Voir les abonnés',
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => _NetworkFollowersSheet(
                        api: api,
                        user: user,
                        network: network,
                      ),
                    ),
                    icon: const Icon(Icons.people_alt_outlined),
                  ),
                ),
              ),
            ),
        if (!networks.any((network) => network.isOwner))
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Crée un réseau pour suivre ses abonnés ici.',
              style: TextStyle(color: _muted),
            ),
          ),
      ],
    );
  }
}

class _CreatorWalletCard extends StatefulWidget {
  const _CreatorWalletCard({required this.api, required this.user});

  final ApiService api;
  final UserSession user;

  @override
  State<_CreatorWalletCard> createState() => _CreatorWalletCardState();
}

class _CreatorWalletCardState extends State<_CreatorWalletCard> {
  CreatorWallet? _wallet;
  bool? _isCreator;
  String? _error;
  bool _loading = true;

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
      final wallet = await widget.api.getCreatorWallet(user: widget.user);
      if (mounted) {
        setState(() {
          _wallet = wallet;
          _isCreator = wallet.isCreator;
        });
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openWallet() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _CreatorWalletPage(api: widget.api, user: widget.user),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_isCreator != true) return const SizedBox.shrink();
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: ListTile(
        leading: Icon(
          Icons.account_balance_wallet_outlined,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: const Text('Mon solde créateur'),
        subtitle: Text(
          _loading
              ? 'Chargement du solde…'
              : _error ??
                    'Retirable : ${_formatCfa(_wallet?.availableBalance ?? 0)} • '
                        'Non retirable : ${_formatCfa(_wallet?.nonWithdrawableBalance ?? 0)}',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: _openWallet,
      ),
    );
  }
}

class _AdminWithdrawalsCard extends StatelessWidget {
  const _AdminWithdrawalsCard({required this.api, required this.user});

  final ApiService api;
  final UserSession user;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: ListTile(
        leading: Icon(
          Icons.admin_panel_settings_outlined,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: const Text('Espace administrateur'),
        subtitle: const Text('Gérer les demandes de retrait'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => _AdminWithdrawalsPage(api: api, user: user),
          ),
        ),
      ),
    );
  }
}

class _CreatorWalletPage extends StatefulWidget {
  const _CreatorWalletPage({required this.api, required this.user});

  final ApiService api;
  final UserSession user;

  @override
  State<_CreatorWalletPage> createState() => _CreatorWalletPageState();
}

class _CreatorWalletPageState extends State<_CreatorWalletPage> {
  CreatorWallet? _wallet;
  String? _error;
  bool _loading = true;
  String? _confirmingPaymentId;
  String? _loadingReceiptId;
  final Set<String> _viewedReceiptIds = {};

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
      final wallet = await widget.api.getCreatorWallet(user: widget.user);
      if (mounted) setState(() => _wallet = wallet);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _requestWithdrawal() async {
    final wallet = _wallet;
    if (wallet == null) return;
    final result = await Navigator.of(context).push<CreatorWithdrawal>(
      MaterialPageRoute<CreatorWithdrawal>(
        builder: (_) => _WithdrawalRequestPage(
          api: widget.api,
          user: widget.user,
          availableBalance: wallet.availableBalance,
        ),
      ),
    );
    if (result == null || !mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Demande de retrait envoyée à l’admin.')),
    );
  }

  Future<void> _confirmManualPayment(PendingManualCouponPayment payment) async {
    if (!payment.receiptAvailable || !_viewedReceiptIds.contains(payment.id)) {
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmer le transfert reçu ?'),
        content: Text(
          'Confirme uniquement après avoir vérifié que ${_formatCfa(payment.amount)} a bien été reçu sur ton numéro Mobile Money.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Pas encore'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Oui, argent reçu'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() {
      _confirmingPaymentId = payment.id;
      _error = null;
    });
    try {
      await widget.api.confirmManualCouponPayment(
        user: widget.user,
        paymentId: payment.id,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Paiement confirmé. Le coupon est débloqué et le montant apparaît dans ton compte comme crédit non retirable.',
          ),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _confirmingPaymentId = null);
    }
  }

  Future<void> _viewManualPaymentReceipt(
    PendingManualCouponPayment payment,
  ) async {
    setState(() {
      _loadingReceiptId = payment.id;
      _error = null;
    });
    try {
      final imageBytes = await widget.api.getManualCouponPaymentReceipt(
        user: widget.user,
        paymentId: payment.id,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: InteractiveViewer(
              child: Image.memory(imageBytes, fit: BoxFit.contain),
            ),
          ),
        ),
      );
      if (mounted) setState(() => _viewedReceiptIds.add(payment.id));
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loadingReceiptId = null);
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'REQUESTED':
        return 'En attente de validation';
      case 'APPROVED':
        return 'Approuvé - versement en attente';
      case 'REJECTED':
        return 'Refusé';
      case 'PAID':
        return 'Payé';
      default:
        return status;
    }
  }

  Widget _transactionTile(CreatorWalletTransaction transaction) {
    final isSale = transaction.type == 'COUPON_SALE';
    final isManualSale = transaction.type == 'MANUAL_COUPON_SALE';
    final isRefund = transaction.type == 'WITHDRAWAL_REFUND';
    final title = isSale || isManualSale
        ? transaction.couponTitle.isEmpty
              ? 'Vente de coupon'
              : transaction.couponTitle
        : isRefund
        ? 'Remboursement de retrait refusé'
        : 'Demande de retrait';
    final details = isSale || isManualSale
        ? 'Acheteur : ${transaction.buyerName.isEmpty ? 'Membre' : transaction.buyerName}'
              '${transaction.networkCode.isEmpty ? '' : ' • Réseau ${transaction.networkCode}'}'
              '${isManualSale ? ' • Crédit non retirable' : ''}'
        : transaction.createdAt;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        child: Icon(
          isSale || isManualSale
              ? Icons.sell_outlined
              : Icons.account_balance_wallet_outlined,
        ),
      ),
      title: Text(title),
      subtitle: Text(details),
      trailing: Text(
        _formatCfa(transaction.amount),
        style: TextStyle(
          color: transaction.amount < 0 ? _muted : Colors.green.shade700,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _withdrawalTile(CreatorWithdrawal withdrawal) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text('Retrait ${_formatCfa(withdrawal.requestedAmount)}'),
        subtitle: Text(
          '${withdrawal.provider == 'tmoney_tg' ? 'TMoney' : 'Flooz'} • ${withdrawal.phoneNumber}\n'
          'Frais ${_formatCfa(withdrawal.feeAmount)} • Net ${_formatCfa(withdrawal.payoutAmount)}',
        ),
        isThreeLine: true,
        trailing: SizedBox(
          width: 100,
          child: Text(
            _statusLabel(withdrawal.status),
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget _pendingManualPaymentTile(PendingManualCouponPayment payment) {
    final provider = payment.provider == 'tmoney_tg' ? 'TMoney' : 'Flooz';
    final receiptViewed = _viewedReceiptIds.contains(payment.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              payment.couponTitle,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Acheteur : ${payment.buyerName.isEmpty ? 'Membre' : payment.buyerName}\n'
              'Numéro payeur : +${payment.buyerPhone}\n'
              '$provider • Référence : ${payment.buyerReference}',
            ),
            const SizedBox(height: 8),
            if (payment.receiptAvailable)
              TextButton.icon(
                onPressed:
                    _loadingReceiptId == null && _confirmingPaymentId == null
                    ? () => _viewManualPaymentReceipt(payment)
                    : null,
                icon: _loadingReceiptId == payment.id
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.receipt_long_outlined),
                label: Text(
                  receiptViewed
                      ? 'Reçu vérifié'
                      : 'Voir le reçu avant de confirmer',
                ),
              )
            else
              const Text(
                'La capture du reçu est manquante; le paiement ne peut pas être confirmé.',
                style: TextStyle(color: Colors.red),
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _formatCfa(payment.amount),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed:
                      payment.receiptAvailable &&
                          receiptViewed &&
                          _confirmingPaymentId == null
                      ? () => _confirmManualPayment(payment)
                      : null,
                  icon: _confirmingPaymentId == payment.id
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded),
                  label: const Text('Confirmer reçu'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wallet = _wallet;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon solde')),
      body: _loading && wallet == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && wallet == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  TextButton(onPressed: _load, child: const Text('Réessayer')),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null)
                    Card(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!),
                      ),
                    ),
                  const _SectionHeading(
                    title: 'Transferts à confirmer',
                    subtitle:
                        'Vérifie la réception sur ton téléphone avant de débloquer un coupon',
                  ),
                  const SizedBox(height: 8),
                  if (wallet?.pendingManualPayments.isEmpty ?? true)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('Aucun transfert signalé à confirmer.'),
                    )
                  else
                    ...wallet!.pendingManualPayments.map(
                      _pendingManualPaymentTile,
                    ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Solde disponible'),
                        const SizedBox(height: 8),
                        Text(
                          _formatCfa(wallet?.availableBalance ?? 0),
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'En attente de retrait : ${_formatCfa(wallet?.reservedBalance ?? 0)}',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Crédits non retirable : ${_formatCfa(wallet?.nonWithdrawableBalance ?? 0)}',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'Les transferts manuels sont envoyés directement au numéro du créateur. Après confirmation, leur montant est aussi affiché dans le compte comme crédit non retirable; il ne peut pas être demandé en retrait. Vérifie le reçu avant de confirmer.',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: (wallet?.availableBalance ?? 0) >= 500
                        ? _requestWithdrawal
                        : null,
                    icon: const Icon(Icons.outbound_rounded),
                    label: const Text('Demander un retrait'),
                  ),
                  const SizedBox(height: 24),
                  const _SectionHeading(
                    title: 'Historique des ventes validées',
                    subtitle: 'Les achats des coupons payants de tes réseaux',
                  ),
                  const SizedBox(height: 8),
                  if (wallet?.transactions.isEmpty ?? true)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('Aucune opération enregistrée.'),
                    )
                  else
                    ...wallet!.transactions.map(_transactionTile),
                  const SizedBox(height: 18),
                  const _SectionHeading(
                    title: 'Mes demandes de retrait',
                    subtitle:
                        'Le montant réservé est libéré si la demande est refusée',
                  ),
                  const SizedBox(height: 8),
                  if (wallet?.withdrawals.isEmpty ?? true)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('Aucune demande de retrait.'),
                    )
                  else
                    ...wallet!.withdrawals.map(_withdrawalTile),
                ],
              ),
            ),
    );
  }
}

class _WithdrawalRequestPage extends StatefulWidget {
  const _WithdrawalRequestPage({
    required this.api,
    required this.user,
    required this.availableBalance,
  });

  final ApiService api;
  final UserSession user;
  final int availableBalance;

  @override
  State<_WithdrawalRequestPage> createState() => _WithdrawalRequestPageState();
}

class _WithdrawalRequestPageState extends State<_WithdrawalRequestPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _phoneController;
  String _provider = 'tmoney_tg';
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController();
    _phoneController = TextEditingController(text: widget.user.phone);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    final amount = int.parse(_amountController.text.trim());
    setState(() => _submitting = true);
    try {
      final withdrawal = await widget.api.requestCreatorWithdrawal(
        user: widget.user,
        amount: amount,
        provider: _provider,
        phoneNumber: _phoneController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(withdrawal);
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = int.tryParse(_amountController.text.trim()) ?? 0;
    final fee = amount >= 500 ? calculateCreatorWithdrawalFee(amount) : 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Demander un retrait')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Solde disponible : ${_formatCfa(widget.availableBalance)}'),
          const SizedBox(height: 16),
          Form(
            key: _formKey,
            child: Column(
              children: [
                TextFormField(
                  controller: _amountController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Montant demandé (FCFA)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (value) {
                    final valueAsInt = int.tryParse((value ?? '').trim());
                    if (valueAsInt == null || valueAsInt < 500) {
                      return 'Le retrait minimum est de 500 FCFA.';
                    }
                    if (valueAsInt > widget.availableBalance) {
                      return 'Le montant dépasse le solde disponible.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _provider,
                  decoration: const InputDecoration(
                    labelText: 'Moyen de retrait',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'tmoney_tg', child: Text('TMoney')),
                    DropdownMenuItem(value: 'moov_tg', child: Text('Flooz')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _provider = value);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Numéro togolais (+228)',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
                    final normalized = digits.startsWith('00')
                        ? digits.substring(2)
                        : digits;
                    if (normalized.length != 11 ||
                        !normalized.startsWith('228')) {
                      return 'Saisissez un numéro complet commençant par 228.';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Frais : 10 % entre 500 et 1 000 FCFA, 15 % entre 1 001 et 4 999 FCFA, puis 10 % à partir de 5 000 FCFA.',
          ),
          if (amount >= 500) ...[
            const SizedBox(height: 8),
            Text(
              'Frais estimés : ${_formatCfa(fee)} • Montant net : ${_formatCfa(amount - fee)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'L’admin doit valider la demande. Le versement réel attend la configuration de l’API de décaissement FeexPay.',
            style: TextStyle(color: _muted),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Envoyer la demande'),
          ),
        ],
      ),
    );
  }
}

class _AdminWithdrawalsPage extends StatefulWidget {
  const _AdminWithdrawalsPage({required this.api, required this.user});

  final ApiService api;
  final UserSession user;

  @override
  State<_AdminWithdrawalsPage> createState() => _AdminWithdrawalsPageState();
}

class _AdminWithdrawalsPageState extends State<_AdminWithdrawalsPage> {
  List<CreatorWithdrawal> _withdrawals = [];
  bool _loading = true;
  String? _error;
  int? _processingId;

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
      final withdrawals = await widget.api.getAdminWithdrawals(
        user: widget.user,
      );
      if (mounted) setState(() => _withdrawals = withdrawals);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _review(CreatorWithdrawal withdrawal, String decision) async {
    final approve = decision == 'APPROVE';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          approve ? 'Approuver la demande ?' : 'Refuser la demande ?',
        ),
        content: Text(
          approve
              ? 'Le montant restera réservé jusqu’à la configuration du décaissement FeexPay. Cette action ne réalise pas le virement.'
              : 'Le montant réservé sera rendu au solde disponible du créateur.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(approve ? 'Approuver' : 'Refuser'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _processingId = withdrawal.id);
    try {
      await widget.api.reviewCreatorWithdrawal(
        user: widget.user,
        withdrawalId: withdrawal.id,
        decision: decision,
      );
      await _load();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _processingId = null);
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'REQUESTED':
        return 'À valider';
      case 'APPROVED':
        return 'Approuvé • attente du décaissement';
      case 'REJECTED':
        return 'Refusé';
      case 'PAID':
        return 'Payé';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Administration • retraits')),
      body: _loading && _withdrawals.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _withdrawals.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  TextButton(onPressed: _load, child: const Text('Réessayer')),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'L’approbation réserve le montant, mais ne réalise pas le virement. Le retrait reste en attente de l’API FeexPay de décaissement.',
                      ),
                    ),
                  ),
                  if (_withdrawals.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(child: Text('Aucune demande de retrait.')),
                    ),
                  ..._withdrawals.map(
                    (withdrawal) => Card(
                      margin: const EdgeInsets.only(top: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              withdrawal.creatorName.isEmpty
                                  ? 'Créateur #${withdrawal.userId}'
                                  : withdrawal.creatorName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Demandé : ${_formatCfa(withdrawal.requestedAmount)} • Frais : ${_formatCfa(withdrawal.feeAmount)} • Net : ${_formatCfa(withdrawal.payoutAmount)}',
                            ),
                            Text(
                              '${withdrawal.provider == 'tmoney_tg' ? 'TMoney' : 'Flooz'} • ${withdrawal.phoneNumber}',
                            ),
                            const SizedBox(height: 4),
                            Text(_statusLabel(withdrawal.status)),
                            if (withdrawal.status == 'REQUESTED') ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  OutlinedButton(
                                    onPressed: _processingId == null
                                        ? () => _review(withdrawal, 'REJECT')
                                        : null,
                                    child: const Text('Refuser'),
                                  ),
                                  FilledButton(
                                    onPressed: _processingId == null
                                        ? () => _review(withdrawal, 'APPROVE')
                                        : null,
                                    child: Text(
                                      _processingId == withdrawal.id
                                          ? 'Traitement…'
                                          : 'Approuver',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _LoginPrompt extends StatelessWidget {
  const _LoginPrompt({required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_person_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: 46,
            ),
            const SizedBox(height: 14),
            const Text(
              'Connecte-toi pour publier',
              style: TextStyle(
                color: _ink,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            const Text(
              'Crée un compte ou connecte-toi pour partager tes coupons.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _muted, height: 1.4),
            ),
            const SizedBox(height: 17),
            FilledButton(
              onPressed: onLogin,
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
              ),
              child: const Text('Aller à mon compte'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({
    required this.title,
    required this.message,
    required this.icon,
    this.backgroundColor = Colors.white,
  });

  final String title;
  final String message;
  final IconData icon;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary, size: 34),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, color: _ink),
          ),
          const SizedBox(height: 5),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            color: Color(0xFFD27A36),
            size: 34,
          ),
          const SizedBox(height: 10),
          const Text(
            'Connexion à l’API impossible',
            style: TextStyle(color: _ink, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Réessayer'),
          ),
        ],
      ),
    );
  }
}

class _ResponsiblePlayNote extends StatelessWidget {
  const _ResponsiblePlayNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF0ED),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: _muted, size: 17),
          SizedBox(width: 9),
          Expanded(
            child: Text(
              'Réservé aux adultes. Les paris comportent des risques : jouez de façon responsable.',
              style: TextStyle(color: _muted, fontSize: 11, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

bool _isFree(String price) {
  final normalized = price.trim().toLowerCase();
  return normalized.isEmpty ||
      normalized.contains('gratuit') ||
      normalized == '0' ||
      normalized.startsWith('0 ');
}

String _shortCode(String code) {
  if (code.length <= 12) return code;
  return '${code.substring(0, 9)}…';
}
