import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:reset_store/core/api/api_client.dart';
import 'package:reset_store/core/api/api_exceptions.dart';
import 'package:reset_store/core/firebase/firebase_auth_service.dart';
import 'package:reset_store/core/firebase/firebase_messaging_service.dart';
import 'package:reset_store/core/firebase/firebase_remote_config_service.dart';
import 'package:reset_store/core/firebase/firestore_storefront_service.dart';
import 'package:reset_store/core/storage/app_storage.dart';
import 'package:reset_store/core/theme/app_tokens.dart';
import 'package:reset_store/firebase_options.dart';
import 'package:reset_store/models/auth_account_models.dart';
import 'package:reset_store/models/order_payment_models.dart';
import 'package:reset_store/providers/auth_provider.dart';
import 'package:reset_store/providers/bootstrap_provider.dart';
import 'test_helpers.dart';

class _FakeFirebaseAuthService extends FirebaseAuthService {
  _FakeFirebaseAuthService({
    this.signInException,
    this.idTokenValue = 'firebase-id-token-123',
  });

  FirebaseAuthException? signInException;
  FirebaseAuthException? createException;
  String? idTokenValue;

  int signInCalls = 0;
  int createCalls = 0;
  int deleteCalls = 0;
  int signOutCalls = 0;
  int resetEmailCalls = 0;
  int googleSignInCalls = 0;
  String? lastResetEmail;
  String? lastDisplayName;
  bool cancelGoogleSignIn = false;
  FirebaseAuthUserSession googleSession = const FirebaseAuthUserSession(
    uid: 'fb_google_1',
    email: 'google.user@reset.store',
    displayName: 'Sokha Google',
    idToken: 'google-firebase-token-xyz',
  );

  @override
  bool get isAvailable => true;

  @override
  Future<FirebaseAuthUserSession?> signInWithEmailAndPassword(
    String email,
    String password,
  ) async {
    signInCalls += 1;
    if (signInException != null) {
      throw signInException!;
    }
    return FirebaseAuthUserSession(
      uid: 'fb_uid_1',
      email: email,
      displayName: 'Dara',
    );
  }

  @override
  Future<FirebaseAuthUserSession?> createUserWithEmailAndPassword(
    String email,
    String password, {
    String? displayName,
  }) async {
    createCalls += 1;
    lastDisplayName = displayName;
    if (createException != null) {
      throw createException!;
    }
    return FirebaseAuthUserSession(
      uid: 'fb_uid_new',
      email: email,
      displayName: displayName,
    );
  }

  @override
  Future<String?> getIdToken({bool forceRefresh = false}) async => idTokenValue;

  @override
  Future<void> deleteCurrentUser() async {
    deleteCalls += 1;
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    resetEmailCalls += 1;
    lastResetEmail = email;
  }

  @override
  Future<FirebaseAuthUserSession?> signInWithGoogle() async {
    googleSignInCalls += 1;
    if (cancelGoogleSignIn) {
      return null;
    }
    idTokenValue = googleSession.idToken ?? idTokenValue;
    return googleSession;
  }

  @override
  Future<void> signOut() async {
    signOutCalls += 1;
  }
}

Map<String, dynamic> _authPayload({
  String? firebaseUid = 'fb_uid_1',
  String email = 'dara@reset.store',
}) {
  return <String, dynamic>{
    'token': 'rst_bearer_token',
    'token_type': 'Bearer',
    'expires_at': null,
    'user': <String, dynamic>{
      'id': 7,
      'name': 'Dara',
      'email': email,
      'phone': '012345678',
      'role': 'customer',
      'email_verified_at': null,
      'created_at': '2026-12-06T00:00:00Z',
      if (firebaseUid != null) 'firebase_uid': firebaseUid,
    },
    'cart': <String, dynamic>{
      'currency': 'KHR',
      'exchange_rate': 4100,
      'province': 'Phnom Penh',
      'shipping_method': 'standard',
      'subtotal_cents': 0,
      'formatted_subtotal': '0 ៛',
      'discount_cents': 0,
      'formatted_discount': '0 ៛',
      'shipping_fee_cents': 0,
      'formatted_shipping': '0 ៛',
      'total_cents': 0,
      'formatted_total': '0 ៛',
      'converted_total': 0.0,
      'free_shipping_threshold_cents': 200000,
      'formatted_free_shipping_threshold': '200,000 ៛',
      'free_shipping_qualified': false,
      'free_shipping_remaining_cents': 200000,
      'free_shipping_remaining_formatted': '200,000 ៛',
      'free_shipping_progress_percent': 0,
      'cart_token': null,
      'item_count': 0,
      'items': const <dynamic>[],
    },
  };
}

Map<String, dynamic> _bootstrapPayload() {
  return <String, dynamic>{
    'app': <String, dynamic>{
      'name': 'RESET Store',
      'tagline': 'Start Fresh',
      'currency': 'KHR',
      'locale': 'en',
    },
    'settings': <String, dynamic>{
      'store_name': 'RESET Store',
      'exchange_rate': 4100,
      'free_shipping_threshold': 200000,
      'formatted_free_shipping_threshold': '200,000 ៛',
      'announcement_banner': 'Laravel Default Banner',
      'announcement_banner_en': 'Laravel Default Banner EN',
      'announcement_banner_km': 'ផ្ទាំង Laravel លំនាំដើម',
      'bakong_mock': true,
      'provinces': <String>['Phnom Penh'],
    },
    'categories': const <dynamic>[],
    'size_guide': <String, dynamic>{
      'title': 'Size Guide',
      'subtitle': 'Flat measurements',
      'fit_note_title': 'Fit',
      'fit_note_body': 'Relaxed',
      'tip': 'True to size',
      'tables': const <dynamic>[],
      'how_to_measure_title': 'Measure',
      'how_to_measure': const <dynamic>[],
    },
    'pages': const <dynamic>[],
    'user': null,
    'cart': null,
  };
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('DefaultFirebaseOptions targets reset-store-ecommerce project', () {
    expect(DefaultFirebaseOptions.web.projectId, 'reset-store-ecommerce');
    expect(DefaultFirebaseOptions.android.projectId, 'reset-store-ecommerce');
    expect(DefaultFirebaseOptions.ios.projectId, 'reset-store-ecommerce');
    expect(
      DefaultFirebaseOptions.ios.iosBundleId,
      'store.reset.resetStore',
    );
  });

  test(
      'All Firebase services degrade safely when Firebase is uninitialized',
      () async {
    expect(Firebase.apps, isEmpty);

    final firestore = FirestoreStorefrontService();
    expect(firestore.isAvailable, isFalse);
    expect(await firestore.fetchCategories(), isEmpty);
    expect(await firestore.watchPublicSettings().toList(), isEmpty);
    expect(await firestore.watchPublishedProducts().toList(), isEmpty);
    expect(await firestore.watchApprovedReviews(1).toList(), isEmpty);
    expect(await firestore.watchCustomerOrders('uid-1').toList(), isEmpty);
    expect(await firestore.watchOrderByNumber('RST-2026-00001').toList(), isEmpty);

    final authService = FirebaseAuthService();
    expect(authService.isAvailable, isFalse);
    expect(authService.currentUid, isNull);
    expect(authService.currentEmail, isNull);
    expect(
      await authService.signInWithEmailAndPassword('a@b.com', 'password'),
      isNull,
    );
    expect(
      await authService.createUserWithEmailAndPassword('a@b.com', 'password'),
      isNull,
    );
    expect(await authService.signInWithGoogle(), isNull);
    expect(await authService.getIdToken(), isNull);
    await authService.sendPasswordResetEmail('a@b.com');
    await authService.deleteCurrentUser();
    await authService.signOut();

    final remoteConfig = FirebaseRemoteConfigService();
    expect(remoteConfig.isAvailable, isFalse);
    await remoteConfig.initialize();
    expect(remoteConfig.promoBannerEnabled, isTrue);
    expect(
      remoteConfig.promoBannerEn,
      FirebaseRemoteConfigService.defaultPromoBannerEn,
    );
    expect(
      remoteConfig.promoBannerKm,
      FirebaseRemoteConfigService.defaultPromoBannerKm,
    );
    expect(remoteConfig.promoBannerBgHex, '#111111');
    expect(remoteConfig.hasRemotePromoBannerEn, isFalse);

    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((_) async => jsonMockResponse(<String, dynamic>{})),
    );
    final messaging = FirebaseMessagingService(
      apiClient: apiClient,
      storage: storage,
    );
    expect(messaging.isAvailable, isFalse);
    await messaging.initialize();
    await messaging.syncTokenIfAuthenticated();
    await messaging.unregisterCurrentToken();
    messaging.dispose();
  });

  test('UserDto parses optional firebase_uid and serializes safely', () {
    final withUid = UserDto.fromJson(<String, dynamic>{
      'id': 1,
      'name': 'Dara',
      'email': 'dara@reset.store',
      'phone': '012345678',
      'role': 'customer',
      'email_verified_at': null,
      'created_at': '2026-12-06T00:00:00Z',
      'firebase_uid': 'fb_uid_999',
    });
    expect(withUid.firebaseUid, 'fb_uid_999');
    expect(withUid.toJson()['firebase_uid'], 'fb_uid_999');

    final withoutUid = UserDto.fromJson(<String, dynamic>{
      'id': 2,
      'name': 'Sokha',
      'email': 'sokha@reset.store',
      'phone': null,
      'role': 'customer',
      'email_verified_at': null,
      'created_at': '2026-12-06T00:00:00Z',
    });
    expect(withoutUid.firebaseUid, isNull);
    expect(withoutUid.toJson()['firebase_uid'], isNull);
  });

  test(
      'OrderSummaryDto and OrderDetailDto merge Firestore live tracking snapshots accurately',
      () {
    final detail = OrderDetailDto.fromJson(<String, dynamic>{
      'id': 55,
      'number': 'RST-2026-00055',
      'status': 'pending_payment',
      'status_label': 'Pending Payment',
      'status_color': 'warning',
      'currency': 'KHR',
      'exchange_rate': 4100,
      'subtotal_cents': 120000,
      'formatted_subtotal': '120,000 ៛',
      'discount_cents': 0,
      'formatted_discount': '0 ៛',
      'discount_code': null,
      'shipping_fee_cents': 0,
      'formatted_shipping': '0 ៛',
      'shipping_method': 'standard',
      'total_cents': 120000,
      'formatted_total': '120,000 ៛',
      'total_charged_currency_amount': 120000,
      'formatted_charged_total': '120,000 ៛',
      'equivalent_khr_amount': 120000,
      'formatted_equivalent_khr': '120,000 ៛',
      'equivalent_usd_amount': 29.27,
      'formatted_equivalent_usd': '\$29.27',
      'items_count': 1,
      'preview_item_names': const <String>['RESET Tee'],
      'can_pay_now': true,
      'created_at': '2026-12-06T09:00:00Z',
      'formatted_created_at': 'Dec 06, 2026',
      'paid_at': null,
      'email': 'dara@reset.store',
      'phone': '012345678',
      'shipping_address': <String, dynamic>{
        'name': 'Dara',
        'full_name': 'Dara',
        'first_name': 'Dara',
        'last_name': '',
        'phone': '012345678',
        'province': 'Phnom Penh',
        'street_address': 'St 178',
      },
      'billing_address': <String, dynamic>{
        'name': 'Dara',
        'full_name': 'Dara',
        'first_name': 'Dara',
        'last_name': '',
        'phone': '012345678',
        'province': 'Phnom Penh',
        'street_address': 'St 178',
      },
      'tracking_number': null,
      'shipping_carrier': null,
      'customer_notes': null,
      'shipped_at': null,
      'delivered_at': null,
      'cancelled_at': null,
      'items': const <dynamic>[],
      'latest_payment': null,
      'status_timeline': const <dynamic>[],
    });

    final updated = detail.mergeFirestoreSnapshot(<String, dynamic>{
      'status': 'shipped',
      'shipping_carrier': 'J&T Express',
      'tracking_number': 'JT-2026-KH',
      'paid_at': '2026-12-06T09:05:00Z',
      'shipped_at': '2026-12-06T12:00:00Z',
      'updated_at': '2026-12-06T12:00:00Z',
    }, locale: 'en');

    expect(updated.status, 'shipped');
    expect(updated.statusLabel, 'Shipped / In Transit');
    expect(updated.statusColor, 'primary');
    expect(updated.canPayNow, isFalse);
    expect(updated.shippingCarrier, 'J&T Express');
    expect(updated.trackingNumber, 'JT-2026-KH');
    expect(updated.statusTimeline, hasLength(5));
    expect(updated.statusTimeline[0].completed, isTrue);
    expect(updated.statusTimeline[1].completed, isTrue);
    expect(updated.statusTimeline[2].completed, isTrue);
    expect(updated.statusTimeline[3].active, isTrue);
    expect(updated.statusTimeline[4].completed, isFalse);
  });

  group('AuthProvider Firebase Auth orchestration', () {
    test('login uses Firebase idToken via /api/v1/auth/firebase-login and triggers session hook',
        () async {
      final storage = await AppStorage.create();
      final fakeAuth = _FakeFirebaseAuthService(idTokenValue: 'fb_jwt_abc');
      final sessionEvents = <UserDto?>[];
      final paths = <String>[];

      final apiClient = ApiClient(
        storage: storage,
        httpClient: MockClient((request) async {
          paths.add(request.url.path);
          if (request.url.path == '/api/v1/auth/firebase-login') {
            return jsonMockResponse(_authPayload(firebaseUid: 'fb_uid_1'));
          }
          return jsonMockResponse(<String, dynamic>{}, 404);
        }),
      );

      final provider = AuthProvider(
        apiClient: apiClient,
        storage: storage,
        firebaseAuthService: fakeAuth,
        onAuthSessionChanged: (user) async => sessionEvents.add(user),
      );

      final res = await provider.login(
        email: 'dara@reset.store',
        password: 'password123',
      );

      expect(fakeAuth.signInCalls, 1);
      expect(paths, <String>['/api/v1/auth/firebase-login']);
      expect(res.user.firebaseUid, 'fb_uid_1');
      expect(provider.isAuthenticated, isTrue);
      expect(sessionEvents.single?.firebaseUid, 'fb_uid_1');
    });

    test(
        'login falls back cleanly to Laravel /api/v1/auth/login on Firebase user-not-found and surfaces crisp error when both fail',
        () async {
      final storage = await AppStorage.create();
      final fakeAuth = _FakeFirebaseAuthService(
        signInException: FirebaseAuthException(code: 'user-not-found'),
      );
      var allowLaravelLogin = true;

      final apiClient = ApiClient(
        storage: storage,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            if (!allowLaravelLogin) {
              return jsonMockResponse(<String, dynamic>{
                'message': 'These credentials do not match our records.',
                'errors': <String, dynamic>{
                  'email': <String>['These credentials do not match our records.'],
                },
              }, 422);
            }
            return jsonMockResponse(_authPayload(firebaseUid: null));
          }
          if (request.url.path == '/api/v1/auth/firebase-login') {
            return jsonMockResponse(_authPayload(firebaseUid: 'fb_uid_new'));
          }
          return jsonMockResponse(<String, dynamic>{}, 404);
        }),
      );

      final provider = AuthProvider(
        apiClient: apiClient,
        storage: storage,
        firebaseAuthService: fakeAuth,
      );

      final res = await provider.login(
        email: 'legacy@reset.store',
        password: 'password123',
      );
      expect(res.user.email, 'dara@reset.store');
      expect(provider.isAuthenticated, isTrue);
      // Wait briefly for best-effort background linking
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeAuth.createCalls, 1);

      // Now test wrong password on both Firebase (invalid-credential) and Laravel
      allowLaravelLogin = false;
      fakeAuth.signInException =
          FirebaseAuthException(code: 'invalid-credential');
      await expectLater(
        () => provider.login(email: 'legacy@reset.store', password: 'wrong'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having(
                (e) => e.message,
                'message',
                isNot(contains('firebase_auth')),
              ),
        ),
      );
    });

    test(
        'register creates Firebase user, attaches firebase_id_token, and rolls back Firebase user if Laravel rejects 422',
        () async {
      final storage = await AppStorage.create();
      final fakeAuth = _FakeFirebaseAuthService(idTokenValue: 'reg_jwt_123');
      var rejectLaravel = true;
      String? capturedBody;

      final apiClient = ApiClient(
        storage: storage,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/register') {
            capturedBody = request.body;
            if (rejectLaravel) {
              return jsonMockResponse(<String, dynamic>{
                'message': 'The phone field format is invalid.',
                'errors': <String, dynamic>{
                  'phone': <String>['The phone field format is invalid.'],
                },
              }, 422);
            }
            return jsonMockResponse(_authPayload(firebaseUid: 'fb_uid_new'), 201);
          }
          return jsonMockResponse(<String, dynamic>{}, 404);
        }),
      );

      final provider = AuthProvider(
        apiClient: apiClient,
        storage: storage,
        firebaseAuthService: fakeAuth,
      );

      const req = RegisterRequest(
        name: 'Dara',
        email: 'dara@reset.store',
        phone: 'invalid',
        password: 'password123',
        passwordConfirmation: 'password123',
      );

      await expectLater(
        () => provider.register(req),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 422)),
      );
      expect(fakeAuth.createCalls, 1);
      expect(fakeAuth.deleteCalls, 1);
      expect(capturedBody, contains('"firebase_id_token":"reg_jwt_123"'));

      rejectLaravel = false;
      final success = await provider.register(req);
      expect(success.user.firebaseUid, 'fb_uid_new');
      expect(fakeAuth.deleteCalls, 1);

      // Verify Firebase email-already-in-use maps cleanly without raw codes
      fakeAuth.createException =
          FirebaseAuthException(code: 'email-already-in-use');
      await expectLater(
        () => provider.register(req),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having(
                (e) => e.fieldError('email'),
                'fieldError(email)',
                'An account with this email already exists.',
              )
              .having(
                (e) => e.message,
                'message',
                isNot(contains('firebase_auth')),
              ),
        ),
      );
    });

    test('forgotPassword and logout coordinate Firebase Auth and pre-logout hook',
        () async {
      final storage = await AppStorage.create();
      await storage.setAuthToken('rst_bearer_token');
      await storage.setUserJson(<String, dynamic>{
        'id': 7,
        'name': 'Dara',
        'email': 'dara@reset.store',
        'phone': '012345678',
        'role': 'customer',
        'email_verified_at': null,
        'created_at': '2026-12-06T00:00:00Z',
        'firebase_uid': 'fb_uid_1',
      });

      final fakeAuth = _FakeFirebaseAuthService();
      final orderOfOps = <String>[];
      final apiClient = ApiClient(
        storage: storage,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/forgot-password') {
            return jsonMockResponse(<String, dynamic>{
              'message': 'Password reset link sent.',
              'status': 'passwords.sent',
            });
          }
          if (request.url.path == '/api/v1/auth/logout') {
            orderOfOps.add(
              'laravel-logout:${request.headers['Authorization'] ?? 'none'}',
            );
            return jsonMockResponse(<String, dynamic>{'message': 'Logged out'});
          }
          return jsonMockResponse(<String, dynamic>{}, 404);
        }),
      );

      final provider = AuthProvider(
        apiClient: apiClient,
        storage: storage,
        firebaseAuthService: fakeAuth,
        onBeforeLogout: () async {
          orderOfOps.add('before-logout:${storage.getAuthToken() ?? 'none'}');
        },
        onAuthSessionChanged: (user) async {
          orderOfOps.add('session:${user == null ? 'signed-out' : 'signed-in'}');
        },
      );

      final resetRes = await provider.forgotPassword('dara@reset.store');
      expect(resetRes.message, 'Password reset link sent.');
      expect(fakeAuth.resetEmailCalls, 1);
      expect(fakeAuth.lastResetEmail, 'dara@reset.store');

      await provider.logout();
      expect(fakeAuth.signOutCalls, 1);
      expect(provider.isAuthenticated, isFalse);
      expect(orderOfOps, <String>[
        'before-logout:rst_bearer_token',
        'laravel-logout:Bearer rst_bearer_token',
        'session:signed-out',
      ]);
    });
  });

  test('FirebaseMessagingService syncs when authenticated and unregisters cleanly',
      () async {
    final storage = await AppStorage.create();
    final requests = <String>[];
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        requests.add('${request.method} ${request.url.path}:${request.body}');
        return jsonMockResponse(<String, dynamic>{'ok': true});
      }),
    );

    final messaging = FirebaseMessagingService(
      apiClient: apiClient,
      storage: storage,
      isAvailableOverride: true,
      tokenFetcherOverride: () async => 'fcm_device_token_xyz',
      platformResolver: () => 'android',
    );

    // Unauthenticated: does nothing
    await messaging.syncTokenIfAuthenticated();
    expect(requests, isEmpty);

    // Authenticated: registers and persists token
    await storage.setAuthToken('rst_bearer_token');
    await messaging.syncTokenIfAuthenticated();
    expect(storage.getFcmToken(), 'fcm_device_token_xyz');
    expect(requests.single, contains('POST /api/v1/account/fcm-token:'));
    expect(requests.single, contains('"token":"fcm_device_token_xyz"'));
    expect(requests.single, contains('"platform":"android"'));

    // Unregister removes from backend & clears storage
    await messaging.unregisterCurrentToken();
    expect(storage.getFcmToken(), isNull);
    expect(requests.last, contains('DELETE /api/v1/account/fcm-token:'));
    expect(requests.last, contains('"token":"fcm_device_token_xyz"'));
  });

  test('BootstrapProvider prioritizes Remote Config overrides over Laravel defaults',
      () async {
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((_) async => jsonMockResponse(_bootstrapPayload())),
    );
    final remoteConfig = FirebaseRemoteConfigService(
      overrideConfig: const PromoBannerConfig(
        enabled: false,
        bannerEn: 'Remote Promo EN',
        bannerKm: 'Remote Promo KM',
        backgroundHex: '#E65100',
        hasRemoteEnabled: true,
        hasRemoteBannerEn: true,
        hasRemoteBannerKm: true,
        hasRemoteBackgroundHex: true,
      ),
    );

    final provider = BootstrapProvider(
      apiClient,
      remoteConfigService: remoteConfig,
    );
    await provider.loadBootstrap();

    expect(provider.isRemoteConfigLive, isTrue);
    expect(provider.isPromoBannerVisible, isFalse);
    expect(provider.promoBannerBackgroundColor, AppColors.terracotta);
    expect(provider.announcementBanner('en'), 'Remote Promo EN');
    expect(provider.announcementBanner('km'), 'Remote Promo KM');

    // When Remote Config only provides defaults (not remote), Laravel settings apply
    remoteConfig.setTestConfig(PromoBannerConfig.defaults);
    expect(provider.isPromoBannerVisible, isTrue);
    expect(provider.promoBannerBackgroundColor, AppColors.onyxBlack);
    expect(provider.announcementBanner('en'), 'Laravel Default Banner EN');
    expect(provider.announcementBanner('km'), 'ផ្ទាំង Laravel លំនាំដើម');
    provider.dispose();
  });

  test('BootstrapProvider falls back cleanly to REST when Firestore is offline',
      () async {
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient(
        (_) async => jsonMockResponse(_bootstrapPayload()),
      ),
    );

    final provider = BootstrapProvider(apiClient);
    await provider.loadBootstrap();

    expect(provider.isFirestoreLive, isFalse);
    expect(provider.exchangeRate, 4100);
    expect(provider.freeShippingThreshold, 200000);
    provider.dispose();
  });

  test('AuthProvider.signInWithGoogle exchanges token, handles cancel, and forgotPassword tolerates offline REST after Firebase email',
      () async {
    final storage = await AppStorage.create();
    final requests = <String>[];
    final fakeAuth = _FakeFirebaseAuthService();

    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        requests.add('${request.method} ${request.url.path}:${request.body}');
        if (request.url.path == '/api/v1/auth/firebase-login') {
          return jsonMockResponse(
            _authPayload(
              firebaseUid: 'fb_google_1',
              email: 'google.user@reset.store',
            ),
          );
        }
        if (request.url.path == '/api/v1/auth/forgot-password') {
          return jsonMockResponse(
            <String, dynamic>{'message': 'passwords.sent'},
            503,
          );
        }
        return jsonMockResponse(<String, dynamic>{});
      }),
    );

    final authProvider = AuthProvider(
      apiClient: apiClient,
      storage: storage,
      firebaseAuthService: fakeAuth,
    );

    // 1. User cancellation returns null cleanly
    fakeAuth.cancelGoogleSignIn = true;
    expect(await authProvider.signInWithGoogle(), isNull);
    expect(authProvider.isAuthenticated, isFalse);
    expect(requests, isEmpty);

    // 2. Successful Google Sign-In exchanges Firebase token with Laravel
    fakeAuth.cancelGoogleSignIn = false;
    final res = await authProvider.signInWithGoogle();
    expect(res, isNotNull);
    expect(authProvider.isAuthenticated, isTrue);
    expect(authProvider.user?.email, 'google.user@reset.store');
    expect(requests.single, contains('/api/v1/auth/firebase-login'));
    expect(requests.single, contains('"id_token":"google-firebase-token-xyz"'));

    // 3. Forgot password still succeeds when Firebase sends reset email while REST returns 503
    final resetRes = await authProvider.forgotPassword('dara@reset.store');
    expect(fakeAuth.resetEmailCalls, 1);
    expect(fakeAuth.lastResetEmail, 'dara@reset.store');
    expect(
      resetRes.message,
      contains('We have sent a password reset link to your email'),
    );
  });
}
