import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

/// Resolved Remote Config promotional banner configuration.
class PromoBannerConfig {
  const PromoBannerConfig({
    required this.enabled,
    required this.bannerEn,
    required this.bannerKm,
    required this.backgroundHex,
    this.hasRemoteEnabled = false,
    this.hasRemoteBannerEn = false,
    this.hasRemoteBannerKm = false,
    this.hasRemoteBackgroundHex = false,
  });

  final bool enabled;
  final String bannerEn;
  final String bannerKm;
  final String backgroundHex;
  final bool hasRemoteEnabled;
  final bool hasRemoteBannerEn;
  final bool hasRemoteBannerKm;
  final bool hasRemoteBackgroundHex;

  static const PromoBannerConfig defaults = PromoBannerConfig(
    enabled: FirebaseRemoteConfigService.defaultPromoBannerEnabled,
    bannerEn: FirebaseRemoteConfigService.defaultPromoBannerEn,
    bannerKm: FirebaseRemoteConfigService.defaultPromoBannerKm,
    backgroundHex: FirebaseRemoteConfigService.defaultPromoBannerBgHex,
  );
}

/// Safe wrapper around [FirebaseRemoteConfig] for promotional banner delivery.
///
/// Matches parameter keys in `Website Project/remote_config.json` and degrades
/// safely to in-app defaults when Firebase is uninitialized or offline.
class FirebaseRemoteConfigService {
  FirebaseRemoteConfigService({
    FirebaseRemoteConfig? remoteConfig,
    PromoBannerConfig? overrideConfig,
  })  : _overrideRemoteConfig = remoteConfig,
        _overrideConfig = overrideConfig;

  static const String keyPromoBannerEnabled = 'promo_banner_enabled';
  static const String keyPromoBannerEn = 'promo_banner_en';
  static const String keyPromoBannerKm = 'promo_banner_km';
  static const String keyPromoBannerBgHex = 'promo_banner_bg_hex';

  static const bool defaultPromoBannerEnabled = true;
  static const String defaultPromoBannerEn =
      'Free nationwide delivery on orders over 200,000 ៛ • Instant Bakong KHQR Checkout';
  static const String defaultPromoBannerKm =
      'ដឹកជញ្ជូនឥតគិតថ្លៃទូទាំងប្រទេសសម្រាប់ការបញ្ជាទិញចាប់ពី 200,000 ៛ • ទូទាត់ភ្លាមៗតាមបាគង KHQR';
  static const String defaultPromoBannerBgHex = '#111111';

  static const Map<String, Object> defaultParameters = <String, Object>{
    keyPromoBannerEnabled: defaultPromoBannerEnabled,
    keyPromoBannerEn: defaultPromoBannerEn,
    keyPromoBannerKm: defaultPromoBannerKm,
    keyPromoBannerBgHex: defaultPromoBannerBgHex,
  };

  final FirebaseRemoteConfig? _overrideRemoteConfig;
  PromoBannerConfig? _overrideConfig;
  StreamSubscription<RemoteConfigUpdate>? _configUpdateSub;
  VoidCallback? _onUpdated;
  bool _initialized = false;

  bool get isAvailable =>
      _overrideConfig != null ||
      _overrideRemoteConfig != null ||
      Firebase.apps.isNotEmpty;

  FirebaseRemoteConfig? get _remoteConfig {
    if (_overrideRemoteConfig != null) {
      return _overrideRemoteConfig;
    }
    if (Firebase.apps.isEmpty) {
      return null;
    }
    return FirebaseRemoteConfig.instance;
  }

  PromoBannerConfig get currentConfig {
    final override = _overrideConfig;
    if (override != null) {
      return override;
    }
    final rc = _remoteConfig;
    if (rc == null) {
      return PromoBannerConfig.defaults;
    }
    try {
      final enabledVal = rc.getValue(keyPromoBannerEnabled);
      final enVal = rc.getValue(keyPromoBannerEn);
      final kmVal = rc.getValue(keyPromoBannerKm);
      final bgVal = rc.getValue(keyPromoBannerBgHex);

      final enabled = enabledVal.source == ValueSource.valueStatic
          ? defaultPromoBannerEnabled
          : enabledVal.asBool();
      final rawEn = enVal.asString().trim();
      final rawKm = kmVal.asString().trim();
      final rawBg = bgVal.asString().trim();

      return PromoBannerConfig(
        enabled: enabled,
        bannerEn: rawEn.isNotEmpty ? rawEn : defaultPromoBannerEn,
        bannerKm: rawKm.isNotEmpty ? rawKm : defaultPromoBannerKm,
        backgroundHex: rawBg.isNotEmpty ? rawBg : defaultPromoBannerBgHex,
        hasRemoteEnabled: enabledVal.source == ValueSource.valueRemote,
        hasRemoteBannerEn:
            enVal.source == ValueSource.valueRemote && rawEn.isNotEmpty,
        hasRemoteBannerKm:
            kmVal.source == ValueSource.valueRemote && rawKm.isNotEmpty,
        hasRemoteBackgroundHex:
            bgVal.source == ValueSource.valueRemote && rawBg.isNotEmpty,
      );
    } catch (e) {
      debugPrint('Remote Config read fallback to defaults: $e');
      return PromoBannerConfig.defaults;
    }
  }

  bool get promoBannerEnabled => currentConfig.enabled;
  String get promoBannerEn => currentConfig.bannerEn;
  String get promoBannerKm => currentConfig.bannerKm;
  String get promoBannerBgHex => currentConfig.backgroundHex;
  bool get hasRemotePromoBannerEnabled => currentConfig.hasRemoteEnabled;
  bool get hasRemotePromoBannerEn => currentConfig.hasRemoteBannerEn;
  bool get hasRemotePromoBannerKm => currentConfig.hasRemoteBannerKm;
  bool get hasRemotePromoBannerBgHex => currentConfig.hasRemoteBackgroundHex;

  @visibleForTesting
  void setTestConfig(PromoBannerConfig config) {
    _overrideConfig = config;
    _onUpdated?.call();
  }

  Future<void> initialize({VoidCallback? onUpdated}) async {
    _onUpdated = onUpdated ?? _onUpdated;
    if (_overrideConfig != null) {
      _initialized = true;
      return;
    }
    final rc = _remoteConfig;
    if (rc == null) {
      return;
    }

    if (!_initialized) {
      _initialized = true;
      try {
        await rc.setConfigSettings(
          RemoteConfigSettings(
            fetchTimeout: const Duration(seconds: 10),
            minimumFetchInterval: const Duration(minutes: 5),
          ),
        );
        await rc.setDefaults(defaultParameters);
        await rc.fetchAndActivate();
        _onUpdated?.call();
      } catch (e) {
        debugPrint('Firebase Remote Config initial fetch skipped: $e');
      }

      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS)) {
        _configUpdateSub ??= rc.onConfigUpdated.listen(
          (_) async {
            try {
              final activated = await rc.activate();
              if (activated) {
                _onUpdated?.call();
              }
            } catch (e) {
              debugPrint('Remote Config realtime activation warning: $e');
            }
          },
          onError: (Object error) {
            debugPrint('Remote Config listener warning: $error');
          },
        );
      }
    }
  }

  Future<bool> fetchAndActivate() async {
    if (_overrideConfig != null) {
      _onUpdated?.call();
      return true;
    }
    final rc = _remoteConfig;
    if (rc == null) {
      return false;
    }
    try {
      final activated = await rc.fetchAndActivate();
      _onUpdated?.call();
      return activated;
    } catch (e) {
      debugPrint('Remote Config fetchAndActivate skipped: $e');
      return false;
    }
  }

  void dispose() {
    _configUpdateSub?.cancel();
    _configUpdateSub = null;
  }
}
