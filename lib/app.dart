import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/api/api_client.dart';
import 'core/firebase/firebase_auth_service.dart';
import 'core/firebase/firebase_messaging_service.dart';
import 'core/firebase/firebase_remote_config_service.dart';
import 'core/firebase/firestore_storefront_service.dart';
import 'core/storage/app_storage.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_tokens.dart';
import 'providers/app_navigation_provider.dart';
import 'providers/app_settings_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/bootstrap_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/wishlist_provider.dart';
import 'screens/account/order_detail_screen.dart';
import 'screens/shell/main_shell.dart';

class ResetStoreApp extends StatefulWidget {
  const ResetStoreApp({
    super.key,
    required this.storage,
    required this.apiClient,
    this.autoInitialize = true,
    this.firebaseAuthService,
    this.firebaseMessagingService,
    this.firebaseRemoteConfigService,
    this.firestoreStorefrontService,
  });

  final AppStorage storage;
  final ApiClient apiClient;
  final bool autoInitialize;
  final FirebaseAuthService? firebaseAuthService;
  final FirebaseMessagingService? firebaseMessagingService;
  final FirebaseRemoteConfigService? firebaseRemoteConfigService;
  final FirestoreStorefrontService? firestoreStorefrontService;

  @override
  State<ResetStoreApp> createState() => _ResetStoreAppState();
}

class _ResetStoreAppState extends State<ResetStoreApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  late final FirestoreStorefrontService _firestoreService;
  late final FirebaseAuthService _firebaseAuthService;
  late final FirebaseRemoteConfigService _remoteConfigService;
  late final FirebaseMessagingService _messagingService;

  @override
  void initState() {
    super.initState();
    _firestoreService =
        widget.firestoreStorefrontService ?? FirestoreStorefrontService();
    _firebaseAuthService = widget.firebaseAuthService ?? FirebaseAuthService();
    _remoteConfigService =
        widget.firebaseRemoteConfigService ?? FirebaseRemoteConfigService();
    _messagingService = widget.firebaseMessagingService ??
        FirebaseMessagingService(
          apiClient: widget.apiClient,
          storage: widget.storage,
        );
  }

  @override
  void dispose() {
    if (widget.firebaseMessagingService == null) {
      _messagingService.dispose();
    }
    if (widget.firebaseRemoteConfigService == null) {
      _remoteConfigService.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppStorage>.value(value: widget.storage),
        Provider<ApiClient>.value(value: widget.apiClient),
        Provider<FirestoreStorefrontService>.value(value: _firestoreService),
        Provider<FirebaseAuthService>.value(value: _firebaseAuthService),
        Provider<FirebaseRemoteConfigService>.value(
          value: _remoteConfigService,
        ),
        Provider<FirebaseMessagingService>.value(value: _messagingService),
        ChangeNotifierProvider<AppNavigationProvider>(
          create: (_) => AppNavigationProvider(),
        ),
        ChangeNotifierProvider<AppSettingsProvider>(
          create: (_) => AppSettingsProvider(widget.storage),
        ),
        ChangeNotifierProvider<BootstrapProvider>(
          create: (_) => BootstrapProvider(
            widget.apiClient,
            firestoreService: _firestoreService,
            remoteConfigService: _remoteConfigService,
          ),
        ),
        ChangeNotifierProvider<CartProvider>(
          create: (_) => CartProvider(widget.apiClient),
        ),
        ChangeNotifierProvider<WishlistProvider>(
          create: (_) => WishlistProvider(widget.apiClient),
        ),
        ChangeNotifierProvider<AuthProvider>(
          create: (ctx) {
            final auth = AuthProvider(
              apiClient: widget.apiClient,
              storage: widget.storage,
              cartProvider: ctx.read<CartProvider>(),
              wishlistProvider: ctx.read<WishlistProvider>(),
              firebaseAuthService: _firebaseAuthService,
              onBeforeLogout: () => _messagingService.unregisterCurrentToken(),
              onAuthSessionChanged: (user) async {
                if (user != null) {
                  await _messagingService.syncTokenIfAuthenticated();
                }
              },
            );
            final settings = ctx.read<AppSettingsProvider>();
            widget.apiClient.attachContext(
              localeResolver: () => settings.locale,
              currencyResolver: () => settings.currency,
              baseUrlResolver: () => settings.customBaseUrl,
              onUnauthorized: () => auth.handleUnauthorized(),
            );
            return auth;
          },
        ),
      ],
      child: _ResetMaterialApp(
        autoInitialize: widget.autoInitialize,
        navigatorKey: _navigatorKey,
        scaffoldMessengerKey: _scaffoldMessengerKey,
        messagingService: _messagingService,
        firestoreService: _firestoreService,
      ),
    );
  }
}

class _ResetMaterialApp extends StatefulWidget {
  const _ResetMaterialApp({
    required this.autoInitialize,
    required this.navigatorKey,
    required this.scaffoldMessengerKey,
    required this.messagingService,
    required this.firestoreService,
  });

  final bool autoInitialize;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey;
  final FirebaseMessagingService messagingService;
  final FirestoreStorefrontService firestoreService;

  @override
  State<_ResetMaterialApp> createState() => _ResetMaterialAppState();
}

class _ResetMaterialAppState extends State<_ResetMaterialApp>
    with WidgetsBindingObserver {
  String? _pendingOrderNavigation;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.autoInitialize) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _initializeApp());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        widget.autoInitialize &&
        mounted) {
      unawaited(context.read<CartProvider>().refreshCart(silent: true));
    }
  }

  Future<void> _initializeApp() async {
    final bootstrap = context.read<BootstrapProvider>();
    final auth = context.read<AuthProvider>();
    final cart = context.read<CartProvider>();

    unawaited(
      widget.messagingService.initialize(
        onForegroundMessage: _handleForegroundMessage,
        onOpenOrder: _openOrderDetail,
      ),
    );

    final res = await bootstrap.loadBootstrap();
    if (!mounted) {
      return;
    }
    final postBootstrapTasks = <Future<void>>[];
    if (res != null) {
      auth.hydrateFromBootstrap(res.user);
      if (res.cart != null) {
        cart.hydrateFromPayload(res.cart);
      } else {
        postBootstrapTasks.add(cart.refreshCart(silent: true));
      }
      postBootstrapTasks.add(auth.init(skipUserRefresh: res.user != null));
    } else {
      postBootstrapTasks.add(auth.init());
    }

    if (postBootstrapTasks.isNotEmpty) {
      await Future.wait(postBootstrapTasks);
    }

    if (_pendingOrderNavigation != null && mounted) {
      final orderNumber = _pendingOrderNavigation!;
      _pendingOrderNavigation = null;
      _openOrderDetail(orderNumber);
    }
  }

  void _handleForegroundMessage(RemoteMessage message) {
    if (!mounted) {
      return;
    }
    final settings = context.read<AppSettingsProvider>();
    final strings = settings.strings;
    final messenger = widget.scaffoldMessengerKey.currentState;
    if (messenger == null) {
      return;
    }

    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        strings.get('fcm_order_update_title');
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        '';
    final orderNumber = FirebaseMessagingService.extractOrderNumber(message);

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.onyxBlack,
          duration: const Duration(seconds: 6),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.displayStyle(
                  locale: settings.locale,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.boneWhite,
                ),
              ),
              if (body.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.bodyStyle(
                    locale: settings.locale,
                    fontSize: 12,
                    color: AppColors.neutralMuted,
                  ),
                ),
              ],
            ],
          ),
          action: orderNumber == null
              ? null
              : SnackBarAction(
                  label: strings.get('fcm_view_order'),
                  textColor: AppColors.terracotta,
                  onPressed: () => _openOrderDetail(orderNumber),
                ),
        ),
      );
  }

  void _openOrderDetail(String orderNumber) {
    final nav = widget.navigatorKey.currentState;
    if (nav == null) {
      _pendingOrderNavigation = orderNumber;
      return;
    }
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => OrderDetailScreen(
          orderNumber: orderNumber,
          firestoreService: widget.firestoreService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettingsProvider>();

    return MaterialApp(
      navigatorKey: widget.navigatorKey,
      scaffoldMessengerKey: widget.scaffoldMessengerKey,
      title: 'RESET',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: AppTheme.build(
        brightness: Brightness.light,
        locale: settings.locale,
      ),
      darkTheme: AppTheme.build(
        brightness: Brightness.dark,
        locale: settings.locale,
      ),
      home: const MainShell(),
    );
  }
}
