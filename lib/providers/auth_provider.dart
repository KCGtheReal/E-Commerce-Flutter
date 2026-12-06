import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;

import '../core/api/api_client.dart';
import '../core/api/api_exceptions.dart';
import '../core/firebase/firebase_auth_service.dart';
import '../core/storage/app_storage.dart';
import '../models/auth_account_models.dart';
import 'cart_provider.dart';
import 'wishlist_provider.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({
    required ApiClient apiClient,
    required AppStorage storage,
    CartProvider? cartProvider,
    WishlistProvider? wishlistProvider,
    FirebaseAuthService? firebaseAuthService,
    Future<void> Function()? onBeforeLogout,
    Future<void> Function(UserDto? user)? onAuthSessionChanged,
  })  : _apiClient = apiClient,
        _storage = storage,
        _cartProvider = cartProvider,
        _wishlistProvider = wishlistProvider,
        _firebaseAuthService = firebaseAuthService ?? FirebaseAuthService(),
        _onBeforeLogout = onBeforeLogout,
        _onAuthSessionChanged = onAuthSessionChanged {
    _token = _storage.getAuthToken();
    final cachedUser = _storage.getUserJson();
    if (cachedUser != null && _token != null) {
      _user = UserDto.fromJson(cachedUser);
    }
  }

  final ApiClient _apiClient;
  final AppStorage _storage;
  final FirebaseAuthService _firebaseAuthService;
  CartProvider? _cartProvider;
  WishlistProvider? _wishlistProvider;
  Future<void> Function()? _onBeforeLogout;
  Future<void> Function(UserDto? user)? _onAuthSessionChanged;

  UserDto? _user;
  String? _token;
  bool _isLoading = false;
  bool _isInitialized = false;
  bool _disposed = false;

  UserDto? get user => _user;
  String? get token => _token;
  bool get isAuthenticated => _token != null && _user != null;
  bool get isLoading => _isLoading;
  bool get isInitialized => _isInitialized;
  bool get isFirebaseAuthAvailable => _firebaseAuthService.isAvailable;

  void attachDependencies({
    CartProvider? cartProvider,
    WishlistProvider? wishlistProvider,
    Future<void> Function()? onBeforeLogout,
    Future<void> Function(UserDto? user)? onAuthSessionChanged,
  }) {
    _cartProvider = cartProvider ?? _cartProvider;
    _wishlistProvider = wishlistProvider ?? _wishlistProvider;
    _onBeforeLogout = onBeforeLogout ?? _onBeforeLogout;
    _onAuthSessionChanged = onAuthSessionChanged ?? _onAuthSessionChanged;
  }

  void hydrateFromBootstrap(UserDto? bootstrapUser) {
    if (_token != null && bootstrapUser != null) {
      _user = bootstrapUser;
      _storage.setUserJson(bootstrapUser.toJson());
      _safeNotify();
    } else if (bootstrapUser == null && _token != null) {
      // Token expired or invalid on server
      _token = null;
      _user = null;
      _storage.clearAuth();
      _wishlistProvider?.clear();
      _safeNotify();
    }
  }

  Future<void> init({bool skipUserRefresh = false}) async {
    if (_token == null) {
      _isInitialized = true;
      _safeNotify();
      return;
    }
    try {
      if (!skipUserRefresh || _user == null) {
        final fetchedUser = await _apiClient.me();
        _user = fetchedUser;
      }
      await _wishlistProvider?.loadWishlist(silent: true);
      if (isAuthenticated) {
        await _notifySessionChanged(_user);
      }
    } on ApiException catch (e) {
      if (e.isUnauthenticated) {
        await handleUnauthorized();
      }
    } finally {
      _isInitialized = true;
      _safeNotify();
    }
  }

  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _safeNotify();
    final normalizedEmail = email.trim();
    try {
      AuthResponse res;

      if (_firebaseAuthService.isAvailable) {
        res = await _loginWithFirebasePrimary(
          email: normalizedEmail,
          password: password,
        );
      } else {
        res = await _apiClient.login(
          LoginRequest(email: normalizedEmail, password: password),
        );
      }

      _hydrateSessionFromResponse(res);
      await _wishlistProvider?.loadWishlist(silent: true);
      await _notifySessionChanged(_user);
      return res;
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  /// Authenticates using Google Sign-In + Firebase Auth and syncs with Laravel.
  ///
  /// Returns `null` when the user dismisses or cancels the Google prompt.
  Future<AuthResponse?> signInWithGoogle() async {
    if (!_firebaseAuthService.isAvailable) {
      throw const ApiException(
        statusCode: 503,
        code: 'GOOGLE_SIGNIN_UNAVAILABLE',
        message: 'Google Sign-In is unavailable offline.',
      );
    }

    _isLoading = true;
    _safeNotify();
    try {
      late final FirebaseAuthUserSession? session;
      try {
        session = await _firebaseAuthService.signInWithGoogle();
      } on GoogleSignInException catch (e) {
        throw _mapGoogleSignInException(e);
      } on FirebaseAuthException catch (e) {
        throw _mapFirebaseAuthException(e);
      } catch (e) {
        debugPrint('Google Sign-In error: $e');
        throw const ApiException(
          statusCode: 500,
          code: 'GOOGLE_SIGNIN_FAILED',
          message: 'Unable to sign in with Google right now. Please try again.',
        );
      }

      if (session == null) {
        return null;
      }

      final freshToken = await _firebaseAuthService.getIdToken(
        forceRefresh: true,
      );
      final idToken =
          (freshToken != null && freshToken.trim().isNotEmpty)
              ? freshToken
              : session.idToken;
      if (idToken == null || idToken.trim().isEmpty) {
        throw const ApiException(
          statusCode: 401,
          code: 'INVALID_FIREBASE_TOKEN',
          message: 'Unable to sign in with Google right now. Please try again.',
        );
      }

      final res = await _apiClient.loginWithFirebase(
        idToken: idToken,
        name: session.displayName,
      );

      _hydrateSessionFromResponse(res);
      await _wishlistProvider?.loadWishlist(silent: true);
      await _notifySessionChanged(_user);
      return res;
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  void _hydrateSessionFromResponse(AuthResponse res) {
    _token = res.token;
    _user = res.user;
    _cartProvider?.hydrateFromPayload(res.cart);
  }

  ApiException _mapGoogleSignInException(GoogleSignInException exception) {
    if (exception.code == GoogleSignInExceptionCode.clientConfigurationError ||
        exception.code == GoogleSignInExceptionCode.providerConfigurationError) {
      return const ApiException(
        statusCode: 503,
        code: 'GOOGLE_CONFIG_ERROR',
        message:
            'Google Sign-In is not configured on this device yet. Please use email sign-in.',
      );
    }
    return const ApiException(
      statusCode: 500,
      code: 'GOOGLE_SIGNIN_FAILED',
      message: 'Unable to sign in with Google right now. Please try again.',
    );
  }

  Future<AuthResponse> _loginWithFirebasePrimary({
    required String email,
    required String password,
  }) async {
    try {
      await _firebaseAuthService.signInWithEmailAndPassword(email, password);
      final idToken = await _firebaseAuthService.getIdToken();
      if (idToken != null && idToken.trim().isNotEmpty) {
        try {
          return await _apiClient.loginWithFirebase(idToken: idToken);
        } on ApiException catch (e) {
          if (e.isNotFound) {
            return _apiClient.login(
              LoginRequest(
                email: email,
                password: password,
                firebaseIdToken: idToken,
              ),
            );
          }
          rethrow;
        }
      }
      return _apiClient.login(
        LoginRequest(email: email, password: password),
      );
    } on FirebaseAuthException catch (e) {
      if (_shouldFallbackToLaravelLogin(e.code)) {
        final res = await _apiClient.login(
          LoginRequest(email: email, password: password),
        );
        if (res.user.firebaseUid == null || res.user.firebaseUid!.isEmpty) {
          unawaited(
            _bestEffortLinkFirebaseAccount(
              email: email,
              password: password,
              displayName: res.user.name,
            ),
          );
        }
        return res;
      }
      throw _mapFirebaseAuthException(e);
    }
  }

  bool _shouldFallbackToLaravelLogin(String code) {
    switch (code) {
      case 'user-not-found':
      case 'invalid-credential':
      case 'invalid-login-credentials':
      case 'wrong-password':
      case 'operation-not-allowed':
      case 'network-request-failed':
        return true;
      default:
        return false;
    }
  }

  Future<void> _bestEffortLinkFirebaseAccount({
    required String email,
    required String password,
    required String displayName,
  }) async {
    try {
      await _firebaseAuthService.createUserWithEmailAndPassword(
        email,
        password,
        displayName: displayName,
      );
      final idToken = await _firebaseAuthService.getIdToken();
      if (idToken != null && idToken.trim().isNotEmpty) {
        final linked = await _apiClient.loginWithFirebase(idToken: idToken);
        if (!_disposed &&
            isAuthenticated &&
            _user?.email.toLowerCase() == email.toLowerCase()) {
          _token = linked.token;
          _user = linked.user;
          _safeNotify();
        }
      }
    } catch (e) {
      debugPrint('Best-effort Firebase Auth account link skipped: $e');
    }
  }

  Future<AuthResponse> register(RegisterRequest request) async {
    _isLoading = true;
    _safeNotify();
    var createdFirebaseUser = false;
    try {
      var effectiveRequest = request;
      if (_firebaseAuthService.isAvailable) {
        try {
          await _firebaseAuthService.createUserWithEmailAndPassword(
            request.email.trim(),
            request.password,
            displayName: request.name.trim(),
          );
          createdFirebaseUser = true;
          final idToken = await _firebaseAuthService.getIdToken();
          if (idToken != null && idToken.trim().isNotEmpty) {
            effectiveRequest = request.copyWith(firebaseIdToken: idToken);
          }
        } on FirebaseAuthException catch (e) {
          throw _mapFirebaseAuthException(e, isRegistration: true);
        }
      }

      late final AuthResponse res;
      try {
        res = await _apiClient.register(effectiveRequest);
      } catch (e) {
        if (createdFirebaseUser) {
          try {
            await _firebaseAuthService.deleteCurrentUser();
          } catch (rollbackError) {
            debugPrint('Firebase Auth registration rollback skipped: $rollbackError');
          }
        }
        rethrow;
      }

      _hydrateSessionFromResponse(res);
      await _wishlistProvider?.loadWishlist(silent: true);
      await _notifySessionChanged(_user);
      return res;
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> logout() async {
    _isLoading = true;
    _safeNotify();
    try {
      try {
        await _onBeforeLogout?.call();
      } catch (e) {
        debugPrint('Pre-logout callback skipped: $e');
      }
      try {
        await _apiClient.logout();
      } catch (_) {
        await _storage.clearAuth();
      }
      try {
        await _firebaseAuthService.signOut();
      } catch (e) {
        debugPrint('Firebase Auth signOut skipped: $e');
      }
    } finally {
      _token = null;
      _user = null;
      _wishlistProvider?.clear();
      _isLoading = false;
      _safeNotify();
    }
    await _notifySessionChanged(null);
    await _cartProvider?.refreshCart(silent: true);
  }

  Future<ForgotPasswordResponse> forgotPassword(String email) async {
    _isLoading = true;
    _safeNotify();
    final normalized = email.trim();
    var sentViaFirebase = false;
    try {
      if (_firebaseAuthService.isAvailable) {
        try {
          await _firebaseAuthService.sendPasswordResetEmail(normalized);
          sentViaFirebase = true;
        } on FirebaseAuthException catch (e) {
          if (e.code == 'invalid-email') {
            throw _mapFirebaseAuthException(e);
          }
          if (e.code == 'too-many-requests') {
            throw _mapFirebaseAuthException(e);
          }
          debugPrint('Firebase password reset fallback to REST: ${e.code}');
        } catch (e) {
          debugPrint('Firebase password reset skipped: $e');
        }
      }

      try {
        final restRes = await _apiClient.forgotPassword(normalized);
        final msg = restRes.message.trim();
        if (msg.isEmpty || msg == 'passwords.sent') {
          return ForgotPasswordResponse(
            message:
                'We have sent a password reset link to your email. Please check your inbox and spam folder.',
            status: restRes.status,
          );
        }
        return restRes;
      } catch (e) {
        if (sentViaFirebase) {
          return const ForgotPasswordResponse(
            message:
                'We have sent a password reset link to your email. Please check your inbox and spam folder.',
            status: 'passwords.sent',
          );
        }
        rethrow;
      }
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<UpdateProfileResponse> updateProfile({
    required String name,
    String? phone,
  }) async {
    _isLoading = true;
    _safeNotify();
    try {
      final res = await _apiClient.updateProfile(
        UpdateProfileRequest(name: name.trim(), phone: phone?.trim()),
      );
      _user = res.user;
      return res;
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<String> updatePassword(UpdatePasswordRequest request) async {
    _isLoading = true;
    _safeNotify();
    try {
      return await _apiClient.updatePassword(request);
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> handleUnauthorized() async {
    _token = null;
    _user = null;
    await _storage.clearAuth();
    try {
      await _firebaseAuthService.signOut();
    } catch (e) {
      debugPrint('Firebase signOut on 401 skipped: $e');
    }
    _wishlistProvider?.clear();
    _safeNotify();
    await _notifySessionChanged(null);
  }

  Future<void> _notifySessionChanged(UserDto? user) async {
    try {
      await _onAuthSessionChanged?.call(user);
    } catch (e) {
      debugPrint('Auth session change hook skipped: $e');
    }
  }

  ApiException _mapFirebaseAuthException(
    FirebaseAuthException exception, {
    bool isRegistration = false,
  }) {
    switch (exception.code) {
      case 'invalid-email':
        return const ApiException(
          statusCode: 422,
          code: 'VALIDATION_ERROR',
          message: 'Please enter a valid email address.',
          errors: <String, List<String>>{
            'email': <String>['Please enter a valid email address.'],
          },
        );
      case 'email-already-in-use':
        return const ApiException(
          statusCode: 422,
          code: 'VALIDATION_ERROR',
          message: 'An account with this email already exists.',
          errors: <String, List<String>>{
            'email': <String>['An account with this email already exists.'],
          },
        );
      case 'weak-password':
        return const ApiException(
          statusCode: 422,
          code: 'VALIDATION_ERROR',
          message: 'Password must be at least 8 characters.',
          errors: <String, List<String>>{
            'password': <String>['Password must be at least 8 characters.'],
          },
        );
      case 'too-many-requests':
        return const ApiException(
          statusCode: 429,
          code: 'RATE_LIMITED',
          message:
              'Too many authentication attempts. Please wait a moment and try again.',
        );
      case 'user-disabled':
        return const ApiException(
          statusCode: 403,
          code: 'ACCOUNT_DISABLED',
          message:
              'This account has been disabled. Please contact customer support.',
        );
      case 'network-request-failed':
        return ApiException(
          statusCode: 0,
          code: 'NETWORK_ERROR',
          message: sanitizeNetworkErrorMessage(''),
        );
      default:
        return ApiException(
          statusCode: 422,
          code: isRegistration ? 'REGISTRATION_FAILED' : 'AUTH_FAILED',
          message: isRegistration
              ? 'Unable to create your account right now. Please review your details and try again.'
              : 'Unable to sign in with those credentials. Please try again.',
        );
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
