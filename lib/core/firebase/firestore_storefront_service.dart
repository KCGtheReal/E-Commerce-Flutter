import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';

/// Initializes FlutterFire once safely for Web, Android, and iOS.
///
/// Initialization errors never block the primary Laravel REST storefront
/// fallback so offline/local API mode stays resilient.
Future<bool> initializeResetFirebase() async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    return true;
  } catch (error) {
    debugPrint('Firebase initialization skipped: $error');
    return false;
  }
}

/// Cloud Firestore client for `reset-store-ecommerce`.
///
/// Mirrors the Firestore security rules in `Website Project/firestore.rules`:
/// - `categories`: public read
/// - `products`: must filter `.where('is_published', isEqualTo: true)`
/// - `settings`: public allowlisted store settings only
/// - `reviews`: must filter `.where('is_approved', isEqualTo: true)`
/// - `orders`: authenticated customer read scoped to `.where('firebase_uid', isEqualTo: uid)`
/// - All client writes, `discounts`, and `payments` remain
///   exclusively on Laravel `/api/v1/*` and `/admin`.
class FirestoreStorefrontService {
  FirestoreStorefrontService({FirebaseFirestore? firestore})
      : _overrideFirestore = firestore;

  final FirebaseFirestore? _overrideFirestore;

  bool get isAvailable =>
      _overrideFirestore != null || Firebase.apps.isNotEmpty;

  FirebaseFirestore? get _db {
    if (_overrideFirestore != null) {
      return _overrideFirestore;
    }
    if (Firebase.apps.isEmpty) {
      return null;
    }
    return FirebaseFirestore.instance;
  }

  /// Watches real-time public storefront settings (`exchange_rate`, banners, etc.).
  Stream<Map<String, dynamic>> watchPublicSettings() {
    final db = _db;
    if (db == null) {
      return const Stream<Map<String, dynamic>>.empty();
    }
    return db.collection('settings').snapshots().map((snapshot) {
      final result = <String, dynamic>{};
      for (final doc in snapshot.docs) {
        final data = doc.data();
        result[doc.id] = data['value'];
      }
      return result;
    });
  }

  /// Watches published products synced by Laravel (`is_published == true`).
  Stream<List<Map<String, dynamic>>> watchPublishedProducts() {
    final db = _db;
    if (db == null) {
      return const Stream<List<Map<String, dynamic>>>.empty();
    }
    return db
        .collection('products')
        .where('is_published', isEqualTo: true)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
  }

  /// Watches approved product reviews (`is_approved == true`).
  Stream<List<Map<String, dynamic>>> watchApprovedReviews(int productId) {
    final db = _db;
    if (db == null) {
      return const Stream<List<Map<String, dynamic>>>.empty();
    }
    return db
        .collection('reviews')
        .where('is_approved', isEqualTo: true)
        .where('product_id', isEqualTo: productId)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
  }

  /// Watches authenticated customer orders scoped by `firebase_uid`.
  ///
  /// Sorts descending in Dart by `created_at` / `updated_at` without `.orderBy`
  /// so zero composite Firestore index is required.
  Stream<List<Map<String, dynamic>>> watchCustomerOrders(String firebaseUid) {
    final db = _db;
    final uid = firebaseUid.trim();
    if (db == null || uid.isEmpty) {
      return const Stream<List<Map<String, dynamic>>>.empty();
    }
    return db
        .collection('orders')
        .where('firebase_uid', isEqualTo: uid)
        .snapshots()
        .map((snapshot) {
      final rows = snapshot.docs
          .map((doc) => normalizeFirestoreMap(doc.data()))
          .toList();
      rows.sort((a, b) {
        final aMillis = _parseTimestampMillis(a['created_at']) ??
            _parseTimestampMillis(a['updated_at']) ??
            0;
        final bMillis = _parseTimestampMillis(b['created_at']) ??
            _parseTimestampMillis(b['updated_at']) ??
            0;
        return bMillis.compareTo(aMillis);
      });
      return rows;
    });
  }

  /// Watches a single order document by [orderNumber] (`orders/{orderNumber}`).
  Stream<Map<String, dynamic>?> watchOrderByNumber(String orderNumber) {
    final db = _db;
    final normalized = orderNumber.trim();
    if (db == null || normalized.isEmpty) {
      return const Stream<Map<String, dynamic>?>.empty();
    }
    return db.collection('orders').doc(normalized).snapshots().map((doc) {
      if (!doc.exists) {
        return null;
      }
      final data = doc.data();
      if (data == null) {
        return null;
      }
      return normalizeFirestoreMap(data);
    });
  }

  /// Normalizes Firestore [Timestamp] and [DateTime] values into ISO-8601 strings.
  static Map<String, dynamic> normalizeFirestoreMap(Map<String, dynamic> raw) {
    final out = <String, dynamic>{};
    raw.forEach((key, value) {
      if (value is Timestamp) {
        out[key] = value.toDate().toUtc().toIso8601String();
      } else if (value is DateTime) {
        out[key] = value.toUtc().toIso8601String();
      } else {
        out[key] = value;
      }
    });
    return out;
  }

  static int? _parseTimestampMillis(dynamic raw) {
    if (raw == null) {
      return null;
    }
    if (raw is Timestamp) {
      return raw.millisecondsSinceEpoch;
    }
    if (raw is DateTime) {
      return raw.millisecondsSinceEpoch;
    }
    if (raw is int) {
      return raw;
    }
    if (raw is num) {
      return raw.round();
    }
    if (raw is String) {
      final parsed = DateTime.tryParse(raw.trim());
      return parsed?.millisecondsSinceEpoch;
    }
    return null;
  }

  /// Reads all active categories sorted cleanly in memory to avoid composite index dependencies.
  Future<List<Map<String, dynamic>>> fetchCategories() async {
    final db = _db;
    if (db == null) {
      return const <Map<String, dynamic>>[];
    }
    final snapshot = await db.collection('categories').get();
    final rows = snapshot.docs.map((doc) => doc.data()).toList();
    rows.sort(
      (a, b) =>
          ((a['sort_order'] as num?) ?? 0).compareTo((b['sort_order'] as num?) ?? 0),
    );
    return rows;
  }
}
