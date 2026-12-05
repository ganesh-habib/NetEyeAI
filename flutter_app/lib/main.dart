import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';

import 'package:neteye_ai/models/prediction_response.dart';
import 'package:neteye_ai/models/workflow_state.dart';
import 'package:neteye_ai/providers/navigation_provider.dart';
import 'package:neteye_ai/providers/network_provider.dart';
import 'package:neteye_ai/telemetry_screen.dart';
import 'package:neteye_ai/utils/constants.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  if (kDebugMode && AppConstants.hasValidKey) {
    unawaited(_runStartupStyleDiag());
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => NavigationProvider()),
        ChangeNotifierProxyProvider<NavigationProvider, NetworkProvider>(
          create: (_) => NetworkProvider(),
          update: (_, navigationProvider, networkProvider) {
            return (networkProvider ?? NetworkProvider())
              ..updateNavigationProvider(navigationProvider);
          },
        ),
      ],
      child: const NetEyeAiApp(),
    ),
  );
}

Future<void> _runStartupStyleDiag() async {
  final styleUrl = AppConstants.mapStyleUrl;

  try {
    debugPrint('OFFLINE_DIAG: Starting direct HTTP Style Test...');

    final response = await http
        .get(Uri.parse(styleUrl))
        .timeout(const Duration(seconds: 5));

    debugPrint('OFFLINE_DIAG: Direct HTTP Status: ${response.statusCode}');

    if (response.statusCode == 403) {
      debugPrint('OFFLINE_DIAG: SERVER REJECTED request with 403.');
    } else if (response.statusCode == 200) {
      debugPrint('OFFLINE_DIAG: SERVER ACCEPTED request with 200.');
    }
  } catch (e) {
    debugPrint('OFFLINE_DIAG: Direct HTTP Exception: $e');
  }
}

// ============================================================
// APP
// ============================================================

class NetEyeAiApp extends StatelessWidget {
  const NetEyeAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NetEyeAI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFF0B1220),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4DA3FF),
          brightness: Brightness.dark,
          surface: const Color(0xFF111C2E),
          primary: const Color(0xFF4DA3FF),
          onPrimary: const Color(0xFFF4F7FC),
          onSurface: const Color(0xFFF4F7FC),
          error: const Color(0xFFFF6474),
        ),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF111C2E),
          foregroundColor: Color(0xFFF4F7FC),
          elevation: 0,
          centerTitle: true,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: const Color(0xFF111C2E),
          indicatorColor: const Color(0xFF4DA3FF).withAlpha(50),
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(color: Color(0xFFA9B7CB), fontSize: 12),
          ),
          iconTheme: WidgetStateProperty.all(
            const IconThemeData(color: Color(0xFFA9B7CB)),
          ),
        ),
        cardTheme: const CardThemeData(
          color: Color(0xFF18263B),
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        textTheme: const TextTheme(
          bodyLarge: TextStyle(color: Color(0xFFF4F7FC)),
          bodyMedium: TextStyle(color: Color(0xFFA9B7CB)),
          titleLarge: TextStyle(
            color: Color(0xFFF4F7FC),
            fontWeight: FontWeight.bold,
          ),
          titleMedium: TextStyle(
            color: Color(0xFFF4F7FC),
            fontWeight: FontWeight.w600,
          ),
          labelSmall: TextStyle(
            color: Color(0xFF4DA3FF),
            fontWeight: FontWeight.bold,
          ),
        ),
        listTileTheme: const ListTileThemeData(
          iconColor: Color(0xFF4DA3FF),
          textColor: Color(0xFFF4F7FC),
        ),
      ),
      home: const DashboardPage(),
    );
  }
}

// ============================================================
// DASHBOARD
// ============================================================

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final np = context.read<NetworkProvider>();
      np.startTracking();
      np.onConnectionRestored = () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Connection restored. Online Mode enabled.'),
            duration: Duration(seconds: 3),
            backgroundColor: Colors.green,
          ),
        );
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const _DashboardContent(),
      const _HistoryPage(),
      const _AlertsPage(),
      const _SettingsPage(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'NetEyeAI',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Telemetry Test',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const TelemetryScreen(),
                ),
              );
            },
            icon: const Icon(Icons.bug_report_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Consumer<NetworkProvider>(
        builder: (context, provider, child) {
          final showInternetBanner =
              !provider.isInternetConnected && !provider.userOptedOffline;
          final showBackendBanner =
              provider.isInternetConnected &&
              !provider.isBackendHealthy &&
              !provider.userOptedOffline;

          return Stack(
            children: [
              pages[_selectedTab],
              if (showInternetBanner)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Material(
                    elevation: 4,
                    color: const Color(0xFF2D1618),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.wifi_off, color: Color(0xFFFF6474)),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Internet connection lost. Online services may be unavailable.',
                              style: TextStyle(
                                color: Color(0xFFF4F7FC),
                                fontSize: 13,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              provider.switchToOfflineMode();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFFF6474),
                            ),
                            child: const Text(
                              'Switch to Offline Mode',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (showBackendBanner)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Material(
                    elevation: 4,
                    color: const Color(0xFF33230C),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_off, color: Color(0xFFF5B942)),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'AI Prediction Server is unreachable.',
                              style: TextStyle(
                                color: Color(0xFFF4F7FC),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (value) {
          setState(() {
            _selectedTab = value;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'History',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications),
            label: 'Alerts',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

// ============================================================
// DASHBOARD CONTENT
// ============================================================

class _DashboardContent extends StatefulWidget {
  const _DashboardContent();

  @override
  State<_DashboardContent> createState() => _DashboardContentState();
}

class _DashboardContentState extends State<_DashboardContent> {
  MapLibreMapController? _mapController;

  LatLng? _selectedDestination;
  String _selectedPlaceName = '';
  bool _isStartingNavigation = false;

  void _handleMapCreated(MapLibreMapController controller) {
    _mapController = controller;
  }

  void _onPlaceSelected(MapTilerSearchResult result) {
    setState(() {
      _selectedDestination = result.location;
      _selectedPlaceName = result.displayName;
    });

    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(result.location, 15.0),
    );
  }

  Future<void> _startNavigation() async {
    final destination = _selectedDestination;
    if (destination == null) {
      return;
    }

    final networkProvider = context.read<NetworkProvider>();
    final navigationProvider = context.read<NavigationProvider>();
    final currentPosition = networkProvider.currentPosition;

    if (currentPosition == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Waiting for your current GPS location.')),
      );
      return;
    }

    setState(() {
      _isStartingNavigation = true;
    });

    try {
      await navigationProvider.setDestination(
        destination,
        LatLng(currentPosition.latitude, currentPosition.longitude),
      );

      if (!mounted) return;

      setState(() {
        _isStartingNavigation = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Route calculated. Navigation started.')),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isStartingNavigation = false;
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Unable to calculate route: $e')));
    }
  }

  Future<void> _clearDestination() async {
    context.read<NavigationProvider>().clearDestination();

    if (!mounted) return;

    setState(() {
      _selectedDestination = null;
      _selectedPlaceName = '';
    });
  }

  void _recenterMap() {
    final currentPosition = context.read<NetworkProvider>().currentPosition;

    if (currentPosition == null || _mapController == null) {
      return;
    }

    _mapController!.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(currentPosition.latitude, currentPosition.longitude),
        15.0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final networkProvider = context.watch<NetworkProvider>();
    final navigationProvider = context.watch<NavigationProvider>();
    final currentPos = networkProvider.currentPosition;
    final prediction = networkProvider.latestPrediction;

    final displayedDestination =
        navigationProvider.destination ?? _selectedDestination;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // ======================================================
        // MAP + SEARCH
        // ======================================================
        SREMapSection(
          currentPos: currentPos,
          destination: displayedDestination,
          routePoints: navigationProvider.routePoints,
          selectedPlaceName: _selectedPlaceName,
          onMapCreated: _handleMapCreated,
          onPlaceSelected: _onPlaceSelected,
          onRecenter: _recenterMap,
          onClearDestination: _clearDestination,
        ),

        const SizedBox(height: 12),

        // ======================================================
        // DESTINATION / NAVIGATION CARD
        // ======================================================
        if (_selectedDestination != null &&
            !navigationProvider.isNavigationActive)
          _DestinationActionCard(
            placeName: _selectedPlaceName,
            destination: _selectedDestination!,
            isLoading: _isStartingNavigation,
            onStartNavigation: _startNavigation,
            onCancel: () {
              setState(() {
                _selectedDestination = null;
                _selectedPlaceName = '';
              });
            },
          ),

        if (navigationProvider.isNavigationActive)
          _NavigationStatusCard(
            placeName: _selectedPlaceName.isNotEmpty
                ? _selectedPlaceName
                : 'Destination',
            routePointCount: navigationProvider.routePoints.length,
            onClear: _clearDestination,
          ),

        if (navigationProvider.isNavigationActive &&
            navigationProvider.currentNavigationStep != null)
          Card(
            margin: const EdgeInsets.only(top: 12),
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: const Color(0xFF4DA3FF).withAlpha(30),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.turn_right_rounded,
                      color: Color(0xFF4DA3FF),
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          navigationProvider.distanceToNextManeuverMeters != null
                              ? (navigationProvider.distanceToNextManeuverMeters! >= 1000
                                  ? '${(navigationProvider.distanceToNextManeuverMeters! / 1000.0).toStringAsFixed(1)} km'
                                  : '${navigationProvider.distanceToNextManeuverMeters!.toStringAsFixed(0)} m')
                              : 'Next maneuver',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF4DA3FF),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          navigationProvider.currentNavigationStep!.instruction,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFF4F7FC),
                          ),
                        ),
                        if (navigationProvider
                            .currentNavigationStep!
                            .roadName
                            .isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              navigationProvider
                                  .currentNavigationStep!
                                  .roadName,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFFA9B7CB),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

        const SizedBox(height: 24),

        // ======================================================
        // UPCOMING
        // ======================================================
        Row(
          children: [
            Text(
              'Upcoming (2-5 km)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _getWorkflowColor(
                  networkProvider.workflowState,
                ).withAlpha(30),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                networkProvider.workflowState.label.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: _getWorkflowColor(networkProvider.workflowState),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // ======================================================
        // AI PREDICTION
        // ======================================================
        PredictionCard(
          prediction: prediction,
          theme: theme,
          workflowState: networkProvider.workflowState,
        ),

        const SizedBox(height: 20),

        // ======================================================
        // CURRENT STATUS
        // ======================================================
        Text(
          'Current status',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 10),

        MetricsGrid(networkProvider: networkProvider, currentPos: currentPos),

        const SizedBox(height: 24),

        // ======================================================
        // RECOMMENDATIONS
        // ======================================================
        Text('Recommendations', style: theme.textTheme.titleLarge),

        const SizedBox(height: 10),

        RecommendationCard(
          prediction: prediction,
          workflowState: networkProvider.workflowState,
        ),
      ],
    );
  }

  Color _getWorkflowColor(AppWorkflowState state) {
    switch (state) {
      case AppWorkflowState.online:
        return Colors.green;
      case AppWorkflowState.lowNetworkPredicted:
        return Colors.orange;
      case AppWorkflowState.preparingOfflineRoute:
        return Colors.blue;
      case AppWorkflowState.offlineNavigation:
        return Colors.red;
      case AppWorkflowState.networkRecovered:
        return Colors.purple;
      case AppWorkflowState.predictionUnavailable:
        return Colors.grey;
      case AppWorkflowState.routeTooShort:
        return Colors.blueGrey;
    }
  }
}

// ============================================================
// MAPTILER SEARCH RESULT
// ============================================================

class MapTilerSearchResult {
  final String id;
  final String displayName;
  final LatLng location;

  const MapTilerSearchResult({
    required this.id,
    required this.displayName,
    required this.location,
  });
}

// ============================================================
// MAPTILER SEARCH SERVICE
// ============================================================

class MapTilerSearchService {
  Future<List<MapTilerSearchResult>> search({
    required String query,
    LatLng? proximity,
  }) async {
    final cleanedQuery = query.trim();

    if (cleanedQuery.length < 2) {
      return [];
    }

    if (!AppConstants.hasValidKey) {
      debugPrint('MapTiler Search: API key missing.');
      return [];
    }

    final encodedQuery = Uri.encodeComponent(cleanedQuery);

    final queryParameters = <String, String>{
      'key': AppConstants.maptilerKey,
      'autocomplete': 'true',
      'limit': '8',
      'country': 'IN',
      if (proximity != null)
        'proximity': '${proximity.longitude},${proximity.latitude}',
      'language': 'en',
    };

    final uri = Uri.parse(
      'https://api.maptiler.com/geocoding/$encodedQuery.json',
    ).replace(queryParameters: queryParameters);

    debugPrint(
      'MapTiler Search: ${uri.toString().replaceAll(AppConstants.maptilerKey, '[HIDDEN]')}',
    );

    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 10));

      debugPrint('MapTiler Search status: ${response.statusCode}');

      if (response.statusCode != 200) {
        debugPrint('MapTiler Search error: ${response.body}');
        return [];
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final features = data['features'] as List<dynamic>?;

      if (features == null || features.isEmpty) {
        return [];
      }

      final results = <MapTilerSearchResult>[];

      for (final item in features) {
        if (item is! Map<String, dynamic>) {
          continue;
        }

        final geometry = item['geometry'] as Map<String, dynamic>?;
        final coordinates = geometry?['coordinates'];

        if (coordinates is! List || coordinates.length < 2) {
          continue;
        }

        final longitude = (coordinates[0] as num).toDouble();
        final latitude = (coordinates[1] as num).toDouble();
        final properties = item['properties'] as Map<String, dynamic>? ?? {};

        String displayName = '';
        final label = properties['label'];
        final name = properties['name'];
        final placeName = properties['place_name'];
        final textValue = item['text'];

        if (label is String && label.isNotEmpty) {
          displayName = label;
        } else if (placeName is String && placeName.isNotEmpty) {
          displayName = placeName;
        } else if (name is String && name.isNotEmpty) {
          displayName = name;
        } else if (textValue is String && textValue.isNotEmpty) {
          displayName = textValue;
        } else {
          displayName = cleanedQuery;
        }

        final id = item['id']?.toString() ?? '${latitude}_$longitude';

        results.add(
          MapTilerSearchResult(
            id: id,
            displayName: displayName,
            location: LatLng(latitude, longitude),
          ),
        );
      }

      return results;
    } catch (e) {
      debugPrint('MapTiler Search exception: $e');
      return [];
    }
  }
}

// ============================================================
// MAP SECTION
// ============================================================

class SREMapSection extends StatefulWidget {
  const SREMapSection({
    super.key,
    required this.currentPos,
    required this.onMapCreated,
    required this.onPlaceSelected,
    required this.onRecenter,
    required this.onClearDestination,
    this.destination,
    this.routePoints = const [],
    this.selectedPlaceName = '',
  });

  final dynamic currentPos;
  final LatLng? destination;
  final List<LatLng> routePoints;
  final String selectedPlaceName;
  final Function(MapLibreMapController) onMapCreated;
  final Function(MapTilerSearchResult) onPlaceSelected;
  final VoidCallback onRecenter;
  final VoidCallback onClearDestination;

  @override
  State<SREMapSection> createState() => _SREMapSectionState();
}

class _SREMapSectionState extends State<SREMapSection> {
  MapLibreMapController? _controller;
  bool _isStyleLoaded = false;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchTimer;

  final MapTilerSearchService _searchService = MapTilerSearchService();
  List<MapTilerSearchResult> _searchResults = [];
  bool _isSearching = false;
  bool _showSearchResults = false;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SREMapSection oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (_controller == null || !_isStyleLoaded) {
      return;
    }

    if (oldWidget.destination != widget.destination) {
      _updateDestinationMarker();
    }

    if (oldWidget.routePoints != widget.routePoints) {
      _drawRoute();
    }
  }

  void _onSearchChanged(String value) {
    _searchTimer?.cancel();

    final query = value.trim();

    if (!AppConstants.hasValidKey && query.length >= 2) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('MapTiler API key missing. Configure --dart-define-from-file=env.json'),
          duration: Duration(seconds: 3),
        ),
      );
    }

    if (query.length < 2) {
      setState(() {
        _searchResults = [];
        _showSearchResults = false;
        _isSearching = false;
      });
      return;
    }

    setState(() {
      _showSearchResults = true;
    });

    _searchTimer = Timer(const Duration(milliseconds: 450), () {
      _performSearch(query);
    });
  }

  Future<void> _performSearch(String query) async {
    if (!mounted) return;

    setState(() {
      _isSearching = true;
      _showSearchResults = true;
    });

    LatLng? proximity;
    final current = widget.currentPos;
    if (current != null) {
      proximity = LatLng(current.latitude, current.longitude);
    }

    final results = await _searchService.search(
      query: query,
      proximity: proximity,
    );

    if (!mounted) return;

    setState(() {
      _searchResults = results;
      _isSearching = false;
    });
  }

  void _selectSearchResult(MapTilerSearchResult result) {
    _searchController.text = result.displayName;
    _searchFocusNode.unfocus();

    setState(() {
      _showSearchResults = false;
      _searchResults = [];
    });

    widget.onPlaceSelected(result);

    _controller?.animateCamera(
      CameraUpdate.newLatLngZoom(result.location, 15.0),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    _searchTimer?.cancel();

    setState(() {
      _searchResults = [];
      _showSearchResults = false;
      _isSearching = false;
    });

    _searchFocusNode.unfocus();
  }

  void _onMapCreated(MapLibreMapController controller) {
    debugPrint('MapLibre: onMapCreated called');
    _controller = controller;
    widget.onMapCreated(controller);
  }

  void _onStyleLoaded() {
    debugPrint('MapLibre: onStyleLoadedCallback fired.');
    _isStyleLoaded = true;
    _updateDestinationMarker();
    _drawRoute();
  }

  Future<void> _updateDestinationMarker() async {
    final controller = _controller;
    if (controller == null || !_isStyleLoaded) {
      return;
    }

    try {
      await controller.clearCircles();

      final destination = widget.destination;
      if (destination == null) {
        return;
      }

      await controller.addCircle(
        CircleOptions(
          geometry: destination,
          circleRadius: 10.0,
          circleColor: '#1565C0',
          circleOpacity: 1.0,
          circleStrokeWidth: 3.0,
          circleStrokeColor: '#FFFFFF',
          circleStrokeOpacity: 1.0,
        ),
      );

      debugPrint('MapLibre: Destination marker added.');
    } catch (e) {
      debugPrint('MapLibre: Destination marker error: $e');
    }
  }

  Future<void> _drawRoute() async {
    final controller = _controller;
    if (controller == null || !_isStyleLoaded) {
      return;
    }

    try {
      await controller.clearLines();

      if (widget.routePoints.isEmpty) {
        return;
      }

      debugPrint(
        'MapLibre: Drawing route with ${widget.routePoints.length} points.',
      );

      await controller.addLine(
        LineOptions(
          geometry: widget.routePoints,
          lineColor: '#1565C0',
          lineWidth: 5.0,
          lineOpacity: 0.85,
        ),
      );

      debugPrint('MapLibre: Route line added.');

      if (widget.routePoints.length >= 2) {
        _fitRouteToScreen();
      }
    } catch (e) {
      debugPrint('MapLibre: Route drawing error: $e');
    }
  }

  void _fitRouteToScreen() {
    final controller = _controller;
    if (controller == null || widget.routePoints.length < 2) {
      return;
    }

    double minLat = widget.routePoints.first.latitude;
    double maxLat = widget.routePoints.first.latitude;
    double minLng = widget.routePoints.first.longitude;
    double maxLng = widget.routePoints.first.longitude;

    for (final point in widget.routePoints) {
      minLat = min(minLat, point.latitude);
      maxLat = max(maxLat, point.latitude);
      minLng = min(minLng, point.longitude);
      maxLng = max(maxLng, point.longitude);
    }

    if ((maxLat - minLat).abs() < 0.001) {
      minLat -= 0.001;
      maxLat += 0.001;
    }

    if ((maxLng - minLng).abs() < 0.001) {
      minLng -= 0.001;
      maxLng += 0.001;
    }

    final bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );

    Future.delayed(const Duration(milliseconds: 100), () {
      if (!mounted || _controller == null) {
        return;
      }

      try {
        _controller!.animateCamera(
          CameraUpdate.newLatLngBounds(
            bounds,
            left: 40,
            top: 110,
            right: 40,
            bottom: 80,
          ),
        );
      } catch (e) {
        debugPrint('MapLibre: Fit route error: $e');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final styleUrl = AppConstants.mapStyleUrl;

    return Container(
      height: MediaQuery.of(context).size.height * 0.45,
      decoration: BoxDecoration(
        color: const Color(0xFF111C2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF18263B), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: !AppConstants.hasValidKey
                ? Container(
                    color: const Color(0xFF111C2E),
                    child: const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16.0),
                        child: Text(
                          'MapTiler Key MISSING\n\nPlease run the app with:\nflutter run --dart-define=MAPTILER_API_KEY=your_key\n\nOr configure it in your IDE launch settings.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFFFF6474),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  )
                : widget.currentPos == null
                ? const Center(child: CircularProgressIndicator())
                : MapLibreMap(
                    onMapCreated: _onMapCreated,
                    onStyleLoadedCallback: _onStyleLoaded,
                    initialCameraPosition: CameraPosition(
                      target: LatLng(
                        widget.currentPos.latitude,
                        widget.currentPos.longitude,
                      ),
                      zoom: 14.0,
                    ),
                    styleString: styleUrl,
                    myLocationEnabled: true,
                    trackCameraPosition: true,
                    compassEnabled: true,
                    dragEnabled: true,
                    doubleClickZoomEnabled: true,
                    rotateGesturesEnabled: true,
                    scrollGesturesEnabled: true,
                    tiltGesturesEnabled: true,
                    zoomGesturesEnabled: true,
                    gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                      Factory<OneSequenceGestureRecognizer>(
                        () => EagerGestureRecognizer(),
                      ),
                    },
                    onMapClick: null,
                    onMapLongClick: null,
                  ),
          ),

          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: _MapSearchBar(
              controller: _searchController,
              focusNode: _searchFocusNode,
              isSearching: _isSearching,
              onChanged: _onSearchChanged,
              onClear: _clearSearch,
              onSubmitted: (value) {
                if (_searchResults.isNotEmpty) {
                  _selectSearchResult(_searchResults.first);
                }
              },
            ),
          ),

          if (_showSearchResults && _searchResults.isNotEmpty)
            Positioned(
              top: 68,
              left: 12,
              right: 12,
              child: _SearchResultsPanel(
                results: _searchResults,
                onSelected: _selectSearchResult,
              ),
            ),

          if (_showSearchResults &&
              !_isSearching &&
              _searchResults.isEmpty &&
              _searchController.text.trim().length >= 2)
            Positioned(
              top: 68,
              left: 12,
              right: 12,
              child: Material(
                elevation: 5,
                color: const Color(0xFF18263B),
                borderRadius: BorderRadius.circular(14),
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(Icons.search_off, color: Color(0xFFA9B7CB)),
                      SizedBox(width: 10),
                      Text(
                        'No places found',
                        style: TextStyle(color: Color(0xFFF4F7FC)),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          Positioned(
            right: 12,
            bottom: 68,
            child: FloatingActionButton.small(
              heroTag: 'neteye_recenter_button',
              onPressed: widget.onRecenter,
              backgroundColor: const Color(0xFF18263B),
              foregroundColor: const Color(0xFF4DA3FF),
              child: const Icon(Icons.my_location),
            ),
          ),

          if (widget.destination != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _DestinationMapLabel(
                name: widget.selectedPlaceName.isNotEmpty
                    ? widget.selectedPlaceName
                    : 'Destination',
                onClear: widget.onClearDestination,
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================
// SEARCH BAR
// ============================================================

class _MapSearchBar extends StatelessWidget {
  const _MapSearchBar({
    required this.controller,
    required this.focusNode,
    required this.isSearching,
    required this.onChanged,
    required this.onClear,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSearching;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      color: const Color(0xFF18263B),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        style: const TextStyle(color: Color(0xFFF4F7FC)),
        cursorColor: const Color(0xFF4DA3FF),
        decoration: InputDecoration(
          hintText: 'Search destination...',
          hintStyle: const TextStyle(color: Color(0xFFA9B7CB)),
          prefixIcon: const Icon(Icons.search, color: Color(0xFFA9B7CB)),
          suffixIcon: isSearching
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF4DA3FF),
                    ),
                  ),
                )
              : (controller.text.isNotEmpty
                    ? IconButton(
                        onPressed: onClear,
                        icon: const Icon(Icons.close, color: Color(0xFFA9B7CB)),
                      )
                    : null),
          filled: true,
          fillColor: const Color(0xFF18263B),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF4DA3FF), width: 1.5),
          ),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 14,
            horizontal: 8,
          ),
        ),
      ),
    );
  }
}

// ============================================================
// SEARCH RESULTS PANEL
// ============================================================

class _SearchResultsPanel extends StatelessWidget {
  const _SearchResultsPanel({required this.results, required this.onSelected});

  final List<MapTilerSearchResult> results;
  final Function(MapTilerSearchResult) onSelected;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 7,
      borderRadius: BorderRadius.circular(14),
      color: const Color(0xFF18263B),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: ListView.separated(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          itemCount: results.length,
          separatorBuilder: (_, _) =>
              const Divider(height: 1, color: Color(0xFF111C2E)),
          itemBuilder: (context, index) {
            final result = results[index];
            return InkWell(
              onTap: () => onSelected(result),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFF4DA3FF).withAlpha(30),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.location_on,
                        color: Color(0xFF4DA3FF),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        result.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Color(0xFFF4F7FC),
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_ios,
                      size: 14,
                      color: Color(0xFFA9B7CB),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ============================================================
// DESTINATION MAP LABEL
// ============================================================

class _DestinationMapLabel extends StatelessWidget {
  const _DestinationMapLabel({required this.name, required this.onClear});

  final String name;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 5,
      borderRadius: BorderRadius.circular(12),
      color: const Color(0xFF18263B),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.location_on, color: Color(0xFF4DA3FF), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFF4F7FC),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onClear,
              icon: const Icon(Icons.close, size: 20, color: Color(0xFFA9B7CB)),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// DESTINATION ACTION CARD
// ============================================================

class _DestinationActionCard extends StatelessWidget {
  const _DestinationActionCard({
    required this.placeName,
    required this.destination,
    required this.isLoading,
    required this.onStartNavigation,
    required this.onCancel,
  });

  final String placeName;
  final LatLng destination;
  final bool isLoading;
  final VoidCallback onStartNavigation;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFF4DA3FF).withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.location_on,
                    color: Color(0xFF4DA3FF),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Destination selected',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFFA9B7CB),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        placeName.isNotEmpty ? placeName : 'Selected location',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Color(0xFFF4F7FC),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${destination.latitude.toStringAsFixed(5)}, '
              '${destination.longitude.toStringAsFixed(5)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: isLoading ? null : onCancel,
                    child: const Text('CANCEL'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: isLoading ? null : onStartNavigation,
                    icon: isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.navigation),
                    label: Text(
                      isLoading ? 'CALCULATING...' : 'START NAVIGATION',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1565C0),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// NAVIGATION STATUS CARD
// ============================================================

class _NavigationStatusCard extends StatelessWidget {
  const _NavigationStatusCard({
    required this.placeName,
    required this.routePointCount,
    required this.onClear,
  });

  final String placeName;
  final int routePointCount;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF132B20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: const Color(0xFF35C98A).withAlpha(100),
          width: 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFF35C98A),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.navigation, color: Color(0xFF0B1220)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'NAVIGATION ACTIVE',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF35C98A),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    placeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFF4F7FC),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    routePointCount > 0
                        ? 'Route loaded • $routePointCount points'
                        : 'Calculating route...',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFA9B7CB),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Clear navigation',
              onPressed: onClear,
              icon: const Icon(Icons.close, color: Color(0xFFA9B7CB)),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// PREDICTION CARD
// ============================================================

class PredictionCard extends StatelessWidget {
  const PredictionCard({
    super.key,
    required this.prediction,
    required this.theme,
    required this.workflowState,
  });

  final PredictionResponse? prediction;
  final ThemeData theme;
  final AppWorkflowState workflowState;

  @override
  Widget build(BuildContext context) {
    final pred = prediction;
    final isOffline = workflowState == AppWorkflowState.offlineNavigation;
    final isAvailable = pred != null && pred.predictionAvailable;
    final isUnavailable =
        !isAvailable ||
        workflowState == AppWorkflowState.predictionUnavailable ||
        workflowState == AppWorkflowState.routeTooShort;

    final isCritical =
            !isOffline && !isUnavailable && pred.isCriticalNetwork;
        final isWeak =
            !isOffline && !isUnavailable && pred.isWeakNetwork;
        final confidence = (!isOffline && !isUnavailable)
            ? pred.effectiveConfidence
            : 0.0;

    final Color cardColor;
    final Color borderColor;
    final Color accentColor;
    final IconData statusIcon;

    if (isOffline || isUnavailable) {
      cardColor = const Color(0xFF111C2E);
      borderColor = const Color(0xFF18263B);
      accentColor = const Color(0xFFA9B7CB);
      statusIcon = isOffline ? Icons.offline_bolt : Icons.info_outline;
    } else if (isCritical) {
      cardColor = const Color(0xFF2D1618);
      borderColor = const Color(0xFFFF6474).withAlpha(100);
      accentColor = const Color(0xFFFF6474);
      statusIcon = Icons.warning_amber_rounded;
    } else if (isWeak) {
      cardColor = const Color(0xFF33230C);
      borderColor = const Color(0xFFF5B942).withAlpha(100);
      accentColor = const Color(0xFFF5B942);
      statusIcon = Icons.warning_amber_rounded;
    } else {
      cardColor = const Color(0xFF132B20);
      borderColor = const Color(0xFF35C98A).withAlpha(100);
      accentColor = const Color(0xFF35C98A);
      statusIcon = Icons.check_circle;
    }

    final String headerText;
    if (isOffline) {
      headerText = 'OFFLINE NAVIGATION';
    } else if (workflowState == AppWorkflowState.routeTooShort) {
      headerText = 'ROUTE TOO SHORT';
    } else if (pred == null) {
      headerText = 'WAITING FOR DATA...';
    } else if (isUnavailable) {
      headerText = pred.status.isNotEmpty
          ? pred.status.toUpperCase()
          : 'UNAVAILABLE';
    } else {
      headerText = pred.status.isNotEmpty
          ? pred.status.toUpperCase()
          : 'ONLINE';
    }

    return Card(
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(statusIcon, color: accentColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    headerText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accentColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            if (isCritical || isWeak)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  isCritical
                      ? 'CRITICAL: NO NETWORK AHEAD'
                      : 'WARNING: WEAK NETWORK AHEAD',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: accentColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              !isOffline && !isUnavailable
                  ? '${(confidence * 100).toStringAsFixed(1)}%'
                  : (isOffline ? 'OFFLINE' : '--- %'),
              style: theme.textTheme.displayMedium?.copyWith(
                color: (isOffline || isUnavailable)
                    ? const Color(0xFFF4F7FC)
                    : accentColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Text(
              'Prediction confidence (2-5 km ahead)',
              style: TextStyle(color: Color(0xFFA9B7CB)),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: confidence,
              minHeight: 9,
              borderRadius: const BorderRadius.all(Radius.circular(8)),
              backgroundColor: const Color(0xFF18263B),
              color: (isOffline || isUnavailable)
                  ? const Color(0xFF4DA3FF).withAlpha(100)
                  : accentColor,
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// METRICS GRID
// ============================================================

class MetricsGrid extends StatelessWidget {
  const MetricsGrid({
    super.key,
    required this.networkProvider,
    required this.currentPos,
  });

  final NetworkProvider networkProvider;
  final dynamic currentPos;

  @override
  Widget build(BuildContext context) {
    final currentHour = DateTime.now().hour.toString().padLeft(2, '0');

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.network_cell,
                label: 'Current signal',
                value: networkProvider.currentDbm > -999
                    ? '${networkProvider.currentDbm.toStringAsFixed(0)} dBm'
                    : 'Unknown',
                detail: networkProvider.networkType,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                icon: Icons.access_time,
                label: 'Sample time',
                value: '$currentHour:00',
                detail: 'Cyclical feature',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.key,
                label: 'MapTiler Key',
                value: AppConstants.hasValidKey
                    ? '${AppConstants.maptilerKey.substring(0, min(4, AppConstants.maptilerKey.length))}****'
                    : 'MISSING',
                detail: AppConstants.hasValidKey
                    ? 'Valid format'
                    : 'Check --dart-define',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                icon: Icons.api,
                label: 'Backend',
                value: networkProvider.isBackendHealthy ? 'Online' : 'Offline',
                detail: networkProvider.isBackendHealthy
                    ? 'Ready for AI'
                    : 'Check server',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                icon: Icons.location_on_outlined,
                label: 'My location',
                value: currentPos != null ? 'Live' : 'Offline',
                detail: currentPos != null
                    ? '${currentPos.latitude.toStringAsFixed(4)}, '
                          '${currentPos.longitude.toStringAsFixed(4)}'
                    : 'Searching GPS...',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ============================================================
// RECOMMENDATION CARD
// ============================================================

class RecommendationCard extends StatelessWidget {
  const RecommendationCard({
    super.key,
    required this.prediction,
    required this.workflowState,
  });

  final PredictionResponse? prediction;
  final AppWorkflowState workflowState;

  @override
  Widget build(BuildContext context) {
    final pred = prediction;
    final isCritical = pred?.isCriticalNetwork ?? false;
    final isLow = pred?.isLowNetwork ?? false;
    final isOffline = workflowState == AppWorkflowState.offlineNavigation;
    final isRecovered = workflowState == AppWorkflowState.networkRecovered;
    final isUnavailable = workflowState == AppWorkflowState.predictionUnavailable;
    final isTooShort = workflowState == AppWorkflowState.routeTooShort;

    String title = isRecovered
        ? 'Network Recovered'
        : (isLow ? 'Action required' : 'Connection is stable');

    String subtitle = isRecovered
        ? 'Stable network detected. Online services restored.'
        : (isCritical
              ? 'Severe drop predicted ahead. Preparing offline maps.'
              : (isLow
                    ? 'Weak signal zone ahead. Preparing offline maps.'
                    : 'Your current path shows reliable network availability ahead.'));

    if (isOffline) {
      title = 'Offline Mode Active';
      subtitle = 'Using cached map data. Real-time predictions paused.';
    } else if (isTooShort) {
      title = 'Route Too Short';
      subtitle =
          'Navigation active. 2-5 km prediction requires a longer route.';
    } else if (isUnavailable) {
      title = 'Forecast Unavailable';
      final customError = pred?.errorMessage.trim() ?? '';
      subtitle = customError.isNotEmpty
          ? customError
          : 'The AI model is currently unable to provide a reliable forecast.';
    }

    final Color iconColor;
    final Color bgColor;
    final IconData iconData;

    if (isOffline || isUnavailable || isTooShort) {
      bgColor = const Color(0xFF111C2E);
      iconColor = const Color(0xFFA9B7CB);
      iconData = isOffline ? Icons.cloud_off : Icons.info_outline;
    } else if (isRecovered) {
      bgColor = const Color(0xFF35C98A).withAlpha(50);
      iconColor = const Color(0xFF35C98A);
      iconData = Icons.cloud_done;
    } else if (isCritical) {
      bgColor = const Color(0xFFFF6474).withAlpha(50);
      iconColor = const Color(0xFFFF6474);
      iconData = Icons.offline_pin;
    } else if (isLow) {
      bgColor = const Color(0xFFF5B942).withAlpha(50);
      iconColor = const Color(0xFFF5B942);
      iconData = Icons.offline_pin;
    } else {
      bgColor = const Color(0xFF35C98A).withAlpha(50);
      iconColor = const Color(0xFF35C98A);
      iconData = Icons.tips_and_updates;
    }

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: bgColor,
          child: Icon(iconData, color: iconColor),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Color(0xFFF4F7FC),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: Color(0xFFA9B7CB)),
        ),
      ),
    );
  }
}

// ============================================================
// METRIC CARD
// ============================================================

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 14),
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(detail, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// HISTORY PAGE
// ============================================================================

class _HistoryPage extends StatefulWidget {
  const _HistoryPage();

  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  List<dynamic> _history = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    try {
      final telemetry = context.read<NetworkProvider>().telemetryService;
      final data = await telemetry.getHistory();
      if (!mounted) return;
      setState(() {
        _history = data;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('History load error: $e');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF4DA3FF)),
      );
    }

    if (_history.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadHistory,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 180),
            Icon(Icons.history_toggle_off, size: 64, color: Color(0xFF18263B)),
            SizedBox(height: 16),
            Center(
              child: Text(
                'No telemetry history available.',
                style: TextStyle(color: Color(0xFFA9B7CB), fontSize: 16),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadHistory,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _history.length,
        itemBuilder: (context, index) {
          final item = _history[index];
          final dbm = item['dbm'];
          final net = item['network_type']?.toString() ?? 'Unknown';
          final time = item['timestamp']?.toString() ?? '';

          String displayTime = time;
          final parsed = DateTime.tryParse(time)?.toLocal();
          if (parsed != null) {
            displayTime =
                '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} '
                '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
          }

          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF4DA3FF).withAlpha(30),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.cell_tower, color: Color(0xFF4DA3FF)),
              ),
              title: Text(
                net,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              subtitle: Text(
                displayTime,
                style: const TextStyle(color: Color(0xFFA9B7CB), fontSize: 12),
              ),
              trailing: Text(
                dbm != null ? '$dbm dBm' : 'N/A',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: (dbm is num && dbm >= -100)
                      ? const Color(0xFF35C98A)
                      : const Color(0xFFFF6474),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// ALERTS PAGE
// ============================================================================

class _AlertsPage extends StatelessWidget {
  const _AlertsPage();

  @override
  Widget build(BuildContext context) {
    return Consumer<NetworkProvider>(
      builder: (context, provider, child) {
        final List<Widget> alerts = [];

        if (!provider.isInternetConnected) {
          alerts.add(
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: const Color(0xFFFF6474).withAlpha(100),
                  width: 1,
                ),
              ),
              child: const ListTile(
                contentPadding: EdgeInsets.all(16),
                leading: Icon(
                  Icons.wifi_off,
                  color: Color(0xFFFF6474),
                  size: 32,
                ),
                title: Text(
                  'Internet Connection Lost',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFF4F7FC),
                  ),
                ),
                subtitle: Text(
                  'Online services and map routing are unavailable.',
                  style: TextStyle(color: Color(0xFFA9B7CB)),
                ),
              ),
            ),
          );
        }

        if (provider.isInternetConnected && !provider.isBackendHealthy) {
          alerts.add(
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: const Color(0xFFF5B942).withAlpha(100),
                  width: 1,
                ),
              ),
              child: const ListTile(
                contentPadding: EdgeInsets.all(16),
                leading: Icon(
                  Icons.cloud_off,
                  color: Color(0xFFF5B942),
                  size: 32,
                ),
                title: Text(
                  'AI Server Unreachable',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFF4F7FC),
                  ),
                ),
                subtitle: Text(
                  'Cannot fetch network forecasts at this time.',
                  style: TextStyle(color: Color(0xFFA9B7CB)),
                ),
              ),
            ),
          );
        }

        final pred = provider.latestPrediction;
        if (pred != null && pred.isLowNetwork) {
          final isCritical = pred.isCriticalNetwork;
          final accentColor = isCritical
              ? const Color(0xFFFF6474)
              : const Color(0xFFF5B942);

          alerts.add(
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: accentColor.withAlpha(100), width: 1),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: Icon(
                  isCritical ? Icons.warning : Icons.warning_amber_rounded,
                  color: accentColor,
                  size: 32,
                ),
                title: Text(
                  isCritical
                      ? 'Critical: No Network Ahead'
                      : 'Weak Network Ahead',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFF4F7FC),
                  ),
                ),
                subtitle: Text(
                  isCritical
                      ? 'AI predicts severe signal loss in the next 2-5 km.'
                      : 'AI predicts degraded signal in the next 2-5 km.',
                  style: const TextStyle(color: Color(0xFFA9B7CB)),
                ),
              ),
            ),
          );
        }

        if (alerts.isEmpty) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 64,
                  color: Color(0xFF18263B),
                ),
                SizedBox(height: 16),
                Text(
                  'No active alerts.',
                  style: TextStyle(color: Color(0xFFA9B7CB), fontSize: 16),
                ),
              ],
            ),
          );
        }

        return ListView(padding: const EdgeInsets.all(16), children: alerts);
      },
    );
  }
}

// ============================================================================
// SETTINGS PAGE
// ============================================================================

class _SettingsPage extends StatelessWidget {
  const _SettingsPage();

  @override
  Widget build(BuildContext context) {
    return Consumer2<NetworkProvider, NavigationProvider>(
      builder: (context, networkProvider, navigationProvider, child) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 8, bottom: 8),
              child: Text(
                'Privacy & Data',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF4DA3FF),
                ),
              ),
            ),
            Card(
              child: SwitchListTile(
                title: const Text(
                  'Share Network Telemetry',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Help improve AI routing by anonymously sharing signal drops '
                  'and GPS coordinates while navigating.',
                  style: TextStyle(fontSize: 12),
                ),
                activeThumbColor: const Color(0xFF4DA3FF),
                value: networkProvider.hasTelemetryConsent,
                onChanged: (value) {
                  networkProvider.setTelemetryConsent(value);
                },
              ),
            ),
            const SizedBox(height: 24),
            const Padding(
              padding: EdgeInsets.only(left: 8, bottom: 8),
              child: Text(
                'Navigation',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF4DA3FF),
                ),
              ),
            ),
            Card(
              child: SwitchListTile(
                title: const Text(
                  'Voice Guidance',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Spoken turn-by-turn instructions',
                  style: TextStyle(fontSize: 12),
                ),
                activeThumbColor: const Color(0xFF4DA3FF),
                value: navigationProvider.isVoiceEnabled,
                onChanged: (value) {
                  navigationProvider.setVoiceEnabled(value);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}