import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:reset_store/core/api/api_client.dart';
import 'package:reset_store/core/firebase/firebase_auth_service.dart';
import 'package:reset_store/core/firebase/firebase_remote_config_service.dart';
import 'package:reset_store/core/firebase/firestore_storefront_service.dart';
import 'package:reset_store/core/storage/app_storage.dart';
import 'package:reset_store/core/theme/app_theme.dart';
import 'package:reset_store/core/theme/app_tokens.dart';
import 'package:reset_store/models/cart_models.dart';
import 'package:reset_store/providers/app_navigation_provider.dart';
import 'package:reset_store/providers/app_settings_provider.dart';
import 'package:reset_store/providers/auth_provider.dart';
import 'package:reset_store/providers/bootstrap_provider.dart';
import 'package:reset_store/providers/cart_provider.dart';
import 'package:reset_store/providers/wishlist_provider.dart';
import 'package:reset_store/screens/account/account_hub_screen.dart';
import 'package:reset_store/screens/account/order_detail_screen.dart';
import 'package:reset_store/screens/account/orders_screen.dart';
import 'package:reset_store/screens/auth/forgot_password_screen.dart';
import 'package:reset_store/screens/auth/login_screen.dart';
import 'package:reset_store/screens/auth/register_screen.dart';
import 'package:reset_store/screens/checkout/checkout_screen.dart';
import 'package:reset_store/screens/home/home_screen.dart';
import 'package:reset_store/screens/product/product_detail_screen.dart';
import 'package:reset_store/screens/shell/main_shell.dart';
import 'package:reset_store/screens/shop/shop_screen.dart';
import 'package:reset_store/widgets/announcement_bar.dart';
import 'package:reset_store/widgets/common_states.dart';
import 'package:reset_store/widgets/reset_scaffold.dart';
import 'package:reset_store/widgets/search_modal.dart';
import 'test_helpers.dart';

class _FakeFirestoreStorefrontService extends FirestoreStorefrontService {
  _FakeFirestoreStorefrontService({
    required this.ordersController,
    required this.orderDetailController,
  });

  final StreamController<List<Map<String, dynamic>>> ordersController;
  final StreamController<Map<String, dynamic>?> orderDetailController;

  @override
  bool get isAvailable => true;

  @override
  Stream<Map<String, dynamic>> watchPublicSettings() =>
      const Stream<Map<String, dynamic>>.empty();

  @override
  Stream<List<Map<String, dynamic>>> watchPublishedProducts() =>
      const Stream<List<Map<String, dynamic>>>.empty();

  @override
  Stream<List<Map<String, dynamic>>> watchCustomerOrders(String firebaseUid) =>
      ordersController.stream;

  @override
  Stream<Map<String, dynamic>?> watchOrderByNumber(String orderNumber) =>
      orderDetailController.stream;
}

Future<Widget> _wrapApp({
  required ApiClient apiClient,
  required AppStorage storage,
  required Widget child,
  CartProvider? cartProvider,
  AppNavigationProvider? navProvider,
  AppSettingsProvider? settingsProvider,
  BootstrapProvider? bootstrapProvider,
  AuthProvider? authProvider,
  Brightness brightness = Brightness.light,
  String locale = 'en',
  bool wrapInScaffold = true,
}) async {
  final cart = cartProvider ?? CartProvider(apiClient);
  final nav = navProvider ?? AppNavigationProvider();
  final settings = settingsProvider ?? AppSettingsProvider(storage);
  final bootstrap = bootstrapProvider ?? BootstrapProvider(apiClient);
  final auth =
      authProvider ?? AuthProvider(apiClient: apiClient, storage: storage);
  return MultiProvider(
    providers: [
      Provider<AppStorage>.value(value: storage),
      Provider<ApiClient>.value(value: apiClient),
      ChangeNotifierProvider<AppNavigationProvider>.value(value: nav),
      ChangeNotifierProvider<AppSettingsProvider>.value(value: settings),
      ChangeNotifierProvider<BootstrapProvider>.value(value: bootstrap),
      ChangeNotifierProvider<CartProvider>.value(value: cart),
      ChangeNotifierProvider(create: (_) => WishlistProvider(apiClient)),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
    ],
    child: MaterialApp(
      theme: AppTheme.build(brightness: brightness, locale: locale),
      home: wrapInScaffold ? Scaffold(body: child) : child,
    ),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('ShopScreen renders seed:clean empty state safely',
      (tester) async {
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        return jsonMockResponse(<String, dynamic>{
          'data': [],
          'meta': {
            'current_page': 1,
            'last_page': 1,
            'per_page': 12,
            'total': 0,
            'from': null,
            'to': null,
            'has_more_pages': false,
          },
          'facets': {
            'all_products_count': 0,
            'categories': [],
            'available_sizes': [],
            'available_colors': [],
            'active_filter_count': 0,
            'currency': 'KHR',
            'exchange_rate': 4100,
          },
        });
      }),
    );

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        child: const ShopScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No products match your selected filters.'), findsOneWidget);
    expect(find.text('Clear All Filters'), findsOneWidget);
  });

  testWidgets(
      'ShopScreen renders seed:stress 200-char Khmer Unicode & XSS strings without RenderFlex overflow',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final adversarialTitle =
        'អាវយឺត RESET 🔥✨ <script>alert("xss")</script> ' * 5;
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        return jsonMockResponse(<String, dynamic>{
          'data': [
            {
              'id': 1,
              'name': adversarialTitle,
              'name_en': adversarialTitle,
              'name_km': adversarialTitle,
              'slug': 'stress-tee',
              'sku_prefix': 'RST-STRESS',
              'tagline': 'Khmer Unicode tagline 🔥 សាច់ក្រណាត់ក្រាស់ 280GSM ' * 3,
              'tagline_en': 'Stress tagline',
              'tagline_km': 'Stress tagline KM',
              'category': {
                'id': 1,
                'name': 'Heavyweight Tees & Architectural Streetwear',
                'name_en': 'Heavyweight Tees',
                'name_km': 'អាវយឺតសាច់ក្រាស់',
                'slug': 'tees',
              },
              'primary_image_url': '',
              'base_price_cents': 185000,
              'compare_at_price_cents': 220000,
              'formatted_price': '185,000 ៛',
              'formatted_compare_at_price': '220,000 ៛',
              'converted_price': 45.12,
              'converted_compare_at_price': 53.66,
              'is_on_sale': true,
              'is_featured': true,
              'is_new_arrival': true,
              'is_best_seller': true,
              'is_in_stock': true,
              'total_stock': 5,
              'average_rating': 5.0,
              'review_count': 12,
              'colors': [
                {'name': 'Black', 'code': '#111111'},
                {'name': 'Bone', 'code': '#F5F4F0'},
              ],
            },
          ],
          'meta': {
            'current_page': 1,
            'last_page': 1,
            'per_page': 12,
            'total': 1,
            'from': 1,
            'to': 1,
            'has_more_pages': false,
          },
          'facets': {
            'all_products_count': 1,
            'categories': [
              {'id': 1, 'name': 'Tees', 'slug': 'tees', 'products_count': 1},
            ],
            'available_sizes': ['S', 'M', 'L'],
            'available_colors': [
              {'color': 'Black', 'color_code': '#111111'},
            ],
            'active_filter_count': 0,
            'currency': 'KHR',
            'exchange_rate': 4100,
          },
        });
      }),
    );

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        child: const ShopScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('អាវយឺត RESET'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CheckoutScreen hides Express shipping when province is not Phnom Penh',
      (tester) async {
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        final province =
            request.url.queryParameters['province'] ?? 'Phnom Penh';
        final method =
            request.url.queryParameters['shipping_method'] ?? 'standard';
        final fee =
            (province == 'Phnom Penh' && method == 'express') ? 12000 : 0;
        return jsonMockResponse(<String, dynamic>{
          'cart': {
            'currency': 'KHR',
            'exchange_rate': 4100,
            'province': province,
            'shipping_method': method,
            'subtotal_cents': 120000,
            'formatted_subtotal': '120,000 ៛',
            'discount_cents': 0,
            'formatted_discount': '0 ៛',
            'shipping_fee_cents': fee,
            'formatted_shipping': fee == 12000 ? '12,000 ៛' : '0 ៛',
            'total_cents': 120000 + fee,
            'formatted_total': fee == 12000 ? '132,000 ៛' : '120,000 ៛',
            'converted_total': 29.27,
            'free_shipping_threshold_cents': 200000,
            'formatted_free_shipping_threshold': '200,000 ៛',
            'free_shipping_qualified': false,
            'free_shipping_remaining_cents': 80000,
            'free_shipping_remaining_formatted': '80,000 ៛',
            'free_shipping_progress_percent': 60,
            'cart_token': 'guest-1',
            'item_count': 1,
            'items': [
              {
                'id': 1,
                'product_id': 1,
                'product_slug': 'tee',
                'product_variant_id': 1,
                'product_name': 'RESET Tee',
                'product_name_en': 'RESET Tee',
                'product_name_km': 'អាវយឺត',
                'variant_label': 'Black / M',
                'sku': 'RST-1',
                'size': 'M',
                'color': 'Black',
                'color_code': '#111111',
                'image_url': '',
                'price_cents': 120000,
                'formatted_price': '120,000 ៛',
                'converted_price': 29.27,
                'quantity': 1,
                'max_stock': 5,
                'subtotal_cents': 120000,
                'formatted_subtotal': '120,000 ៛',
                'converted_subtotal': 29.27,
              },
            ],
            'discount_code': null,
            'discount': null,
          },
        });
      }),
    );

    final cartProvider = CartProvider(apiClient);
    await cartProvider.refreshCart();

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        cartProvider: cartProvider,
        child: const CheckoutScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Express Same-Day Delivery (Phnom Penh only)'),
      findsOneWidget,
    );

    // Switch province to Siem Reap
    await cartProvider.setShippingContext(
      province: 'Phnom Penh',
      shippingMethod: 'express',
    );
    await tester.pump();
    expect(cartProvider.selectedShippingMethod, 'express');

    await cartProvider.setShippingContext(province: 'Siem Reap');
    await tester.pumpAndSettle();

    expect(
      find.text('Express Same-Day Delivery (Phnom Penh only)'),
      findsNothing,
    );
    expect(cartProvider.selectedShippingMethod, 'standard');
  });

  testWidgets('HomeScreen renders seed:clean empty catalog gracefully',
      (tester) async {
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        return jsonMockResponse(<String, dynamic>{
          'categories': [],
          'featured_products': [],
          'new_arrivals': [],
          'best_sellers': [],
        });
      }),
    );

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        child: const HomeScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Collection Refreshing'), findsOneWidget);
    expect(find.text('Explore Collection'), findsOneWidget);
  });

  testWidgets('ProductDetailScreen renders 5 tabs, Verified Buyer badge, and Size Guide',
      (tester) async {
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        return jsonMockResponse(<String, dynamic>{
          'product': {
            'id': 10,
            'name': 'Architectural Heavyweight Tee',
            'name_en': 'Architectural Heavyweight Tee',
            'name_km': 'អាវយឺតសាច់ក្រាស់',
            'slug': 'arch-tee',
            'sku_prefix': 'RST-ARCH',
            'tagline': '280 GSM Organic Cotton',
            'tagline_en': '280 GSM Organic Cotton',
            'tagline_km': 'កប្បាស 280 GSM',
            'category': {
              'id': 1,
              'name': 'Tees',
              'name_en': 'Tees',
              'name_km': 'អាវយឺត',
              'slug': 'tees',
            },
            'primary_image_url': '',
            'base_price_cents': 140000,
            'compare_at_price_cents': null,
            'formatted_price': '140,000 ៛',
            'formatted_compare_at_price': null,
            'converted_price': 34.15,
            'converted_compare_at_price': null,
            'is_on_sale': false,
            'is_featured': true,
            'is_new_arrival': true,
            'is_best_seller': false,
            'is_in_stock': true,
            'total_stock': 6,
            'average_rating': 5.0,
            'review_count': 1,
            'colors': [
              {'name': 'Onyx', 'code': '#111111'},
            ],
            'description': 'Heavyweight architectural tee.',
            'description_en': 'Heavyweight architectural tee.',
            'description_km': 'អាវយឺតសាច់ក្រាស់។',
            'images': [],
            'variants': [
              {
                'id': 101,
                'product_id': 10,
                'sku': 'RST-ARCH-M',
                'size': 'M',
                'color': 'Onyx',
                'color_code': '#111111',
                'label': 'Onyx / M',
                'price_cents': 140000,
                'formatted_price': '140,000 ៛',
                'converted_price': 34.15,
                'stock_quantity': 6,
                'reserved_quantity': 0,
                'available_stock': 6,
                'is_in_stock': true,
              },
            ],
            'available_sizes': ['M'],
            'available_colors': [
              {'name': 'Onyx', 'code': '#111111'},
            ],
            'details': {
              'fabric': '100% Organic Cotton',
              'care': 'Cold wash',
              'fit': 'Boxy',
              'shipping': 'Free >200k',
            },
            'detail_tabs': [
              {'key': 'description', 'title': 'Description', 'content': 'Desc'},
              {'key': 'fabric', 'title': 'Fabric & Material', 'content': '280 GSM'},
              {'key': 'care', 'title': 'Care Instructions', 'content': 'Cold wash'},
              {'key': 'fit', 'title': 'Fit & Sizing', 'content': 'Boxy fit'},
              {'key': 'shipping', 'title': 'Shipping & Delivery', 'content': 'Free >200k'},
            ],
            'reviews': [
              {
                'id': 5,
                'product_id': 10,
                'user_id': 2,
                'author_name': 'Vannak',
                'rating': 5,
                'title': 'Solid drape',
                'body': 'Super clean collar and heavy fabric.',
                'is_verified_purchase': true,
                'created_at': '2026-11-20T10:00:00Z',
                'formatted_date': 'Nov 20, 2026',
              },
            ],
          },
          'has_purchased': true,
          'in_wishlist': false,
          'related_products': [],
        });
      }),
    );

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        child: const ProductDetailScreen(slug: 'arch-tee'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Architectural Heavyweight Tee'), findsOneWidget);
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Fabric & Material'), findsOneWidget);
    expect(find.text('Care Instructions'), findsOneWidget);
    expect(find.text('Fit & Sizing'), findsOneWidget);
    expect(find.text('Shipping & Delivery'), findsOneWidget);
    expect(find.text('Verified Buyer'), findsOneWidget);

    await tester.ensureVisible(find.text('Size Guide').first);
    await tester.tap(find.text('Size Guide').first);
    await tester.pumpAndSettle();
    expect(find.text('Heavyweight T-Shirts & Tops (S–XL)'), findsOneWidget);
  });

  testWidgets('ResetScaffold enforces white status bar icons in Light Mode',
      (tester) async {
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((_) async => jsonMockResponse(<String, dynamic>{})),
    );

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        child: const ResetScaffold(
          body: SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarColor, Colors.transparent);
    expect(region.value.statusBarIconBrightness, Brightness.light);
    expect(region.value.statusBarBrightness, Brightness.dark);
    expect(region.value.systemNavigationBarIconBrightness, Brightness.dark);
  });

  testWidgets(
      'ResetScaffold renders solid Apple-style floating navbar and detached search on mobile',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient(
        (_) async => jsonMockResponse(<String, dynamic>{
          'popular_searches': <String>[],
          'categories': <dynamic>[],
          'products': <dynamic>[],
        }),
      ),
    );
    final nav = AppNavigationProvider();
    final cart = CartProvider(apiClient)
      ..hydrateFromPayload(
        CartPayloadDto.fromJson(<String, dynamic>{'item_count': 3}),
      );

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        navProvider: nav,
        cartProvider: cart,
        wrapInScaffold: false,
        child: const ResetScaffold(
          showBottomNav: true,
          body: SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(find.byIcon(Icons.search), findsNothing);

    final pillFinder = find.byKey(const ValueKey<String>('apple-floating-nav-pill'));
    final searchFinder =
        find.byKey(const ValueKey<String>('apple-floating-search-button'));
    expect(pillFinder, findsOneWidget);
    expect(searchFinder, findsOneWidget);

    final pillDecor =
        tester.widget<DecoratedBox>(pillFinder).decoration as BoxDecoration;
    final searchDecor =
        tester.widget<DecoratedBox>(searchFinder).decoration as BoxDecoration;
    expect(pillDecor.color, AppColors.pureWhite);
    expect(pillDecor.color?.a, 1.0);
    expect(searchDecor.shape, BoxShape.circle);
    expect(searchDecor.color, AppColors.pureWhite);
    expect(searchDecor.color?.a, 1.0);

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Shop'), findsOneWidget);
    expect(find.text('Bag'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);
    expect(
      find.descendant(of: pillFinder, matching: find.text('3')),
      findsOneWidget,
    );

    await tester.tap(find.text('Shop'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(nav.tabIndex, 1);

    await tester.tap(find.text('Bag'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(nav.tabIndex, 2);

    await tester.tap(find.text('Account'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(nav.tabIndex, 3);

    await tester.tap(searchFinder);
    await tester.pumpAndSettle();
    expect(find.byType(SearchModal), findsOneWidget);
  });

  testWidgets(
      'Apple-style floating navbar supports Dark Mode and Khmer locale cleanly at 360px',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((_) async => jsonMockResponse(<String, dynamic>{})),
    );
    final settings = AppSettingsProvider(storage);
    await settings.setLocale('km');

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        settingsProvider: settings,
        brightness: Brightness.dark,
        locale: 'km',
        wrapInScaffold: false,
        child: const ResetScaffold(
          showBottomNav: true,
          body: SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(find.byIcon(Icons.search), findsNothing);
    expect(find.text('ទំព័រដើម'), findsOneWidget);
    expect(find.text('ទំនិញ'), findsOneWidget);
    expect(find.text('កន្ត្រក'), findsOneWidget);
    expect(find.text('គណនី'), findsOneWidget);

    final pillFinder = find.byKey(const ValueKey<String>('apple-floating-nav-pill'));
    final pillDecor =
        tester.widget<DecoratedBox>(pillFinder).decoration as BoxDecoration;
    expect(pillDecor.color, AppColors.softCharcoal);
    expect(pillDecor.color?.a, 1.0);
  });

  testWidgets(
      'ResetErrorBanner translates raw host lookup failures into friendly EN & Khmer offline states without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((_) async => jsonMockResponse(<String, dynamic>{})),
    );
    var retried = false;

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ResetErrorBanner(
            message:
                "Failed host lookup: 'input-mazda-path-understand.trycloudflare.com'",
            onRetry: () => retried = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Failed host lookup'), findsNothing);
    expect(find.textContaining('trycloudflare.com'), findsNothing);
    expect(find.text('Store is currently offline'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);

    await tester.tap(find.text('Try Again'));
    expect(retried, isTrue);

    final settingsKm = AppSettingsProvider(storage);
    await settingsKm.setLocale('km');
    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        settingsProvider: settingsKm,
        brightness: Brightness.dark,
        locale: 'km',
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ResetErrorBanner(
            message: 'Connection refused',
            onRetry: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('មិនអាចភ្ជាប់ទៅហាងបានទេ'), findsOneWidget);
    expect(find.text('ព្យាយាមម្តងទៀត'), findsOneWidget);
  });

  testWidgets(
      'AnnouncementBar respects Firebase Remote Config visibility, custom EN/KM banners, and background color',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((_) async => jsonMockResponse(<String, dynamic>{})),
    );
    final remoteConfig = FirebaseRemoteConfigService(
      overrideConfig: const PromoBannerConfig(
        enabled: true,
        bannerEn: 'FLASH DROP — 15% OFF HOODIES',
        bannerKm: 'ប្រម៉ូសិនពិសេស — បញ្ចុះតម្លៃ 15%',
        backgroundHex: '#E65100',
        hasRemoteEnabled: true,
        hasRemoteBannerEn: true,
        hasRemoteBannerKm: true,
        hasRemoteBackgroundHex: true,
      ),
    );
    final bootstrap = BootstrapProvider(
      apiClient,
      remoteConfigService: remoteConfig,
    );
    final settings = AppSettingsProvider(storage);

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        settingsProvider: settings,
        bootstrapProvider: bootstrap,
        child: AnnouncementBar(onSettingsChanged: () {}),
      ),
    );
    await tester.pump();

    expect(find.text('FLASH DROP — 15% OFF HOODIES'), findsOneWidget);
    final container = tester.widget<Container>(find.byType(Container).first);
    expect(container.color, AppColors.terracotta);

    // Switch to Khmer
    await settings.setLocale('km');
    await tester.pump();
    expect(find.text('ប្រម៉ូសិនពិសេស — បញ្ចុះតម្លៃ 15%'), findsOneWidget);

    // Disable promo banner via Remote Config -> hides on mobile cleanly
    remoteConfig.setTestConfig(
      const PromoBannerConfig(
        enabled: false,
        bannerEn: 'Hidden',
        bannerKm: 'Hidden KM',
        backgroundHex: '#111111',
        hasRemoteEnabled: true,
      ),
    );
    await settings.setLocale('en');
    await tester.pump();
    expect(find.text('Hidden'), findsNothing);
    expect(find.byType(Container), findsNothing);

    // On Desktop (1440x900), bar remains for controls while promo text stays hidden
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pump();
    expect(find.text('Hidden'), findsNothing);
    expect(find.text('LIGHT'), findsOneWidget);
    expect(find.text('EN'), findsOneWidget);
    expect(tester.takeException(), isNull);
    bootstrap.dispose();
  });

  testWidgets(
      'OrdersScreen and OrderDetailScreen render Live Firestore Sync badge and update status & tracking in real time',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = await AppStorage.create();
    await storage.setAuthToken('rst_token_123');
    await storage.setUserJson(<String, dynamic>{
      'id': 7,
      'name': 'Dara',
      'email': 'dara@reset.store',
      'phone': '012345678',
      'role': 'customer',
      'email_verified_at': null,
      'created_at': '2026-12-06T00:00:00Z',
      'firebase_uid': 'fb_uid_customer_1',
    });

    final orderSummaryJson = <String, dynamic>{
      'id': 88,
      'number': 'RST-2026-00088',
      'status': 'pending_payment',
      'status_label': 'Pending Payment',
      'status_color': 'warning',
      'currency': 'KHR',
      'exchange_rate': 4100,
      'subtotal_cents': 140000,
      'formatted_subtotal': '140,000 ៛',
      'discount_cents': 0,
      'formatted_discount': '0 ៛',
      'discount_code': null,
      'shipping_fee_cents': 0,
      'formatted_shipping': '0 ៛',
      'shipping_method': 'standard',
      'total_cents': 140000,
      'formatted_total': '140,000 ៛',
      'total_charged_currency_amount': 140000,
      'formatted_charged_total': '140,000 ៛',
      'equivalent_khr_amount': 140000,
      'formatted_equivalent_khr': '140,000 ៛',
      'equivalent_usd_amount': 34.15,
      'formatted_equivalent_usd': '\$34.15',
      'items_count': 1,
      'preview_item_names': const <String>['RESET Boxy Tee'],
      'can_pay_now': true,
      'created_at': '2026-12-06T09:00:00Z',
      'formatted_created_at': 'Dec 06, 2026',
      'paid_at': null,
    };

    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v1/account/orders') {
          return jsonMockResponse(<String, dynamic>{
            'data': <Map<String, dynamic>>[orderSummaryJson],
            'meta': <String, dynamic>{
              'current_page': 1,
              'last_page': 1,
              'per_page': 10,
              'total': 1,
              'from': 1,
              'to': 1,
              'has_more_pages': false,
            },
          });
        }
        if (request.url.path == '/api/v1/account/orders/RST-2026-00088') {
          return jsonMockResponse(<String, dynamic>{
            'order_access_token': 'hmac_88',
            'order': <String, dynamic>{
              ...orderSummaryJson,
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
              'status_timeline': <Map<String, dynamic>>[
                <String, dynamic>{
                  'key': 'pending_payment',
                  'label': 'Pending Payment',
                  'completed': false,
                  'active': true,
                  'timestamp': '2026-12-06T09:00:00Z',
                },
              ],
            },
          });
        }
        return jsonMockResponse(<String, dynamic>{}, 404);
      }),
    );

    final ordersController =
        StreamController<List<Map<String, dynamic>>>.broadcast();
    final detailController = StreamController<Map<String, dynamic>?>.broadcast();
    addTearDown(() async {
      await ordersController.close();
      await detailController.close();
    });

    final fakeFirestore = _FakeFirestoreStorefrontService(
      ordersController: ordersController,
      orderDetailController: detailController,
    );
    final auth = AuthProvider(apiClient: apiClient, storage: storage);

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        authProvider: auth,
        wrapInScaffold: false,
        child: OrdersScreen(firestoreService: fakeFirestore),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Firestore Sync'), findsOneWidget);
    expect(find.text('Pending Payment'), findsOneWidget);

    ordersController.add(<Map<String, dynamic>>[
      <String, dynamic>{
        'number': 'RST-2026-00088',
        'status': 'shipped',
        'tracking_number': 'JT-LIVE-888',
        'shipping_carrier': 'J&T Express',
      },
    ]);
    await tester.pumpAndSettle();

    expect(find.text('Shipped / In Transit'), findsOneWidget);
    expect(find.textContaining('JT-LIVE-888'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        authProvider: auth,
        wrapInScaffold: false,
        child: OrderDetailScreen(
          orderNumber: 'RST-2026-00088',
          firestoreService: fakeFirestore,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Firestore Sync'), findsOneWidget);
    detailController.add(<String, dynamic>{
      'number': 'RST-2026-00088',
      'status': 'delivered',
      'shipping_carrier': 'J&T Express',
      'tracking_number': 'JT-LIVE-888',
      'delivered_at': '2026-12-06T14:00:00Z',
    });
    await tester.pumpAndSettle();

    expect(find.text('Delivered'), findsNWidgets(2));
    expect(find.textContaining('JT-LIVE-888'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'LoginScreen, RegisterScreen, AccountHubScreen, and ForgotPasswordScreen render Google Sign-In and reset flows without overflow at 360px',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/forgot-password') {
          return jsonMockResponse(<String, dynamic>{
            'message': 'passwords.sent',
            'status': 'passwords.sent',
          });
        }
        return jsonMockResponse(<String, dynamic>{});
      }),
    );
    final auth = AuthProvider(
      apiClient: apiClient,
      storage: storage,
      firebaseAuthService: FirebaseAuthService(
        onGoogleSignInOverride: () async => const FirebaseAuthUserSession(
          uid: 'g-uid-widget',
          email: 'widget@reset.store',
          displayName: 'Widget User',
          idToken: 'widget-id-token',
        ),
      ),
    );

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        authProvider: auth,
        wrapInScaffold: false,
        child: const LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Forgot your password?'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        authProvider: auth,
        wrapInScaffold: false,
        child: const RegisterScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        authProvider: auth,
        child: const AccountHubScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Forgot your password?'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        authProvider: auth,
        wrapInScaffold: false,
        child: const ForgotPasswordScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'buyer@reset.store');
    await tester.tap(find.text('Send Reset Link'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('We have sent a password reset link to your email'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('MainShell silently refreshes cart when switching to Bag tab',
      (tester) async {
    var cartFetches = 0;
    final storage = await AppStorage.create();
    final apiClient = ApiClient(
      storage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/api/v1/cart')) {
          cartFetches += 1;
          return jsonMockResponse(<String, dynamic>{
            'cart': <String, dynamic>{
              'currency': 'KHR',
              'exchange_rate': 4100,
              'item_count': cartFetches,
              'items': const <dynamic>[],
            },
          });
        }
        if (request.url.path.endsWith('/api/v1/home')) {
          return jsonMockResponse(<String, dynamic>{
            'featured_categories': const <dynamic>[],
            'new_arrivals': const <dynamic>[],
            'best_sellers': const <dynamic>[],
          });
        }
        return jsonMockResponse(<String, dynamic>{});
      }),
    );

    final nav = AppNavigationProvider();
    final cart = CartProvider(apiClient);
    final auth = AuthProvider(apiClient: apiClient, storage: storage);
    final settings = AppSettingsProvider(storage);
    final bootstrap = BootstrapProvider(apiClient);

    await tester.pumpWidget(
      await _wrapApp(
        apiClient: apiClient,
        storage: storage,
        navProvider: nav,
        cartProvider: cart,
        authProvider: auth,
        settingsProvider: settings,
        bootstrapProvider: bootstrap,
        wrapInScaffold: false,
        child: const MainShell(),
      ),
    );
    await tester.pumpAndSettle();

    expect(cartFetches, 0);
    nav.selectTab(2);
    await tester.pumpAndSettle();

    expect(cartFetches, 1);
    expect(cart.itemCount, 1);
    expect(tester.takeException(), isNull);
  });
}
