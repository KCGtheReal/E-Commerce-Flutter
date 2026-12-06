import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Lightweight Firebase Auth user projection for clean UI/provider decoupling.
class FirebaseAuthUserSession {
  const FirebaseAuthUserSession({
    required this.uid,
    this.email,
    this.displayName,
  });

  final String uid;
  final String? email;
  final String? displayName;
}

/// Safe wrapper around [FirebaseAuth] using Email/Password authentication.
///
/// Degrades gracefully when Firebase is uninitialized (e.g., unit/widget tests
/// or offline local environments) so Laravel REST authentication stays resilient.
class FirebaseAuthService {
  FirebaseAuthService({FirebaseAuth? auth}) : _overrideAuth = auth;

  final FirebaseAuth? _overrideAuth;

  bool get isAvailable => _overrideAuth != null || Firebase.apps.isNotEmpty;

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

  Future<void> signOut() async {
    final auth = _auth;
    if (auth == null) {
      return;
    }
    await auth.signOut();
  }
}
