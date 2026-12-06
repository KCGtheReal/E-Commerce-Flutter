import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

/// Lightweight Firebase Auth user projection for clean UI/provider decoupling.
class FirebaseAuthUserSession {
  const FirebaseAuthUserSession({
    required this.uid,
    this.email,
    this.displayName,
    this.idToken,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final String? idToken;
}

/// Safe wrapper around [FirebaseAuth] using Email/Password and Google Sign-In.
///
/// Degrades gracefully when Firebase is uninitialized (e.g., unit/widget tests
/// or offline local environments) so Laravel REST authentication stays resilient.
class FirebaseAuthService {
  FirebaseAuthService({
    FirebaseAuth? auth,
    Future<FirebaseAuthUserSession?> Function()? onGoogleSignInOverride,
  })  : _overrideAuth = auth,
        _overrideGoogleSignIn = onGoogleSignInOverride;

  static const String _googleServerClientId =
      '380926366953-u91d3su5hbd6qs9n7n5gq4me1r236gsl.apps.googleusercontent.com';

  final FirebaseAuth? _overrideAuth;
  final Future<FirebaseAuthUserSession?> Function()? _overrideGoogleSignIn;
  bool _googleInitialized = false;
  Future<void>? _googleInitFuture;

  bool get isAvailable =>
      _overrideAuth != null ||
      _overrideGoogleSignIn != null ||
      Firebase.apps.isNotEmpty;

  FirebaseAuth? get _auth {
    if (_overrideAuth != null) {
      return _overrideAuth;
    }
    if (Firebase.apps.isEmpty) {
      return null;
    }
    return FirebaseAuth.instance;
  }

  String? get currentUid => _auth?.currentUser?.uid;

  String? get currentEmail => _auth?.currentUser?.email;

  Future<FirebaseAuthUserSession?> signInWithEmailAndPassword(
    String email,
    String password,
  ) async {
    final auth = _auth;
    if (auth == null) {
      return null;
    }
    final credential = await auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user == null) {
      return null;
    }
    return FirebaseAuthUserSession(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
    );
  }

  Future<FirebaseAuthUserSession?> createUserWithEmailAndPassword(
    String email,
    String password, {
    String? displayName,
  }) async {
    final auth = _auth;
    if (auth == null) {
      return null;
    }
    final credential = await auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user == null) {
      return null;
    }
    final trimmedName = displayName?.trim();
    if (trimmedName != null && trimmedName.isNotEmpty) {
      await user.updateDisplayName(trimmedName);
    }
    return FirebaseAuthUserSession(
      uid: user.uid,
      email: user.email,
      displayName: trimmedName?.isNotEmpty == true
          ? trimmedName
          : user.displayName,
    );
  }

  Future<void> sendPasswordResetEmail(String email) async {
    final auth = _auth;
    if (auth == null) {
      return;
    }
    await auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<String?> getIdToken({bool forceRefresh = false}) async {
    final user = _auth?.currentUser;
    if (user == null) {
      return null;
    }
    return user.getIdToken(forceRefresh);
  }

  Future<void> deleteCurrentUser() async {
    final user = _auth?.currentUser;
    if (user == null) {
      return;
    }
    await user.delete();
  }

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) {
      return;
    }
    _googleInitFuture ??= GoogleSignIn.instance
        .initialize(serverClientId: _googleServerClientId)
        .then((_) {
      _googleInitialized = true;
    }).catchError((Object error) {
      _googleInitFuture = null;
      throw error;
    });
    await _googleInitFuture;
  }

  /// Authenticates with Google on Web (`signInWithPopup`) or Android/iOS
  /// (`google_sign_in` 7.x `authenticate()`) and returns the Firebase session.
  ///
  /// Returns `null` when Firebase is uninitialized or the user cancels sign-in.
  Future<FirebaseAuthUserSession?> signInWithGoogle() async {
    if (_overrideGoogleSignIn != null) {
      return _overrideGoogleSignIn();
    }
    final auth = _auth;
    if (auth == null) {
      return null;
    }

    if (kIsWeb) {
      try {
        final provider = GoogleAuthProvider()
          ..setCustomParameters(<String, String>{'prompt': 'select_account'});
        final credential = await auth.signInWithPopup(provider);
        final user = credential.user;
        if (user == null) {
          return null;
        }
        final idToken = await user.getIdToken();
        return FirebaseAuthUserSession(
          uid: user.uid,
          email: user.email,
          displayName: user.displayName,
          idToken: idToken,
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' ||
            e.code == 'cancelled-popup-request') {
          return null;
        }
        rethrow;
      }
    }

    await _ensureGoogleInitialized();
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final googleIdToken = account.authentication.idToken;
      if (googleIdToken == null || googleIdToken.isEmpty) {
        throw StateError('Google Sign-In did not return an ID token.');
      }
      final credential = GoogleAuthProvider.credential(idToken: googleIdToken);
      final userCred = await auth.signInWithCredential(credential);
      final user = userCred.user;
      if (user == null) {
        return null;
      }
      final firebaseIdToken = await user.getIdToken();
      return FirebaseAuthUserSession(
        uid: user.uid,
        email: user.email ?? account.email,
        displayName: user.displayName ?? account.displayName,
        idToken: firebaseIdToken,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> signOut() async {
    if (!kIsWeb && _googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (e) {
        debugPrint('GoogleSignIn signOut skipped: $e');
      }
    }
    final auth = _auth;
    if (auth == null) {
      return;
    }
    await auth.signOut();
  }
}
