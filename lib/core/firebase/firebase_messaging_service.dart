import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../storage/app_storage.dart';
import 'firestore_storefront_service.dart';

/// Top-level FCM background handler required on Android/iOS isolate wakeups.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await initializeResetFirebase();
}

/// Registers [firebaseMessagingBackgroundHandler] safely once Firebase is ready.
void registerFirebaseBackgroundMessaging() {
  if (Firebase.apps.isEmpty || kIsWeb) {
    return;
  }
  try {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  } catch (e) {
    debugPrint('FCM background handler registration skipped: $e');
  }
}

/// Manages Firebase Cloud Messaging permissions, token sync, and order deep-links.
///
/// Degrades safely when Firebase is uninitialized (tests / unsupported targets).
class FirebaseMessagingService {
  FirebaseMessagingService({
    required ApiClient apiClient,
    required AppStorage storage,
    FirebaseMessaging? messaging,
    bool? isAvailableOverride,
    Future<String?> Function()? tokenFetcherOverride,
    String Function()? platformResolver,
  })  : _apiClient = apiClient,
        _storage = storage,
        _overrideMessaging = messaging,
        _isAvailableOverride = isAvailableOverride,
        _tokenFetcherOverride = tokenFetcherOverride,
        _platformResolver = platformResolver;

  static const String _definedWebVapidKey = String.fromEnvironment(
    'FIREBASE_VAPID_KEY',
    defaultValue: '',
  );

  final ApiClient _apiClient;
  final AppStorage _storage;
  final FirebaseMessaging? _overrideMessaging;
  final bool? _isAvailableOverride;
  final Future<String?> Function()? _tokenFetcherOverride;
  final String Function()? _platformResolver;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;

  void Function(RemoteMessage message)? _onForegroundMessage;
  void Function(String orderNumber)? _onOpenOrder;
  bool _initialized = false;
  String? _lastSyncedToken;
  String? _lastSyncedAuthToken;

  bool get isAvailable =>
      _isAvailableOverride ??
      (_overrideMessaging != null || Firebase.apps.isNotEmpty);

  FirebaseMessaging? get _messaging {
    if (_overrideMessaging != null) {
      return _overrideMessaging;
    }
    if (Firebase.apps.isEmpty) {
      return null;
    }
    return FirebaseMessaging.instance;
  }

  static String resolvePlatform() {
    if (kIsWeb) {
      return 'web';
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'web';
    }
  }

  static String? extractOrderNumber(RemoteMessage message) {
    final direct = message.data['order_number']?.toString().trim();
    if (direct != null && direct.isNotEmpty) {
      return direct;
    }
    final camel = message.data['orderNumber']?.toString().trim();
    if (camel != null && camel.isNotEmpty) {
      return camel;
    }
    return null;
  }

  Future<void> initialize({
    void Function(RemoteMessage message)? onForegroundMessage,
    void Function(String orderNumber)? onOpenOrder,
  }) async {
    _onForegroundMessage = onForegroundMessage ?? _onForegroundMessage;
    _onOpenOrder = onOpenOrder ?? _onOpenOrder;

    if (!isAvailable || _initialized) {
      return;
    }
    _initialized = true;

    final messaging = _messaging;
    if (messaging == null) {
      return;
    }

    try {
      if (kIsWeb) {
        final supported = await messaging.isSupported();
        if (!supported) {
          return;
        }
      } else if (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS &&
          defaultTargetPlatform != TargetPlatform.macOS) {
        return;
      }

      if (!kIsWeb) {
        await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }

      // FCM registration tokens (HTTP v1 target) still use getToken/onTokenRefresh.
      // ignore: deprecated_member_use
      _tokenRefreshSub ??= messaging.onTokenRefresh.listen(
        (newToken) {
          unawaited(_syncProvidedTokenIfAuthenticated(newToken));
        },
        onError: (Object error) {
          debugPrint('FCM token refresh warning: $error');
        },
      );

      _foregroundSub ??= FirebaseMessaging.onMessage.listen((message) {
        _onForegroundMessage?.call(message);
      });

      _openedAppSub ??= FirebaseMessaging.onMessageOpenedApp.listen((message) {
        _dispatchOrderTap(message);
      });

      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _dispatchOrderTap(initialMessage);
      }
    } catch (e) {
      debugPrint('FirebaseMessaging initialization skipped: $e');
    }
  }

  Future<void> syncTokenIfAuthenticated({String? deviceName}) async {
    final authToken = _storage.getAuthToken();
    if (authToken == null || authToken.isEmpty || !isAvailable) {
      return;
    }

    try {
      final token = await _fetchCurrentToken();
      if (token == null || token.trim().isEmpty) {
        return;
      }
      await _syncProvidedTokenIfAuthenticated(
        token,
        deviceName: deviceName,
      );
    } catch (e) {
      debugPrint('FCM token sync skipped: $e');
    }
  }

  Future<void> unregisterCurrentToken() async {
    final savedToken = _storage.getFcmToken();
    final authToken = _storage.getAuthToken();
    try {
      if (savedToken != null &&
          savedToken.isNotEmpty &&
          authToken != null &&
          authToken.isNotEmpty) {
        await _apiClient.removeFcmToken(savedToken);
      }
    } catch (e) {
      debugPrint('FCM token removal skipped: $e');
    } finally {
      _lastSyncedToken = null;
      _lastSyncedAuthToken = null;
      await _storage.setFcmToken(null);
    }
  }

  Future<String?> _fetchCurrentToken() async {
    if (_tokenFetcherOverride != null) {
      return _tokenFetcherOverride();
    }
    final messaging = _messaging;
    if (messaging == null) {
      return null;
    }
    if (kIsWeb) {
      final supported = await messaging.isSupported();
      if (!supported) {
        return null;
      }
      final vapid = _definedWebVapidKey.trim();
      if (vapid.isEmpty) {
        return null;
      }
      // ignore: deprecated_member_use
      return messaging.getToken(vapidKey: vapid);
    }
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS) {
      return null;
    }
    // ignore: deprecated_member_use
    return messaging.getToken();
  }

  Future<void> _syncProvidedTokenIfAuthenticated(
    String rawToken, {
    String? deviceName,
  }) async {
    final authToken = _storage.getAuthToken();
    final token = rawToken.trim();
    if (authToken == null || authToken.isEmpty || token.isEmpty) {
      return;
    }
    if (_lastSyncedToken == token && _lastSyncedAuthToken == authToken) {
      return;
    }

    final platform = _platformResolver?.call() ?? resolvePlatform();
    try {
      await _apiClient.registerFcmToken(
        token: token,
        platform: platform,
        deviceName: deviceName ?? 'reset-$platform',
      );
      _lastSyncedToken = token;
      _lastSyncedAuthToken = authToken;
      await _storage.setFcmToken(token);
    } catch (e) {
      debugPrint('FCM backend registration skipped: $e');
    }
  }

  void _dispatchOrderTap(RemoteMessage message) {
    final orderNumber = extractOrderNumber(message);
    if (orderNumber != null) {
      _onOpenOrder?.call(orderNumber);
    }
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    _foregroundSub?.cancel();
    _foregroundSub = null;
    _openedAppSub?.cancel();
    _openedAppSub = null;
  }
}
