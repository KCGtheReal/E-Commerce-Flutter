import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api/api_client.dart';
import '../core/api/api_exceptions.dart';
import '../core/firebase/firebase_remote_config_service.dart';
import '../core/firebase/firestore_storefront_service.dart';
import '../core/theme/app_tokens.dart';
import '../core/utils/color_helpers.dart';
import '../models/bootstrap_page_models.dart';
import '../models/catalog_models.dart';

class BootstrapProvider extends ChangeNotifier {
  BootstrapProvider(
    this._apiClient, {
    FirestoreStorefrontService? firestoreService,
    FirebaseRemoteConfigService? remoteConfigService,
  })  : _firestoreService = firestoreService ?? FirestoreStorefrontService(),
        _remoteConfigService =
            remoteConfigService ?? FirebaseRemoteConfigService(),
        _ownsRemoteConfigService = remoteConfigService == null;

  final ApiClient _apiClient;
  final FirestoreStorefrontService _firestoreService;
  final FirebaseRemoteConfigService _remoteConfigService;
  final bool _ownsRemoteConfigService;

  StreamSubscription<Map<String, dynamic>>? _firestoreSettingsSub;
  StreamSubscription<List<Map<String, dynamic>>>? _firestoreProductsSub;
  Map<String, dynamic> _firestoreSettings = const <String, dynamic>{};
  int? _firestorePublishedProductCount;
  bool _remoteConfigInitStarted = false;
  bool _disposed = false;

  static const List<String> defaultCambodiaProvinces = <String>[
    'Phnom Penh',
    'Kandal',
    'Siem Reap',
    'Preah Sihanouk',
    'Battambang',
    'Kampong Cham',
    'Kampong Chhnang',
    'Kampong Speu',
    'Kampong Thom',
    'Kampot',
    'Kep',
    'Koh Kong',
    'Kratie',
    'Mondulkiri',
    'Oddar Meanchey',
    'Pailin',
    'Preah Vihear',
    'Prey Veng',
    'Pursat',
    'Ratanakiri',
    'Stung Treng',
    'Svay Rieng',
    'Takeo',
    'Tboung Khmum',
    'Banteay Meanchey',
  ];

  BootstrapResponse? _data;
  bool _isLoading = false;
  String? _errorMessage;

  BootstrapResponse? get data => _data;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  StoreBootstrapSettingsDto? get settings => _data?.settings;
  List<CategoryDto> get categories => _data?.categories ?? const <CategoryDto>[];
  SizeGuideDataDto? get sizeGuide => _data?.sizeGuide;
  List<PageSummaryDto> get pages => _data?.pages ?? const <PageSummaryDto>[];

  bool get isFirestoreLive => _firestoreService.isAvailable;
  bool get isRemoteConfigLive => _remoteConfigService.isAvailable;
  int? get firestorePublishedProductCount => _firestorePublishedProductCount;

  bool get isPromoBannerVisible => _remoteConfigService.promoBannerEnabled;

  Color get promoBannerBackgroundColor => parseHexColor(
        _remoteConfigService.promoBannerBgHex,
        fallback: AppColors.onyxBlack,
      );

  int get exchangeRate =>
      _parsePositiveInt(_firestoreSettings['exchange_rate']) ??
      _data?.settings.exchangeRate ??
      4100;
  int get freeShippingThreshold =>
      _parsePositiveInt(_firestoreSettings['free_shipping_threshold']) ??
      _data?.settings.freeShippingThreshold ??
      200000;
  String get formattedFreeShippingThreshold =>
      _data?.settings.formattedFreeShippingThreshold ?? '200,000 ៛';
  bool get bakongMock => _data?.settings.bakongMock ?? false;

  List<String> get provinces {
    final remote = _data?.settings.provinces;
    if (remote != null && remote.isNotEmpty) {
      return remote;
    }
    return defaultCambodiaProvinces;
  }

  String announcementBanner(String locale) {
    final remoteConfig = _remoteConfigService.currentConfig;
    if (locale == 'km' &&
        remoteConfig.hasRemoteBannerKm &&
        remoteConfig.bannerKm.isNotEmpty) {
      return remoteConfig.bannerKm;
    }
    if (locale == 'en' &&
        remoteConfig.hasRemoteBannerEn &&
        remoteConfig.bannerEn.isNotEmpty) {
      return remoteConfig.bannerEn;
    }

    final liveKm = _firestoreSettings['announcement_banner_km']?.toString();
    final liveEn = _firestoreSettings['announcement_banner_en']?.toString();
    if (locale == 'km' && liveKm != null && liveKm.isNotEmpty) {
      return liveKm;
    }
    if (locale == 'en' && liveEn != null && liveEn.isNotEmpty) {
      return liveEn;
    }

    final s = _data?.settings;
    if (s == null) {
      return locale == 'km' ? remoteConfig.bannerKm : remoteConfig.bannerEn;
    }
    if (locale == 'km' && s.announcementBannerKm.isNotEmpty) {
      return s.announcementBannerKm;
    }
    if (locale == 'en' && s.announcementBannerEn.isNotEmpty) {
      return s.announcementBannerEn;
    }
    return s.announcementBanner;
  }

  Future<void> initRemoteConfig() async {
    if (_remoteConfigInitStarted) {
      return;
    }
    _remoteConfigInitStarted = true;
    await _remoteConfigService.initialize(
      onUpdated: () {
        if (!_disposed) {
          notifyListeners();
        }
      },
    );
  }

  Future<BootstrapResponse?> loadBootstrap({bool silent = false}) async {
    _startFirestoreListenersIfNeeded();
    if (!_remoteConfigInitStarted) {
      unawaited(initRemoteConfig());
    }
    if (!silent) {
      _isLoading = true;
      _errorMessage = null;
      _safeNotify();
    }
    try {
      await _apiClient.resolveRuntimeEndpointsIfNeeded(
        force: _data == null,
      );
      final response = await _apiClient.getBootstrap();
      _data = response;
      _errorMessage = null;
      return response;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      return null;
    } catch (e) {
      debugPrint('BootstrapProvider unexpected error: $e');
      _errorMessage = sanitizeNetworkErrorMessage(e.toString());
      return null;
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  void _startFirestoreListenersIfNeeded() {
    if (!_firestoreService.isAvailable) {
      return;
    }
    _firestoreSettingsSub ??= _firestoreService.watchPublicSettings().listen(
      (settingsMap) {
        if (settingsMap.isEmpty) {
          return;
        }
        _firestoreSettings = settingsMap;
        _safeNotify();
      },
      onError: (Object error) {
        debugPrint('Firestore settings stream warning: $error');
      },
    );
    _firestoreProductsSub ??=
        _firestoreService.watchPublishedProducts().listen(
      (products) {
        _firestorePublishedProductCount = products.length;
        _safeNotify();
      },
      onError: (Object error) {
        debugPrint('Firestore products stream warning: $error');
      },
    );
  }

  int? _parsePositiveInt(Object? raw) {
    if (raw is int && raw > 0) {
      return raw;
    }
    if (raw is num && raw > 0) {
      return raw.round();
    }
    if (raw is String) {
      final parsed = int.tryParse(raw.trim());
      if (parsed != null && parsed > 0) {
        return parsed;
      }
    }
    return null;
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _firestoreSettingsSub?.cancel();
    _firestoreProductsSub?.cancel();
    if (_ownsRemoteConfigService) {
      _remoteConfigService.dispose();
    }
    super.dispose();
  }
}
