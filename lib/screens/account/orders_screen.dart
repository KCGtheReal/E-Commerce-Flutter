import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exceptions.dart';
import '../../core/firebase/firestore_storefront_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/json_helpers.dart';
import '../../models/common_models.dart';
import '../../models/order_payment_models.dart';
import '../../providers/app_navigation_provider.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common_states.dart';
import '../../widgets/reset_scaffold.dart';
import '../payment/khqr_payment_screen.dart';
import 'order_detail_screen.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key, this.firestoreService});

  final FirestoreStorefrontService? firestoreService;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final List<OrderSummaryDto> _orders = <OrderSummaryDto>[];
  final Map<String, Map<String, dynamic>> _liveSnapshotsByNumber =
      <String, Map<String, dynamic>>{};

  StreamSubscription<List<Map<String, dynamic>>>? _ordersSub;
  String? _subscribedUid;
  bool _isLiveFirestoreSync = false;
  bool _refreshingFromStream = false;

  PaginationMeta? _meta;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _errorMessage;

  FirestoreStorefrontService _resolveFirestoreService() {
    if (widget.firestoreService != null) {
      return widget.firestoreService!;
    }
    try {
      return context.read<FirestoreStorefrontService>();
    } catch (_) {
      return FirestoreStorefrontService();
    }
  }

  @override
  void initState() {
    super.initState();
    _loadOrders(page: 1, reset: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFirestoreSubscription();
  }

  void _syncFirestoreSubscription() {
    final firebaseUid = context.watch<AuthProvider>().user?.firebaseUid?.trim();
    final firestore = _resolveFirestoreService();

    if (firebaseUid == null || firebaseUid.isEmpty || !firestore.isAvailable) {
      if (_ordersSub != null || _isLiveFirestoreSync) {
        _ordersSub?.cancel();
        _ordersSub = null;
        _subscribedUid = null;
        if (mounted) {
          setState(() => _isLiveFirestoreSync = false);
        }
      }
      return;
    }

    if (_subscribedUid == firebaseUid && _ordersSub != null) {
      return;
    }

    _ordersSub?.cancel();
    _subscribedUid = firebaseUid;
    _isLiveFirestoreSync = true;

    _ordersSub = firestore.watchCustomerOrders(firebaseUid).listen(
      (docs) {
        if (!mounted) {
          return;
        }
        final locale = context.read<AppSettingsProvider>().locale;
        var hasUnloadedOrder = false;
        setState(() {
          _isLiveFirestoreSync = true;
          for (final doc in docs) {
            final number = asNullableString(doc['number']);
            if (number == null) {
              continue;
            }
            _liveSnapshotsByNumber[number] = doc;
            final index = _orders.indexWhere((o) => o.number == number);
            if (index >= 0) {
              _orders[index] = _orders[index].mergeFirestoreSnapshot(
                doc,
                locale: locale,
              );
            } else {
              hasUnloadedOrder = true;
            }
          }
        });
        if (hasUnloadedOrder && !_isLoading && !_refreshingFromStream) {
          _refreshOrdersSilently();
        }
      },
      onError: (Object error) {
        debugPrint('Firestore customer orders stream warning: $error');
        if (mounted) {
          setState(() => _isLiveFirestoreSync = false);
        }
      },
    );
  }

  Future<void> _refreshOrdersSilently() async {
    _refreshingFromStream = true;
    try {
      final res = await context.read<ApiClient>().getOrders(page: 1);
      if (!mounted) {
        return;
      }
      final locale = context.read<AppSettingsProvider>().locale;
      setState(() {
        _orders
          ..clear()
          ..addAll(_applyLiveSnapshots(res.data, locale: locale));
        _meta = res.meta;
      });
    } catch (e) {
      debugPrint('Silent order list refresh skipped: $e');
    } finally {
      _refreshingFromStream = false;
    }
  }

  List<OrderSummaryDto> _applyLiveSnapshots(
    List<OrderSummaryDto> rows, {
    required String locale,
  }) {
    if (_liveSnapshotsByNumber.isEmpty) {
      return rows;
    }
    return rows.map((order) {
      final liveDoc = _liveSnapshotsByNumber[order.number];
      if (liveDoc == null) {
        return order;
      }
      return order.mergeFirestoreSnapshot(liveDoc, locale: locale);
    }).toList();
  }

  Future<void> _loadOrders({required int page, bool reset = false}) async {
    setState(() {
      if (reset) {
        _isLoading = true;
      } else {
        _isLoadingMore = true;
      }
      _errorMessage = null;
    });
    try {
      final res = await context.read<ApiClient>().getOrders(page: page);
      if (!mounted) {
        return;
      }
      final locale = context.read<AppSettingsProvider>().locale;
      final merged = _applyLiveSnapshots(res.data, locale: locale);
      setState(() {
        if (reset) {
          _orders.clear();
        }
        _orders.addAll(merged);
        _meta = res.meta;
        _isLoading = false;
        _isLoadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  @override
  void dispose() {
    _ordersSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final settings = context.watch<AppSettingsProvider>();
    final strings = settings.strings;

    return ResetScaffold(
      showBackButton: true,
      title: strings.get('account_orders'),
      onRefreshContext: () => _loadOrders(page: 1, reset: true),
      body: RefreshIndicator(
        onRefresh: () => _loadOrders(page: 1, reset: true),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 840),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              strings.get('account_orders'),
                              style: AppTheme.displayStyle(
                                locale: settings.locale,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: palette.textPrimary,
                              ),
                            ),
                            if (_isLiveFirestoreSync)
                              SemanticStatusBadge(
                                label: strings.get('live_firestore_sync'),
                                colorKey: 'success',
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          strings.get('account_orders_desc'),
                          style: AppTheme.bodyStyle(
                            locale: settings.locale,
                            fontSize: 13.5,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (_isLoading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 64),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_errorMessage != null)
                          ResetErrorBanner(
                            message: _errorMessage!,
                            onRetry: () => _loadOrders(page: 1, reset: true),
                          )
                        else if (_orders.isEmpty)
                          ResetEmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: strings.get('account_no_orders'),
                            subtitle: strings.get('account_orders_desc'),
                            ctaLabel: strings.get('cart_empty_cta'),
                            onCtaPressed: () {
                              Navigator.of(context)
                                  .popUntil((route) => route.isFirst);
                              context.read<AppNavigationProvider>().openShop();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (!_isLoading && _errorMessage == null && _orders.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: _orders.length,
                  itemBuilder: (context, index) {
                    final order = _orders[index];
                    final liveTracking = asNullableString(
                      _liveSnapshotsByNumber[order.number]?['tracking_number'],
                    );
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 840),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: palette.cardSurface,
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                            border: Border.all(color: palette.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      '#${order.number}',
                                      style: AppTheme.monoStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: palette.textPrimary,
                                      ),
                                    ),
                                  ),
                                  SemanticStatusBadge(
                                    label: order.statusLabel,
                                    colorKey: order.statusColor,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${order.formattedCreatedAt} • ${order.itemsCount} ${order.itemsCount == 1 ? strings.get('item_singular') : strings.get('items_count')}',
                                style: AppTheme.bodyStyle(
                                  locale: settings.locale,
                                  fontSize: 12,
                                  color: palette.textSecondary,
                                ),
                              ),
                              if (liveTracking != null) ...<Widget>[
                                const SizedBox(height: 6),
                                Text(
                                  '${strings.get('order_tracking_number')}: $liveTracking',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.monoStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.accent,
                                  ),
                                ),
                              ],
                              if (order.previewItemNames.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 6),
                                Text(
                                  order.previewItemNames.join(', '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.bodyStyle(
                                    locale: settings.locale,
                                    fontSize: 13,
                                    color: palette.textPrimary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              Divider(color: palette.borderSubtle),
                              const SizedBox(height: 10),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          order.formattedTotal,
                                          style: AppTheme.monoStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: palette.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          '${order.formattedEquivalentKhr} / ${order.formattedEquivalentUsd}',
                                          style: AppTheme.monoStyle(
                                            fontSize: 10.5,
                                            color: palette.textTertiary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (order.canPayNow) ...<Widget>[
                                    ElevatedButton(
                                      onPressed: () {
                                        Navigator.of(context)
                                            .push(
                                              MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    KhqrPaymentScreen(
                                                  orderNumber: order.number,
                                                ),
                                              ),
                                            )
                                            .then(
                                              (_) => _loadOrders(
                                                page: 1,
                                                reset: true,
                                              ),
                                            );
                                      },
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.terracotta,
                                        foregroundColor: AppColors.pureWhite,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                      ),
                                      child: Text(
                                        strings.get('account_pay_now'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  OutlinedButton(
                                    onPressed: () {
                                      Navigator.of(context)
                                          .push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => OrderDetailScreen(
                                                orderNumber: order.number,
                                                firestoreService:
                                                    widget.firestoreService,
                                              ),
                                            ),
                                          )
                                          .then(
                                            (_) => _loadOrders(
                                              page: 1,
                                              reset: true,
                                            ),
                                          );
                                    },
                                    child: Text(strings.get('account_details')),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (!_isLoading &&
                _errorMessage == null &&
                _meta != null &&
                _meta!.hasMorePages)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: OutlinedButton(
                      onPressed: _isLoadingMore
                          ? null
                          : () => _loadOrders(
                                page: _meta!.currentPage + 1,
                              ),
                      child: _isLoadingMore
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(strings.get('load_more')),
                    ),
                  ),
                ),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}
