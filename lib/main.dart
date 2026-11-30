import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analytics.dart';
import 'app_config.dart';
import 'firebase_analytics_adapter.dart';
import 'home_coach.dart';
import 'measurement_units.dart';
import 'measurement_units_scope.dart';
import 'meal_session.dart';
import 'meal_type.dart';
import 'onboarding.dart';
import 'photo_food/api_client.dart';
import 'photo_food/api_error.dart';
import 'photo_food/controller.dart';
import 'photo_food/models.dart';
import 'photo_food/photo_picker.dart';
import 'photo_food/repository.dart';
import 'photo_food/operation_store.dart';
import 'profile/profile_page.dart';
import 'web_demo_analytics.dart';

part 'meal_edit_draft.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Analytics? analytics;
  if (kIsWeb) {
    final config = AppConfig.tryFromEnvironment();
    if (config != null) {
      analytics = WebDemoAnalytics(apiBaseUrl: config.apiBaseUrl);
    }
  } else if (_supportsFirebaseAnalytics) {
    try {
      await Firebase.initializeApp();
      analytics = FirebaseAnalyticsAdapter();
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Firebase Analytics is unavailable: $error');
      }
    }
  }
  runApp(MyApp(analytics: analytics));
}

bool get _supportsFirebaseAnalytics =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class MyApp extends StatefulWidget {
  final PhotoFoodController? controller;
  final AppConfig? config;
  final PhotoFoodRepository? repository;
  final PhotoPicker? photoPicker;
  final bool skipOnboarding;
  final bool enableDemoQuickStart;
  final OnboardingResult? onboardingResult;
  final DateTime Function()? nowProvider;
  final Analytics? analytics;

  const MyApp({
    super.key,
    this.controller,
    this.config,
    this.repository,
    this.photoPicker,
    this.skipOnboarding = false,
    this.enableDemoQuickStart = kIsWeb,
    this.onboardingResult,
    this.nowProvider,
    this.analytics,
  });

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  static const _onboardingResultKey = 'app.onboarding.result';
  static const _onboardingDraftKey = 'app.onboarding.draft';
  static const _demoFullOnboardingKey = 'app.demo.full_onboarding';
  static const _mealsKey = 'app.meals';
  static const _deletedMealIdsKey = 'app.meals.deleted_ids';
  static const _debugMealDetailsKey = 'app.debug.meal_details';
  static const _measurementUnitsKey = 'app.measurement_units';

  late final PhotoFoodController _controller;
  late final bool _ownsController;
  late final bool _photoAnalysisAvailable;
  late final Analytics _analytics;
  OnboardingResult? _onboardingResult;
  OnboardingDraft? _onboardingDraft;
  final _measurementUnits = ValueNotifier(const MeasurementUnits());
  List<_MealEntry> _persistedMeals = const [];
  bool _showDebugMealDetails = kDebugMode;
  bool _isHydrated = false;
  bool _wasBackgrounded = false;
  bool _showFullOnboarding = false;
  bool _quickStartTracked = false;
  Future<void> _persistQueue = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _onboardingResult = widget.onboardingResult;
    _analytics = widget.analytics ?? const DebugAnalytics();
    _analytics.track(AnalyticsEvent(AnalyticsEvents.appOpened));
    WidgetsBinding.instance.addObserver(this);

    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
      _photoAnalysisAvailable = true;
    } else {
      final config = widget.config ?? AppConfig.tryFromEnvironment();
      final repository =
          widget.repository ??
          (config == null
              ? const UnavailablePhotoFoodRepository()
              : PhotoFoodApiClient(config: config));
      final picker = widget.photoPicker ?? ImagePickerPhotoPicker();
      _controller = PhotoFoodController(
        repository: repository,
        photoPicker: picker,
        operationStore: DurablePhotoOperationStore(),
      );
      _ownsController = true;
      _photoAnalysisAvailable = widget.repository != null || config != null;
    }

    _hydrateState();
  }

  Future<SharedPreferences?> _prefsOrNull() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  Future<void> _hydrateState() async {
    final prefs = await _prefsOrNull();
    if (!mounted) return;
    final regionalUnits = MeasurementUnits.forRegion(
      WidgetsBinding.instance.platformDispatcher.locale.countryCode,
    );

    if (prefs != null) {
      final resultRaw = prefs.getString(_onboardingResultKey);
      final draftRaw = prefs.getString(_onboardingDraftKey);
      final mealsRaw = prefs.getString(_mealsKey);
      final debugMealDetails = prefs.getBool(_debugMealDetailsKey);

      final restoredResult =
          widget.onboardingResult ?? _decodeOnboardingResult(resultRaw);
      final restoredDraft = _decodeOnboardingDraft(draftRaw);
      final savedFullOnboarding = prefs.getBool(_demoFullOnboardingKey);
      _controller.deletedRequestIds.addAll(
        prefs.getStringList(_deletedMealIdsKey) ?? const [],
      );
      final restoredMeals = _decodeMeals(mealsRaw)
          .where((m) => !_controller.deletedRequestIds.contains(m.requestId))
          .toList();
      final storedUnits = prefs.get(_measurementUnitsKey);
      final isExistingInstallation =
          restoredResult != null || restoredDraft != null || mealsRaw != null;
      _measurementUnits.value =
          MeasurementUnits.decode(storedUnits is String ? storedUnits : null) ??
          (isExistingInstallation ? const MeasurementUnits() : regionalUnits);

      setState(() {
        _onboardingResult = restoredResult;
        _onboardingDraft = restoredDraft;
        _showFullOnboarding =
            savedFullOnboarding ??
            (restoredResult == null && _hasStartedOnboarding(restoredDraft));
        _persistedMeals = restoredMeals;
        _showDebugMealDetails = debugMealDetails ?? kDebugMode;
        _isHydrated = true;
      });
      if (kDebugMode) {
        debugPrint('[persistence] Hydrated app state');
      }
      _trackQuickStartIfNeeded();
      return;
    }

    _measurementUnits.value = _onboardingResult == null
        ? regionalUnits
        : const MeasurementUnits();
    setState(() => _isHydrated = true);
    _trackQuickStartIfNeeded();
    if (kDebugMode) {
      debugPrint(
        '[persistence] Hydration skipped: SharedPreferences unavailable',
      );
    }
  }

  Future<void> _persistState() async {
    final prefs = await _prefsOrNull();
    if (prefs == null) return;
    final units = _measurementUnits.value.encode();
    if (prefs.get(_measurementUnitsKey) != units) {
      await prefs.setString(_measurementUnitsKey, units);
    }
    await prefs.setBool(_demoFullOnboardingKey, _showFullOnboarding);

    if (_onboardingResult == null) {
      await prefs.remove(_onboardingResultKey);
    } else {
      await prefs.setString(
        _onboardingResultKey,
        jsonEncode(_encodeOnboardingResult(_onboardingResult!)),
      );
    }

    if (_onboardingDraft == null) {
      await prefs.remove(_onboardingDraftKey);
    } else {
      await prefs.setString(
        _onboardingDraftKey,
        jsonEncode(_onboardingDraft!.toJson()),
      );
    }

    final savedMeals = List<_MealEntry>.from(_persistedMeals);
    final receipt = _controller.pendingReceipt;
    // Persist deletion markers before the diary/acknowledgement. A crash between
    // these writes must not revive a removed scan from its old journal response.
    final savedDeletions = _controller.deletedRequestIds.toList();
    if (!await prefs.setStringList(_deletedMealIdsKey, savedDeletions)) return;
    final saved = await prefs.setString(
      _mealsKey,
      jsonEncode(savedMeals.map((m) => m.toJson()).toList()),
    );
    if (saved) {
      await _controller.acknowledgeSaved({
        ...savedMeals.map((m) => m.requestId),
        ...savedDeletions,
      }, receipt);
    }
    await prefs.setBool(_debugMealDetailsKey, _showDebugMealDetails);
  }

  Future<void> _enqueuePersistState({required String reason}) {
    _persistQueue = _persistQueue.then((_) async {
      try {
        await _persistState();
        if (kDebugMode &&
            reason != 'draft_changed' &&
            reason != 'meals_changed') {
          debugPrint('[persistence] Persisted: $reason');
        }
      } catch (error) {
        if (kDebugMode) {
          debugPrint('[persistence] Persist failed ($reason): $error');
        }
      }
    });
    return _persistQueue;
  }

  Future<void> _handleOnboardingCompleted(
    OnboardingCompletion completion, {
    bool isProfileEdit = false,
  }) async {
    _measurementUnits.value = _measurementUnits.value.copyWith(
      height: completion.heightUnit,
      bodyWeight: completion.weightUnit,
    );
    setState(() {
      _onboardingResult = completion.result;
      _onboardingDraft = null;
      _showFullOnboarding = false;
    });
    await _enqueuePersistState(reason: 'onboarding_completed');
    if (!isProfileEdit) {
      _analytics.track(AnalyticsEvent(AnalyticsEvents.onboardingCompleted));
    }
  }

  Future<void> _openProfileEditor(BuildContext context) async {
    if (_isDemoQuickStart) {
      _startFullOnboarding();
      return;
    }
    final initialDraft = _buildProfileEditDraft();
    final completion = await Navigator.of(context).push<OnboardingCompletion>(
      MaterialPageRoute(
        builder: (routeContext) => OnboardingFlow(
          initialDraft: initialDraft,
          popOnBackAtEntryStep: true,
          onCompleted: (result) async => Navigator.of(routeContext).pop(result),
        ),
      ),
    );
    if (!mounted || completion == null) return;
    await _handleOnboardingCompleted(completion, isProfileEdit: true);
  }

  OnboardingDraft _buildProfileEditDraft() {
    final result = _onboardingResult;
    final units = _measurementUnits.value;
    if (result != null) {
      final imperialHeight = HeightUnit.feetAndInches(
        result.heightCm,
        decimalPlaces: 1,
      );
      return OnboardingDraft(
        step: 2,
        goalType: result.goalType,
        sexType: result.sex == SexType.male ? SexType.male : SexType.female,
        activityLevel: result.activityLevel,
        targetPace: result.targetPace,
        macroProfile: result.macroProfile,
        heightUnit: units.height,
        weightUnit: units.bodyWeight,
        ageText: result.age.toString(),
        heightText: formatMeasurement(result.heightCm, 1),
        feetText: imperialHeight.feet.toString(),
        inchesText: formatMeasurement(imperialHeight.inches, 1),
        weightText: formatMeasurement(
          units.bodyWeight.fromKilograms(result.weightKg),
          1,
        ),
        preciseHeightCm: result.heightCm,
        preciseWeightKg: result.weightKg,
      );
    }
    return _onboardingDraft ??
        OnboardingDraft(
          step: 2,
          goalType: null,
          sexType: null,
          activityLevel: null,
          targetPace: null,
          macroProfile: MacroProfile.balanced,
          heightUnit: units.height,
          weightUnit: units.bodyWeight,
          ageText: '',
          heightText: '',
          feetText: '',
          inchesText: '',
          weightText: '',
        );
  }

  void _handleOnboardingDraftChanged(OnboardingDraft draft) {
    _onboardingDraft = draft;
    _enqueuePersistState(reason: 'draft_changed');
  }

  void _setDebugMealDetails(bool enabled) {
    if (_showDebugMealDetails == enabled) return;
    setState(() => _showDebugMealDetails = enabled);
    _enqueuePersistState(reason: 'debug_meal_details_changed');
  }

  void _setMeasurementUnits(MeasurementUnits units) {
    _measurementUnits.value = units;
    _enqueuePersistState(reason: 'measurement_units_changed');
  }

  void _handleMealsChanged(List<_MealEntry> meals) {
    final previousMeals = _persistedMeals;
    final previousIds = previousMeals.map((meal) => meal.requestId).toSet();
    final currentIds = meals.map((meal) => meal.requestId).toSet();
    _controller.deletedRequestIds.addAll(previousIds.difference(currentIds));
    final addedMeals =
        meals.where((meal) => !previousIds.contains(meal.requestId)).toList()
          ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    final knownMealIds = Set<String>.from(previousIds);

    _persistedMeals = List<_MealEntry>.from(meals);
    _enqueuePersistState(reason: 'meals_changed');

    for (var index = 0; index < addedMeals.length; index++) {
      final meal = addedMeals[index];
      final now = widget.nowProvider?.call() ?? DateTime.now();
      final dayOffset = _dateOnly(meal.day).difference(_dateOnly(now)).inDays;
      final createsNewSession =
          meal.isCategoryOnly ||
          !meals.any(
            (existingMeal) =>
                existingMeal.sessionId == meal.sessionId &&
                knownMealIds.contains(existingMeal.requestId),
          );
      final properties = <String, Object?>{
        'source': meal.origin.name,
        'day_offset': dayOffset,
        'creates_new_session': createsNewSession,
      };
      _analytics.track(
        AnalyticsEvent(AnalyticsEvents.mealLogged, properties: properties),
      );
      if (!createsNewSession) {
        _analytics.track(
          AnalyticsEvent(
            AnalyticsEvents.mealLoggedInExistingSession,
            properties: {'source': meal.origin.name, 'day_offset': dayOffset},
          ),
        );
      }
      knownMealIds.add(meal.requestId);
      if (previousMeals.isEmpty && index == 0) {
        _analytics.track(AnalyticsEvent(AnalyticsEvents.firstMealLogged));
      }
    }
  }

  void _resetOnboardingForTesting() {
    setState(() {
      _onboardingResult = null;
      _onboardingDraft = null;
      _showFullOnboarding = false;
    });
    _enqueuePersistState(reason: 'onboarding_reset');
  }

  bool get _isDemoQuickStart =>
      widget.enableDemoQuickStart &&
      !widget.skipOnboarding &&
      _onboardingResult == null &&
      !_showFullOnboarding;

  void _trackQuickStartIfNeeded() {
    if (!_isDemoQuickStart || _quickStartTracked) return;
    _quickStartTracked = true;
    _analytics.track(AnalyticsEvent(AnalyticsEvents.demoQuickStartViewed));
  }

  void _startFullOnboarding() {
    _analytics.track(AnalyticsEvent(AnalyticsEvents.demoPersonalizeTapped));
    setState(() => _showFullOnboarding = true);
    _enqueuePersistState(reason: 'demo_full_onboarding_selected');
  }

  void _returnToQuickStart() {
    setState(() => _showFullOnboarding = false);
    _enqueuePersistState(reason: 'demo_quick_start_selected');
    _trackQuickStartIfNeeded();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      return;
    }

    if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      _analytics.track(AnalyticsEvent(AnalyticsEvents.appOpened));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _measurementUnits.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      builder: (context, child) => MeasurementUnitsScope(
        units: _measurementUnits,
        onChanged: _setMeasurementUnits,
        child: child!,
      ),
      debugShowCheckedModeBanner: false,
      title: 'Calories',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2B66F6)),
      ),
      home: !_isHydrated
          ? const _BootstrapLoadingScreen()
          : widget.skipOnboarding ||
                _onboardingResult != null ||
                _isDemoQuickStart
          ? _AppShell(
              controller: _controller,
              onboardingResult:
                  _onboardingResult ??
                  (_isDemoQuickStart ? _demoSampleResult : null),
              isDemoQuickStart: _isDemoQuickStart,
              onPersonalizeDemo: _startFullOnboarding,
              initialMeals: _persistedMeals,
              onMealsChanged: _handleMealsChanged,
              analytics: _analytics,
              onResetOnboarding: _resetOnboardingForTesting,
              onEditProfile: _openProfileEditor,
              nowProvider: widget.nowProvider,
              photoAnalysisAvailable: _photoAnalysisAvailable,
              showDebugMealDetails: _showDebugMealDetails,
              onDebugMealDetailsChanged: _setDebugMealDetails,
            )
          : OnboardingFlow(
              initialDraft: _onboardingDraft,
              initialUnits: _measurementUnits.value,
              onExploreSample: widget.enableDemoQuickStart
                  ? _returnToQuickStart
                  : null,
              onDraftChanged: _handleOnboardingDraftChanged,
              onStarted: () => _analytics.track(
                AnalyticsEvent(AnalyticsEvents.onboardingStarted),
              ),
              onStepViewed: (step) => _analytics.track(
                AnalyticsEvent(
                  AnalyticsEvents.onboardingStepViewed,
                  properties: {'step': step},
                ),
              ),
              onCompleted: _handleOnboardingCompleted,
            ),
    );
  }
}

bool _hasStartedOnboarding(OnboardingDraft? draft) =>
    draft != null &&
    (draft.step > 0 ||
        draft.goalType != null ||
        draft.sexType != null ||
        draft.ageText.isNotEmpty ||
        draft.heightText.isNotEmpty ||
        draft.weightText.isNotEmpty);

final _demoSampleResult = OnboardingResult(
  goalType: GoalType.maintain,
  sex: SexType.female,
  age: 30,
  heightCm: 165,
  weightKg: 65,
  activityLevel: ActivityLevel.lightlyActive,
  targetPace: TargetPace.maintain,
  macroProfile: MacroProfile.balanced,
  plan: calculateNutritionPlan(
    goalType: GoalType.maintain,
    sex: SexType.female,
    age: 30,
    heightCm: 165,
    weightKg: 65,
    activityLevel: ActivityLevel.lightlyActive,
    pace: TargetPace.maintain,
    macroProfile: MacroProfile.balanced,
  ),
);

class _BootstrapLoadingScreen extends StatelessWidget {
  const _BootstrapLoadingScreen();
  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(key: Key('bootstrap-loading')),
      ),
    );
  }
}

class _AppShell extends StatefulWidget {
  final PhotoFoodController controller;
  final OnboardingResult? onboardingResult;
  final bool isDemoQuickStart;
  final VoidCallback onPersonalizeDemo;
  final List<_MealEntry> initialMeals;
  final ValueChanged<List<_MealEntry>> onMealsChanged;
  final VoidCallback onResetOnboarding;
  final Future<void> Function(BuildContext context) onEditProfile;
  final DateTime Function()? nowProvider;
  final Analytics analytics;
  final bool photoAnalysisAvailable;
  final bool showDebugMealDetails;
  final ValueChanged<bool> onDebugMealDetailsChanged;

  const _AppShell({
    required this.controller,
    this.onboardingResult,
    required this.isDemoQuickStart,
    required this.onPersonalizeDemo,
    required this.initialMeals,
    required this.onMealsChanged,
    required this.onResetOnboarding,
    required this.onEditProfile,
    required this.analytics,
    this.nowProvider,
    required this.photoAnalysisAvailable,
    required this.showDebugMealDetails,
    required this.onDebugMealDetailsChanged,
  });

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  int selectedTab = 0;
  final GlobalKey<_CaloriesHomePageState> _homeKey =
      GlobalKey<_CaloriesHomePageState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: selectedTab,
        children: [
          _CaloriesHomePage(
            key: _homeKey,
            controller: widget.controller,
            onboardingResult: widget.onboardingResult,
            isDemoQuickStart: widget.isDemoQuickStart,
            onPersonalizeDemo: widget.onPersonalizeDemo,
            initialMeals: widget.initialMeals,
            onMealsChanged: widget.onMealsChanged,
            nowProvider: widget.nowProvider,
            analytics: widget.analytics,
            photoAnalysisAvailable: widget.photoAnalysisAvailable,
            showDebugMealDetails: widget.showDebugMealDetails,
          ),
          ProfilePage(
            onboardingResult: widget.onboardingResult,
            onResetOnboarding: widget.onResetOnboarding,
            onEditProfile: () => widget.onEditProfile(context),
            showDebugMealDetails: widget.showDebugMealDetails,
            onDebugMealDetailsChanged: widget.onDebugMealDetailsChanged,
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: FloatingActionButton(
        key: const Key('fab-add'),
        backgroundColor: const Color(0xFF2B66F6),
        foregroundColor: Colors.white,
        onPressed: selectedTab == 0
            ? () => _homeKey.currentState?._onPlusTap()
            : null,
        child: const Icon(Icons.add, size: 32),
      ),
      bottomNavigationBar: BottomAppBar(
        elevation: 20,
        shape: const CircularNotchedRectangle(),
        notchMargin: 10,
        color: Colors.white,
        child: SizedBox(
          height: 68,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavButton(
                icon: Icons.home_outlined,
                label: 'Home',
                selected: selectedTab == 0,
                onTap: () => setState(() => selectedTab = 0),
              ),
              const SizedBox(width: 48),
              _NavButton(
                icon: Icons.person_outline,
                label: 'Profile',
                selected: selectedTab == 1,
                onTap: () => setState(() => selectedTab = 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CaloriesHomePage extends StatefulWidget {
  final PhotoFoodController controller;
  final OnboardingResult? onboardingResult;
  final bool isDemoQuickStart;
  final VoidCallback onPersonalizeDemo;
  final List<_MealEntry> initialMeals;
  final ValueChanged<List<_MealEntry>> onMealsChanged;
  final DateTime Function()? nowProvider;
  final Analytics analytics;
  final bool photoAnalysisAvailable;
  final bool showDebugMealDetails;

  const _CaloriesHomePage({
    super.key,
    required this.controller,
    this.onboardingResult,
    required this.isDemoQuickStart,
    required this.onPersonalizeDemo,
    this.initialMeals = const [],
    required this.onMealsChanged,
    this.nowProvider,
    required this.analytics,
    required this.photoAnalysisAvailable,
    required this.showDebugMealDetails,
  });

  @override
  State<_CaloriesHomePage> createState() => _CaloriesHomePageState();
}

class _CaloriesHomePageState extends State<_CaloriesHomePage> {
  int selectedDay = 5;
  final MealSessionService _mealSessionService = const MealSessionService();
  final HomeCoachEvaluator _coachEvaluator = const HomeCoachEvaluator();
  final List<_MealEntry> meals = [];
  final Map<String, MealSession> _sessionsByEntryId = {};
  final Set<MealType> _expandedCategories = <MealType>{};
  DateTime get _now => widget.nowProvider?.call() ?? DateTime.now();

  List<_DayItem> get days {
    final today = _dateOnly(_now);
    return List.generate(7, (i) {
      // Calendar dates must not be advanced by 24-hour intervals across DST.
      final day = DateTime(today.year, today.month, today.day - 5 + i);
      return _DayItem(
        weekDay: _weekdayLabel(day.weekday),
        dayNum: day.day.toString(),
        date: _dateOnly(day),
      );
    });
  }

  DateTime get _selectedDate => days[selectedDay].date;
  List<_MealEntry> get _selectedMeals => meals
      .where((m) => _isSameDate(m.day, _selectedDate))
      .toList(growable: false);
  List<MealSession> get _selectedSessions {
    final deduplicated = <String, MealSession>{};
    for (final meal in _selectedMeals) {
      final session = _sessionsByEntryId[meal.requestId];
      if (session != null) {
        deduplicated[session.id] = session;
      }
    }
    final sessions = deduplicated.values.toList(growable: false)
      ..sort((a, b) => b.startTime.compareTo(a.startTime));
    return sessions;
  }

  double get _sumKcal =>
      _selectedMeals.fold(0.0, (sum, meal) => sum + meal.kcal);
  double get _sumProtein =>
      _selectedMeals.fold(0.0, (sum, meal) => sum + meal.proteinG);
  double get _sumCarbs =>
      _selectedMeals.fold(0.0, (sum, meal) => sum + meal.carbsG);
  double get _sumFats =>
      _selectedMeals.fold(0.0, (sum, meal) => sum + meal.fatG);
  double _proteinForDay(DateTime day) => meals
      .where((m) => _isSameDate(m.day, day))
      .fold(0.0, (sum, meal) => sum + meal.proteinG);
  _MealEntry? get _latestAddedMealForSelectedDay {
    if (_selectedMeals.isEmpty) return null;
    final ordered = List<_MealEntry>.from(_selectedMeals)
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
    return ordered.first;
  }

  @override
  void initState() {
    super.initState();
    meals.addAll(widget.initialMeals);
    _rebuildAllSessions();
    widget.controller.addListener(_onControllerUpdated);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.restorePending();
    });
  }

  void _notifyMealsChanged() {
    widget.onMealsChanged(List<_MealEntry>.from(meals));
  }

  void _trackClarificationEvent(
    String event, [
    Map<String, Object?> details = const {},
  ]) {
    if (!kDebugMode) return;
    debugPrint('[clarification] $event ${jsonEncode(details)}');
  }

  void _trackMealEditEvent(
    String event, [
    Map<String, Object?> details = const {},
  ]) {
    if (!kDebugMode) return;
    debugPrint('[meal_edit] $event ${jsonEncode(details)}');
  }

  double get _dailyCalorieTarget =>
      widget.onboardingResult?.plan.calorieTarget.toDouble() ?? 2000.0;

  void _rebuildAllSessions() {
    _sessionsByEntryId.clear();
    final days = meals.map((e) => _dateOnly(e.day)).toSet();
    for (final day in days) {
      _rebuildSessionsForDay(day, notify: false);
    }
  }

  void _rebuildSessionsForDay(DateTime day, {bool notify = true}) {
    final dayOnly = _dateOnly(day);
    final dayMeals = meals
        .where((m) => _isSameDate(m.day, dayOnly))
        .toList(growable: false);
    final timedDayMeals = dayMeals
        .where((meal) => meal.historyMode == MealHistoryMode.timed)
        .toList(growable: false);
    final dayEntries = timedDayMeals
        .map(
          (meal) => MealSessionEntry(
            id: meal.requestId,
            timestamp: meal.consumedAt,
            name: meal.name,
            kcal: meal.kcal,
            proteinG: meal.proteinG,
            fatG: meal.fatG,
            carbsG: meal.carbsG,
            userSelectedSessionType: null,
          ),
        )
        .toList(growable: false);

    final sessions = _mealSessionService.buildSessionsForDay(
      day: dayOnly,
      entries: dayEntries,
      dailyCalorieTarget: _dailyCalorieTarget,
    );

    _sessionsByEntryId.removeWhere(
      (_, session) => _isSameDate(session.date, dayOnly),
    );
    for (final session in sessions) {
      for (final entry in session.entries) {
        _sessionsByEntryId[entry.id] = session;
      }
    }

    for (var i = 0; i < meals.length; i++) {
      final meal = meals[i];
      if (!_isSameDate(meal.day, dayOnly)) {
        continue;
      }
      final session = _sessionsByEntryId[meal.requestId];
      if (session == null) {
        if (meal.historyMode == MealHistoryMode.categoryOnly) {
          final autoDetectedType = classifyMealTypeByTime(meal.consumedAt);
          final finalType = meal.userSelectedType ?? meal.finalType;
          meals[i] = meal.copyWith(
            sessionId: '',
            autoDetectedType: autoDetectedType,
            autoDetectedTier: classifySessionTierForType(
              type: autoDetectedType,
              totalKcal: meal.kcal,
              dailyCalorieTarget: _dailyCalorieTarget,
            ),
            finalType: finalType,
            finalTier: classifySessionTierForType(
              type: finalType,
              totalKcal: meal.kcal,
              dailyCalorieTarget: _dailyCalorieTarget,
            ),
          );
        }
        continue;
      }
      meals[i] = meal.copyWith(
        sessionId: session.id,
        autoDetectedType: session.autoDetectedType,
        autoDetectedTier: session.autoDetectedTier,
        finalType: session.autoDetectedType,
        finalTier: session.finalTier,
      );
    }

    if (notify) {
      _notifyMealsChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdated);
    super.dispose();
  }

  void _onControllerUpdated() {
    final state = widget.controller.state;
    if (state.response != null &&
        (state.status == HomeStatus.awaitingPortion ||
            state.status == HomeStatus.loaded)) {
      _upsertMealFromResponse(state.response!);
    }
  }

  void _upsertMealFromResponse(PhotoFoodResponse response) {
    if (widget.controller.deletedRequestIds.contains(response.requestId)) {
      _notifyMealsChanged();
      return;
    }
    final totals = response.meta.estimatedTotals;
    final existingIndex = meals.indexWhere(
      (m) => m.requestId == response.requestId,
    );
    if (existingIndex >= 0) {
      final existing = meals[existingIndex];
      // Replayed analysis must not overwrite a user's edits, category or date.
      final expectedRevision = widget.controller.resultBaseRevision;
      if (response.meta.confirmationSource != null &&
          (expectedRevision == null
              ? !existing.portionReviewed
              : existing.revision == expectedRevision)) {
        setState(() {
          meals[existingIndex] = existing.copyWith(
            kcal: totals?.kcal,
            proteinG: totals?.proteinG,
            fatG: totals?.fatG,
            carbsG: totals?.carbsG,
            portionG: response.meta.estimatedPortionG,
            portionReviewed: true,
            revision: existing.revision + 1,
          );
          _rebuildSessionsForDay(existing.day, notify: false);
        });
      }
      _notifyMealsChanged();
      return;
    }
    final now = widget.controller.scanCapturedAt ?? _now;
    final diaryDate = widget.controller.scanDate ?? _selectedDate;
    final entryTimestamp = DateTime(
      diaryDate.year,
      diaryDate.month,
      diaryDate.day,
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
      now.microsecond,
    );
    final meal = _MealEntry(
      requestId: response.requestId,
      origin: MealOrigin.ai,
      name: response.item.name,
      day: diaryDate,
      timestamp: entryTimestamp,
      loggedAt: now,
      historyMode: MealHistoryMode.timed,
      categoryPlacedAt: null,
      kcal: totals?.kcal ?? 0,
      proteinG: totals?.proteinG ?? 0,
      carbsG: totals?.carbsG ?? 0,
      fatG: totals?.fatG ?? 0,
      portionG: response.meta.estimatedPortionG,
      confidence: response.item.confidence,
      portionReviewed: response.meta.confirmationSource != null,
      revision: response.meta.confirmationSource == null
          ? 0
          : (widget.controller.resultBaseRevision ?? 0) + 1,
      per100Kcal: response.item.nutritionPer100g.kcal,
      per100ProteinG: response.item.nutritionPer100g.proteinG,
      per100CarbsG: response.item.nutritionPer100g.carbsG,
      per100FatG: response.item.nutritionPer100g.fatG,
      userSelectedType: null,
      sessionId: '',
      autoDetectedType: MealType.snack,
      autoDetectedTier: MealSessionTier.extra,
      finalType: MealType.snack,
      finalTier: MealSessionTier.extra,
    );

    final idx = meals.indexWhere((e) => e.requestId == response.requestId);
    setState(() {
      if (idx >= 0) {
        meals[idx] = meal;
      } else {
        meals.insert(0, meal);
      }
      _rebuildSessionsForDay(diaryDate, notify: false);
    });
    _notifyMealsChanged();
  }

  Future<void> _onPlusTap() async {
    if (widget.controller.hasDraft) {
      await _resumePhotoDraft();
      return;
    }
    final action = await _showAddActionSheet();
    if (action == null) return;
    await _handleAddAction(action);
  }

  Future<void> _onSampleMealTap() async {
    widget.analytics.track(
      AnalyticsEvent(AnalyticsEvents.demoSampleMealTapped),
    );
    await _handleAddAction(_AddAction.sample);
  }

  Future<void> _handleAddAction(_AddAction action) async {
    if (widget.controller.hasDraft) {
      await _resumePhotoDraft();
      return;
    }
    final scanDate = _selectedDate;
    final capturedAt = _now;

    if (action == _AddAction.manual) {
      await _showManualMealSheet();
      return;
    }

    final samplePath = action == _AddAction.sample
        ? await _showSampleMealsSheet()
        : null;
    if (action == _AddAction.sample && samplePath == null) return;
    final source = action == _AddAction.camera
        ? PickSource.camera
        : PickSource.gallery;
    final pickedFile = samplePath == null
        ? await widget.controller.pickImage(
            source,
            diaryDate: scanDate,
            capturedAt: capturedAt,
          )
        : await widget.controller.pickSampleImage(
            samplePath,
            diaryDate: scanDate,
            capturedAt: capturedAt,
          );
    if (!mounted || pickedFile == null) return;

    final clarification = await _showClarificationBottomSheet();
    if (!mounted) return;

    await widget.controller.analyzePickedImage(
      clarification: clarification,
      diaryDate: scanDate,
      capturedAt: capturedAt,
    );
    if (!mounted) return;
    final photoState = widget.controller.state;
    final sourceName = samplePath == null ? source.name : 'sample';
    if (photoState.status == HomeStatus.error) {
      widget.analytics.track(
        AnalyticsEvent(
          AnalyticsEvents.photoAnalysisFailed,
          properties: {
            'source': sourceName,
            'error_code': photoState.error?.code ?? 'INTERNAL_ERROR',
          },
        ),
      );
    } else {
      widget.analytics.track(
        AnalyticsEvent(
          AnalyticsEvents.photoAnalysisSucceeded,
          properties: {
            'source': sourceName,
            'requires_portion_confirmation':
                photoState.status == HomeStatus.awaitingPortion,
          },
        ),
      );
    }
    await _handlePhotoFlowContinuation();
  }

  Future<void> _handlePhotoFlowContinuation() async {
    if (!mounted) return;
    if (widget.controller.state.status == HomeStatus.awaitingPortion) {
      await _showPortionBottomSheet();
    }
  }

  Future<void> _resumePhotoDraft() async {
    if (!widget.controller.hasDraft) return;
    final clarification = await _showClarificationBottomSheet();
    if (!mounted) return;
    await widget.controller.analyzePickedImage(clarification: clarification);
    if (mounted) await _handlePhotoFlowContinuation();
  }

  Future<_AddAction?> _showAddActionSheet() {
    return showModalBottomSheet<_AddAction>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.photoAnalysisAvailable) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    'Photograph one whole plate, including sides. Add drinks and separate dishes separately.',
                  ),
                ),
                if (!kIsWeb)
                  ListTile(
                    key: const Key('pick-camera'),
                    leading: const Icon(Icons.photo_camera_outlined),
                    title: const Text('Take photo'),
                    onTap: () => Navigator.of(context).pop(_AddAction.camera),
                  ),
                ListTile(
                  key: const Key('pick-gallery'),
                  leading: const Icon(Icons.photo_library_outlined),
                  title: Text(
                    kIsWeb ? 'Upload a photo' : 'Choose from gallery',
                  ),
                  onTap: () => Navigator.of(context).pop(_AddAction.gallery),
                ),
                if (kIsWeb)
                  ListTile(
                    key: const Key('pick-sample'),
                    leading: const Icon(Icons.restaurant_outlined),
                    title: const Text('Try a sample meal'),
                    onTap: () => Navigator.of(context).pop(_AddAction.sample),
                  ),
              ] else
                const ListTile(
                  key: Key('photo-analysis-unavailable'),
                  leading: Icon(Icons.info_outline),
                  title: Text('Photo analysis is unavailable'),
                  subtitle: Text(
                    'This build is not configured for it. You can still add meals manually.',
                  ),
                ),
              ListTile(
                key: const Key('add-manual'),
                leading: const Icon(Icons.edit_note_outlined),
                title: const Text('Add manually'),
                onTap: () => Navigator.of(context).pop(_AddAction.manual),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<String?> _showSampleMealsSheet() {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: min(MediaQuery.sizeOf(context).height * 0.72, 520),
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 14),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Choose a sample meal',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: _sampleMeals.length,
                  itemBuilder: (context, index) {
                    final meal = _sampleMeals[index];
                    return ListTile(
                      key: Key('sample-meal-$index'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 5,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.asset(
                          meal.path,
                          width: 56,
                          height: 56,
                          fit: BoxFit.cover,
                        ),
                      ),
                      title: Text(meal.name),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () => Navigator.of(context).pop(meal.path),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showManualMealSheet({_MealEntry? editingMeal}) async {
    final foodUnit = MeasurementUnitsScope.of(context).units.foodWeight;
    String portionInputText(double grams) =>
        foodUnit == FoodWeightUnit.g && editingMeal != null && grams >= 0.1
        ? grams.toStringAsFixed(1)
        : foodUnit.inputText(grams);

    double? parsePortionGrams(String text) {
      final amount = _parseNonNegative(text);
      if (amount == null) return null;
      final grams = foodUnit.toGrams(amount);
      return grams.isFinite ? grams : null;
    }

    var portionReviewed = editingMeal?.portionReviewed ?? true;
    final nameCtrl = TextEditingController(text: editingMeal?.name ?? '');
    final kcalCtrl = TextEditingController(
      text: editingMeal == null ? '' : editingMeal.kcal.toStringAsFixed(1),
    );
    final gramsCtrl = TextEditingController(
      text: editingMeal?.portionG == null
          ? ''
          : portionInputText(editingMeal!.portionG!),
    );
    final proteinCtrl = TextEditingController(
      text: editingMeal == null ? '' : editingMeal.proteinG.toStringAsFixed(1),
    );
    final fatCtrl = TextEditingController(
      text: editingMeal == null ? '' : editingMeal.fatG.toStringAsFixed(1),
    );
    final carbsCtrl = TextEditingController(
      text: editingMeal == null ? '' : editingMeal.carbsG.toStringAsFixed(1),
    );
    final dismissedExampleHints = <_MealEditField>{};
    StateSetter? updateExampleHints;
    void dismissExampleHint(_MealEditField field) {
      if (editingMeal != null || !dismissedExampleHints.add(field)) return;
      updateExampleHints?.call(() {});
    }

    var selectedMealType =
        editingMeal?.userSelectedType ??
        editingMeal?.finalType ??
        classifyMealTypeByTime(_now);
    var formDraft = _MealFormDraft.fromMeal(editingMeal);
    _MealEditField? activeNumericEdit;
    var numericEditBase = formDraft;
    void endNumericEdit() {
      activeNumericEdit = null;
      numericEditBase = formDraft;
    }

    final initialFormDraft = formDraft;
    final initialMealType = selectedMealType;
    final initialMealName = nameCtrl.text;
    String? formMessage = formDraft.inlineMessage;
    var isApplyingDraft = false;
    final manuallyEnteredMacroFields = <_MealEditField>{};
    var isShowingCalculatedCaloriesDialog = false;
    final mealEditSource = editingMeal == null ? 'add' : 'edit';

    bool isMacroField(_MealEditField field) {
      return field == _MealEditField.protein ||
          field == _MealEditField.fat ||
          field == _MealEditField.carbs;
    }

    bool hasAllManualMacros() {
      return manuallyEnteredMacroFields.containsAll(const <_MealEditField>{
        _MealEditField.protein,
        _MealEditField.fat,
        _MealEditField.carbs,
      });
    }

    bool caloriesAreCalculated() {
      return editingMeal == null &&
          hasAllManualMacros() &&
          !formDraft.isManualCalorieOverride;
    }

    String numericHint(
      _MealEditField field,
      double? originalValue,
      String example,
    ) {
      if (editingMeal != null && originalValue != null) {
        return _formatMealSheetNumber(originalValue);
      }
      if (editingMeal == null && dismissedExampleHints.contains(field)) {
        return '';
      }
      return 'e.g. $example';
    }

    void updateControllerText(TextEditingController controller, String text) {
      controller.value = controller.value.copyWith(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: TextRange.empty,
      );
    }

    void syncControllersFromDraft({_MealEditField? preserveField}) {
      if (isApplyingDraft) return;
      isApplyingDraft = true;
      void syncNumericController({
        required TextEditingController controller,
        required _MealEditField field,
        required double value,
      }) {
        if (field == preserveField) return;
        if (editingMeal == null &&
            field == _MealEditField.calories &&
            !formDraft.isManualCalorieOverride &&
            !hasAllManualMacros()) {
          if (controller.text.isNotEmpty) updateControllerText(controller, '');
          return;
        }
        if (editingMeal == null && controller.text.isEmpty && value == 0) {
          return;
        }
        updateControllerText(
          controller,
          field == _MealEditField.weight
              ? portionInputText(value)
              : editingMeal == null
              ? _formatMealSheetNumber(value)
              : value.toStringAsFixed(1),
        );
      }

      syncNumericController(
        controller: kcalCtrl,
        field: _MealEditField.calories,
        value: formDraft.kcal,
      );
      syncNumericController(
        controller: gramsCtrl,
        field: _MealEditField.weight,
        value: formDraft.grams,
      );
      syncNumericController(
        controller: proteinCtrl,
        field: _MealEditField.protein,
        value: formDraft.proteinG,
      );
      syncNumericController(
        controller: fatCtrl,
        field: _MealEditField.fat,
        value: formDraft.fatG,
      );
      syncNumericController(
        controller: carbsCtrl,
        field: _MealEditField.carbs,
        value: formDraft.carbsG,
      );
      isApplyingDraft = false;
    }

    Future<void> showCalculatedCaloriesWarning(
      StateSetter setSheetState,
    ) async {
      if (!caloriesAreCalculated() || isShowingCalculatedCaloriesDialog) {
        return;
      }
      isShowingCalculatedCaloriesDialog = true;
      final shouldEdit = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Dialog(
          key: const Key('calorie-calculated-dialog'),
          insetPadding: const EdgeInsets.symmetric(horizontal: 30),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 20,
                      color: Color(0xFF356AE6),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Calculated calories',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'Calculated from protein × 4, fat × 9 and carbs × 4. Usually accurate — edit only if you know the exact recipe.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: Color(0xFF4B5563),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: const Key('calorie-override-keep'),
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Keep calculated'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('calorie-override-edit'),
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: const Text('Edit anyway'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      isShowingCalculatedCaloriesDialog = false;
      if (shouldEdit != true || !mounted) return;

      formDraft = formDraft.enableManualCalorieOverride();
      setSheetState(() {
        formMessage = null;
      });
    }

    void handleFieldChanged(
      _MealEditField field,
      String rawValue,
      StateSetter setSheetState,
    ) {
      if (isApplyingDraft) return;
      // Treat successive keystrokes as one edit. An intermediate zero/empty
      // value must not replace the portion or macro ratios used as the basis.
      if (editingMeal != null && activeNumericEdit != field) {
        activeNumericEdit = field;
        numericEditBase = formDraft;
      }
      final parsedValue = field == _MealEditField.weight
          ? parsePortionGrams(rawValue)
          : _parseNonNegative(rawValue);
      if (parsedValue == null) {
        if (editingMeal == null && isMacroField(field)) {
          manuallyEnteredMacroFields.remove(field);
          if (!formDraft.isManualCalorieOverride) {
            updateControllerText(kcalCtrl, '');
          }
        }
        setSheetState(() {
          if (formDraft.inlineMessage == null) {
            formMessage = null;
          }
        });
        return;
      }

      if (field == _MealEditField.weight && parsedValue > 0) {
        portionReviewed = true;
      }
      if (editingMeal == null && isMacroField(field)) {
        manuallyEnteredMacroFields.add(field);
      }
      if (editingMeal == null) {
        formDraft =
            field == _MealEditField.calories &&
                formDraft.isManualCalorieOverride
            ? formDraft.applyManualCalorieOverride(parsedValue)
            : formDraft.applyAddMealEdit(field, parsedValue);
      } else {
        formDraft = numericEditBase.applyUserEdit(field, parsedValue);
      }
      syncControllersFromDraft(preserveField: field);
      setSheetState(() {
        formMessage = formDraft.inlineMessage;
      });
    }

    void unlockField(_MealEditField field, StateSetter setSheetState) {
      formDraft = formDraft.unlockField(field);
      endNumericEdit();
      syncControllersFromDraft();
      _trackMealEditEvent('meal_edit_unlock_field', {
        'source': mealEditSource,
        'field': field.name,
        'locked_fields_count': formDraft.lockedFields.length,
        'manually_edited_macro_count':
            formDraft.manuallyEditedMacroFields.length,
        'has_conflict': formDraft.errorMessage != null,
      });
      setSheetState(() {
        formMessage = formDraft.inlineMessage;
      });
    }

    void lockField(_MealEditField field, StateSetter setSheetState) {
      if (formDraft.isLocked(field)) return;
      formDraft = formDraft.lockField(field);
      endNumericEdit();
      syncControllersFromDraft();
      _trackMealEditEvent('meal_edit_lock_field', {
        'source': mealEditSource,
        'field': field.name,
        'locked_fields_count': formDraft.lockedFields.length,
        'manually_edited_macro_count':
            formDraft.manuallyEditedMacroFields.length,
        'has_conflict': formDraft.errorMessage != null,
      });
      setSheetState(() {
        formMessage = formDraft.inlineMessage;
      });
    }

    void resetAutoCalc(StateSetter setSheetState) {
      formDraft = formDraft.resetAutoCalc();
      endNumericEdit();
      syncControllersFromDraft();
      _trackMealEditEvent('meal_edit_reset_auto_calc', {
        'source': mealEditSource,
        'locked_fields_count': formDraft.lockedFields.length,
        'manually_edited_macro_count':
            formDraft.manuallyEditedMacroFields.length,
        'has_conflict': formDraft.errorMessage != null,
      });
      setSheetState(() {
        formMessage = formDraft.inlineMessage;
      });
    }

    void useCalculatedCalories(StateSetter setSheetState) {
      if (editingMeal != null || !hasAllManualMacros()) return;
      formDraft = formDraft.useCalculatedCalories();
      endNumericEdit();
      syncControllersFromDraft();
      _trackMealEditEvent('meal_edit_use_calculated_calories', {
        'source': mealEditSource,
        'locked_fields_count': formDraft.lockedFields.length,
        'manually_edited_macro_count':
            formDraft.manuallyEditedMacroFields.length,
      });
      setSheetState(() {
        formMessage = null;
      });
    }

    bool hasSessionRestoreChanges() {
      return portionReviewed != (editingMeal?.portionReviewed ?? true) ||
          !formDraft.isSameSessionState(initialFormDraft) ||
          selectedMealType != initialMealType ||
          nameCtrl.text != initialMealName;
    }

    void restoreSessionStart(StateSetter setSheetState) {
      portionReviewed = editingMeal?.portionReviewed ?? true;
      formDraft = initialFormDraft;
      endNumericEdit();
      selectedMealType = initialMealType;
      updateControllerText(nameCtrl, initialMealName);
      syncControllersFromDraft();
      _trackMealEditEvent('meal_edit_restore_session_start', {
        'source': mealEditSource,
        'locked_fields_count': formDraft.lockedFields.length,
        'manually_edited_macro_count':
            formDraft.manuallyEditedMacroFields.length,
        'has_conflict': formDraft.errorMessage != null,
      });
      setSheetState(() {
        formMessage = formDraft.inlineMessage;
      });
    }

    Future<String?> showLockedCaloriesConfirm(
      _MealLockedCaloriesAutoAdjustProposal proposal,
    ) async {
      final action = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) {
          final bottomSafeArea = MediaQuery.paddingOf(sheetContext).bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, bottomSafeArea + 12),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Keep calories fixed?',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'We’ll keep calories fixed and rebalance the other macros.',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        color: Color(0xFF4B5563),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Updated fields: ${proposal.adjustedFieldLabels.join(', ')}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            key: const Key('locked-calories-save-as-entered'),
                            onPressed: () => Navigator.of(
                              sheetContext,
                            ).pop('save_as_entered'),
                            child: const Text('Save as entered'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            key: const Key('locked-calories-auto-save'),
                            onPressed: () =>
                                Navigator.of(sheetContext).pop('auto_adjust'),
                            child: const Text('Auto-adjust & save'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
      return action;
    }

    void persistMealDraft(
      _MealFormDraft draftToSave,
      StateSetter setSheetState,
    ) {
      final meal = _buildManualMeal(
        portionReviewed: portionReviewed,
        original: editingMeal,
        name: nameCtrl.text,
        draft: draftToSave,
        mealType: selectedMealType,
      );
      if (meal == null) {
        setSheetState(
          () => formMessage =
              'Check fields: name is required and numbers must be >= 0.',
        );
        return;
      }

      setState(() {
        final idx = meals.indexWhere((m) => m.requestId == meal.requestId);
        if (idx >= 0) {
          meals[idx] = meal;
        } else {
          meals.insert(0, meal);
        }
        _rebuildSessionsForDay(meal.day, notify: false);
      });
      _notifyMealsChanged();
      if (editingMeal != null) {
        widget.analytics.track(
          AnalyticsEvent(
            AnalyticsEvents.mealEdited,
            properties: {'source': editingMeal.origin.name},
          ),
        );
      }
      Navigator.of(context).pop();
    }

    Future<void> deleteEditingMeal(BuildContext sheetContext) async {
      final mealToDelete = editingMeal;
      if (mealToDelete == null) return;
      final confirmed = await showDialog<bool>(
        context: sheetContext,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delete this meal?'),
          content: const Text('This removes it from your meal history.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('meal-delete-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB42318),
              ),
              child: const Text('Delete meal'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || !sheetContext.mounted) return;
      setState(() {
        meals.removeWhere((meal) => meal.requestId == mealToDelete.requestId);
        _rebuildSessionsForDay(mealToDelete.day, notify: false);
      });
      _notifyMealsChanged();
      widget.analytics.track(
        AnalyticsEvent(
          AnalyticsEvents.mealDeleted,
          properties: {'source': mealToDelete.origin.name},
        ),
      );
      Navigator.of(sheetContext).pop();
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final media = MediaQuery.of(context);
        final bottomInset = max(
          media.viewInsets.bottom,
          media.padding.bottom + 16,
        );

        return AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: EdgeInsets.fromLTRB(12, 8, 12, bottomInset),
          child: StatefulBuilder(
            builder: (context, setSheetState) {
              updateExampleHints = setSheetState;
              final showCalculatedCalories = caloriesAreCalculated();
              final caloriesAwaitMacros =
                  editingMeal == null && !hasAllManualMacros();
              final showUseCalculatedCalories =
                  editingMeal == null &&
                  formDraft.isManualCalorieOverride &&
                  hasAllManualMacros();
              final showEditRecalculate =
                  editingMeal != null && formDraft.shouldShowResetAutoCalc;
              final showEditRevert =
                  editingMeal != null && hasSessionRestoreChanges();
              Widget caloriesInput() => _sheetInput(
                controller: kcalCtrl,
                fieldKeySuffix: 'calories',
                label: 'Calories',
                labelTrailing: showCalculatedCalories
                    ? const _CalculatedFieldBadge()
                    : null,
                hint: caloriesAwaitMacros
                    ? 'Auto-calculated from macros'
                    : numericHint(
                        _MealEditField.calories,
                        editingMeal?.kcal,
                        '400',
                      ),
                readOnly: caloriesAwaitMacros || showCalculatedCalories,
                onTap: showCalculatedCalories
                    ? () => showCalculatedCaloriesWarning(setSheetState)
                    : () => dismissExampleHint(_MealEditField.calories),
                onFocus: () => dismissExampleHint(_MealEditField.calories),
                numeric: true,
                suffixText: 'kcal',
                isLocked:
                    editingMeal != null &&
                    formDraft.isLocked(_MealEditField.calories),
                onDoubleTapLock: editingMeal == null
                    ? null
                    : () => lockField(_MealEditField.calories, setSheetState),
                onUnlock: editingMeal == null
                    ? null
                    : () => unlockField(_MealEditField.calories, setSheetState),
                onChanged: (value) => handleFieldChanged(
                  _MealEditField.calories,
                  value,
                  setSheetState,
                ),
              );
              return Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                child: SizedBox(
                  height: min(
                    media.size.height * 0.9,
                    media.size.height - bottomInset - 8,
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                        child: Row(
                          children: [
                            Text(
                              editingMeal == null ? 'Add Meal' : 'Edit Meal',
                              style: const TextStyle(
                                fontSize: 34 / 1.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _sheetInput(
                                controller: nameCtrl,
                                label: 'Meal Name',
                                hint: 'e.g. Caesar Salad',
                              ),
                              const SizedBox(height: 12),
                              if (editingMeal != null) ...[
                                caloriesInput(),
                                const SizedBox(height: 12),
                              ],
                              Row(
                                children: [
                                  Expanded(
                                    child: _sheetInput(
                                      controller: gramsCtrl,
                                      fieldKeySuffix: 'weight',
                                      label: 'Weight',
                                      labelAccessory:
                                          editingMeal?.origin ==
                                                  MealOrigin.ai &&
                                              !portionReviewed
                                          ? TextButton(
                                              key: const Key(
                                                'portion-mark-reviewed',
                                              ),
                                              style: TextButton.styleFrom(
                                                foregroundColor: const Color(
                                                  0xFF64748B,
                                                ),
                                                minimumSize: const Size(44, 32),
                                                padding: EdgeInsets.zero,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              onPressed: () => setSheetState(
                                                () => portionReviewed = true,
                                              ),
                                              child: const Tooltip(
                                                message:
                                                    'Estimated weight. Mark as checked. To correct it, edit the number.',
                                                child: Text(
                                                  '≈',
                                                  semanticsLabel:
                                                      'Estimated weight. Mark as checked',
                                                  style: TextStyle(
                                                    fontSize: 20,
                                                    height: 1,
                                                  ),
                                                ),
                                              ),
                                            )
                                          : null,
                                      hint: numericHint(
                                        _MealEditField.weight,
                                        editingMeal?.portionG == null
                                            ? null
                                            : foodUnit.fromGrams(
                                                editingMeal!.portionG!,
                                              ),
                                        foodUnit.inputText(250),
                                      ),
                                      onTap: () => dismissExampleHint(
                                        _MealEditField.weight,
                                      ),
                                      onFocus: () => dismissExampleHint(
                                        _MealEditField.weight,
                                      ),
                                      numeric: true,
                                      suffixText: foodUnit.name,
                                      isLocked:
                                          editingMeal != null &&
                                          formDraft.isLocked(
                                            _MealEditField.weight,
                                          ),
                                      onDoubleTapLock: editingMeal == null
                                          ? null
                                          : () => lockField(
                                              _MealEditField.weight,
                                              setSheetState,
                                            ),
                                      onUnlock: editingMeal == null
                                          ? null
                                          : () => unlockField(
                                              _MealEditField.weight,
                                              setSheetState,
                                            ),
                                      onChanged: (value) => handleFieldChanged(
                                        _MealEditField.weight,
                                        value,
                                        setSheetState,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _sheetInput(
                                      controller: proteinCtrl,
                                      fieldKeySuffix: 'protein',
                                      label: 'Protein',
                                      hint: numericHint(
                                        _MealEditField.protein,
                                        editingMeal?.proteinG,
                                        '20',
                                      ),
                                      onTap: () => dismissExampleHint(
                                        _MealEditField.protein,
                                      ),
                                      onFocus: () => dismissExampleHint(
                                        _MealEditField.protein,
                                      ),
                                      numeric: true,
                                      suffixText: 'g',
                                      isLocked:
                                          editingMeal != null &&
                                          formDraft.isLocked(
                                            _MealEditField.protein,
                                          ),
                                      onDoubleTapLock: editingMeal == null
                                          ? null
                                          : () => lockField(
                                              _MealEditField.protein,
                                              setSheetState,
                                            ),
                                      onUnlock: editingMeal == null
                                          ? null
                                          : () => unlockField(
                                              _MealEditField.protein,
                                              setSheetState,
                                            ),
                                      onChanged: (value) => handleFieldChanged(
                                        _MealEditField.protein,
                                        value,
                                        setSheetState,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (foodUnit == FoodWeightUnit.oz &&
                                  formDraft.grams > 0 &&
                                  (parsePortionGrams(gramsCtrl.text) ?? 0) > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '≈ ${FoodWeightUnit.g.format(formDraft.grams)}',
                                    key: const Key('meal-portion-grams'),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _sheetInput(
                                      controller: fatCtrl,
                                      fieldKeySuffix: 'fat',
                                      label: 'Fat',
                                      hint: numericHint(
                                        _MealEditField.fat,
                                        editingMeal?.fatG,
                                        '8',
                                      ),
                                      onTap: () => dismissExampleHint(
                                        _MealEditField.fat,
                                      ),
                                      onFocus: () => dismissExampleHint(
                                        _MealEditField.fat,
                                      ),
                                      numeric: true,
                                      suffixText: 'g',
                                      isLocked:
                                          editingMeal != null &&
                                          formDraft.isLocked(
                                            _MealEditField.fat,
                                          ),
                                      onDoubleTapLock: editingMeal == null
                                          ? null
                                          : () => lockField(
                                              _MealEditField.fat,
                                              setSheetState,
                                            ),
                                      onUnlock: editingMeal == null
                                          ? null
                                          : () => unlockField(
                                              _MealEditField.fat,
                                              setSheetState,
                                            ),
                                      onChanged: (value) => handleFieldChanged(
                                        _MealEditField.fat,
                                        value,
                                        setSheetState,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _sheetInput(
                                      controller: carbsCtrl,
                                      fieldKeySuffix: 'carbs',
                                      label: 'Carbs',
                                      hint: numericHint(
                                        _MealEditField.carbs,
                                        editingMeal?.carbsG,
                                        '30',
                                      ),
                                      onTap: () => dismissExampleHint(
                                        _MealEditField.carbs,
                                      ),
                                      onFocus: () => dismissExampleHint(
                                        _MealEditField.carbs,
                                      ),
                                      numeric: true,
                                      suffixText: 'g',
                                      isLocked:
                                          editingMeal != null &&
                                          formDraft.isLocked(
                                            _MealEditField.carbs,
                                          ),
                                      onDoubleTapLock: editingMeal == null
                                          ? null
                                          : () => lockField(
                                              _MealEditField.carbs,
                                              setSheetState,
                                            ),
                                      onUnlock: editingMeal == null
                                          ? null
                                          : () => unlockField(
                                              _MealEditField.carbs,
                                              setSheetState,
                                            ),
                                      onChanged: (value) => handleFieldChanged(
                                        _MealEditField.carbs,
                                        value,
                                        setSheetState,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (editingMeal == null) ...[
                                const SizedBox(height: 12),
                                caloriesInput(),
                                if (showUseCalculatedCalories) ...[
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.center,
                                    child: TextButton.icon(
                                      key: const Key('use-calculated-calories'),
                                      onPressed: () =>
                                          useCalculatedCalories(setSheetState),
                                      icon: const Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 17,
                                      ),
                                      label: const Text(
                                        'Use calculated calories',
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xFF2856C8,
                                        ),
                                        backgroundColor: const Color(
                                          0xFFEAF0FF,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                              SizedBox(
                                height: showUseCalculatedCalories ? 4 : 14,
                              ),
                              const Text(
                                'Meal Type',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _mealTypeTile(
                                      key: const Key('meal-type-breakfast'),
                                      mealType: MealType.breakfast,
                                      selected:
                                          selectedMealType ==
                                          MealType.breakfast,
                                      onTap: () => setSheetState(
                                        () => selectedMealType =
                                            MealType.breakfast,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _mealTypeTile(
                                      key: const Key('meal-type-lunch'),
                                      mealType: MealType.lunch,
                                      selected:
                                          selectedMealType == MealType.lunch,
                                      onTap: () => setSheetState(
                                        () => selectedMealType = MealType.lunch,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _mealTypeTile(
                                      key: const Key('meal-type-dinner'),
                                      mealType: MealType.dinner,
                                      selected:
                                          selectedMealType == MealType.dinner,
                                      onTap: () => setSheetState(
                                        () =>
                                            selectedMealType = MealType.dinner,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _mealTypeTile(
                                      key: const Key('meal-type-snack'),
                                      mealType: MealType.snack,
                                      selected:
                                          selectedMealType == MealType.snack,
                                      onTap: () => setSheetState(
                                        () => selectedMealType = MealType.snack,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (showEditRecalculate || showEditRevert) ...[
                                const SizedBox(height: 12),
                                IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (showEditRecalculate)
                                        Expanded(
                                          child: TextButton.icon(
                                            key: const Key(
                                              'recalculate-from-macros',
                                            ),
                                            onPressed: () =>
                                                resetAutoCalc(setSheetState),
                                            icon: const Icon(
                                              Icons.refresh_rounded,
                                              size: 18,
                                            ),
                                            label: const Text(
                                              'Recalculate from macros',
                                              textAlign: TextAlign.center,
                                            ),
                                            style: TextButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFFB45309,
                                              ),
                                              backgroundColor: const Color(
                                                0xFFFFF7D6,
                                              ),
                                              minimumSize: const Size(0, 60),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 10,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (showEditRecalculate && showEditRevert)
                                        const SizedBox(width: 10),
                                      if (showEditRevert)
                                        Expanded(
                                          child: TextButton.icon(
                                            key: const Key('revert-changes'),
                                            onPressed: () =>
                                                restoreSessionStart(
                                                  setSheetState,
                                                ),
                                            icon: const Icon(
                                              Icons.undo_rounded,
                                              size: 18,
                                            ),
                                            label: const Text(
                                              'Revert changes',
                                              textAlign: TextAlign.center,
                                            ),
                                            style: TextButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFF7C3AED,
                                              ),
                                              backgroundColor: const Color(
                                                0xFFF5F3FF,
                                              ),
                                              minimumSize: const Size(0, 60),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 10,
                                                  ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 20),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (formMessage != null) ...[
                              Container(
                                key: const Key('meal-form-message'),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF7D6),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFFFACC15),
                                  ),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Text(
                                  formMessage!,
                                  style: const TextStyle(
                                    color: Color(0xFF92400E),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            SizedBox(
                              key: const Key('manual-meal-submit'),
                              width: double.infinity,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF7E9EF1),
                                  minimumSize: const Size.fromHeight(58),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                onPressed: () async {
                                  final gramsValue = parsePortionGrams(
                                    gramsCtrl.text,
                                  );
                                  if (gramsValue == null || gramsValue <= 0) {
                                    setSheetState(
                                      () => formMessage =
                                          'Enter a food weight greater than 0 ${foodUnit.name}.',
                                    );
                                    return;
                                  }
                                  final kcalValue = _parseNonNegative(
                                    kcalCtrl.text,
                                  );
                                  final proteinValue = _parseNonNegative(
                                    proteinCtrl.text,
                                  );
                                  final fatValue = _parseNonNegative(
                                    fatCtrl.text,
                                  );
                                  final carbsValue = _parseNonNegative(
                                    carbsCtrl.text,
                                  );
                                  if (nameCtrl.text.trim().isEmpty ||
                                      kcalValue == null ||
                                      proteinValue == null ||
                                      fatValue == null ||
                                      carbsValue == null) {
                                    setSheetState(
                                      () => formMessage =
                                          'Check fields: name is required and numbers must be >= 0.',
                                    );
                                    return;
                                  }

                                  final autoAdjustProposal = formDraft
                                      .buildAutoAdjustedDraftRespectingAllManualMacroChanges();
                                  if (autoAdjustProposal != null) {
                                    _trackMealEditEvent(
                                      'meal_edit_locked_conflict_prompt_shown',
                                      {
                                        'source': mealEditSource,
                                        'locked_fields_count':
                                            formDraft.lockedFields.length,
                                        'manually_edited_macro_count': formDraft
                                            .manuallyEditedMacroFields
                                            .length,
                                        'adjusted_fields': autoAdjustProposal
                                            .adjustedFields
                                            .map((field) => field.name)
                                            .toList(growable: false),
                                        'has_conflict':
                                            formDraft.errorMessage != null,
                                      },
                                    );
                                    final confirmAction =
                                        await showLockedCaloriesConfirm(
                                          autoAdjustProposal,
                                        );
                                    if (confirmAction == 'save_as_entered') {
                                      _trackMealEditEvent(
                                        'meal_edit_locked_conflict_save_as_entered',
                                        {
                                          'source': mealEditSource,
                                          'locked_fields_count':
                                              formDraft.lockedFields.length,
                                          'manually_edited_macro_count':
                                              formDraft
                                                  .manuallyEditedMacroFields
                                                  .length,
                                          'adjusted_fields': autoAdjustProposal
                                              .adjustedFields
                                              .map((field) => field.name)
                                              .toList(growable: false),
                                          'has_conflict':
                                              formDraft.errorMessage != null,
                                        },
                                      );
                                    } else if (confirmAction != 'auto_adjust') {
                                      return;
                                    } else {
                                      formDraft =
                                          autoAdjustProposal.adjustedDraft;
                                      syncControllersFromDraft();
                                      _trackMealEditEvent(
                                        'meal_edit_locked_conflict_auto_adjust_saved',
                                        {
                                          'source': mealEditSource,
                                          'locked_fields_count':
                                              formDraft.lockedFields.length,
                                          'manually_edited_macro_count':
                                              formDraft
                                                  .manuallyEditedMacroFields
                                                  .length,
                                          'adjusted_fields': autoAdjustProposal
                                              .adjustedFields
                                              .map((field) => field.name)
                                              .toList(growable: false),
                                          'has_conflict':
                                              formDraft.errorMessage != null,
                                        },
                                      );
                                      setSheetState(() {
                                        formMessage = formDraft.inlineMessage;
                                      });
                                    }
                                  } else if (formDraft
                                      .hasCaloriesLockedConflict) {
                                    _trackMealEditEvent(
                                      'meal_edit_locked_conflict_unresolvable',
                                      {
                                        'source': mealEditSource,
                                        'locked_fields_count':
                                            formDraft.lockedFields.length,
                                        'manually_edited_macro_count': formDraft
                                            .manuallyEditedMacroFields
                                            .length,
                                        'has_conflict':
                                            formDraft.errorMessage != null,
                                      },
                                    );
                                    setSheetState(() {
                                      formMessage = formDraft.inlineMessage;
                                    });
                                  }
                                  persistMealDraft(formDraft, setSheetState);
                                },
                                child: Text(
                                  editingMeal == null
                                      ? 'Add Meal'
                                      : 'Save Changes',
                                  style: const TextStyle(
                                    fontSize: 22 / 1.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            if (editingMeal != null) ...[
                              const SizedBox(height: 6),
                              Center(
                                child: TextButton(
                                  key: const Key('meal-delete-trigger'),
                                  onPressed: () => deleteEditingMeal(context),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFB42318),
                                  ),
                                  child: const Text('Delete meal'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _sheetInput({
    required TextEditingController controller,
    required String label,
    required String hint,
    String? fieldKeySuffix,
    String? suffixText,
    bool numeric = false,
    bool readOnly = false,
    bool isLocked = false,
    Widget? labelTrailing,
    Widget? labelAccessory,
    VoidCallback? onDoubleTapLock,
    VoidCallback? onUnlock,
    VoidCallback? onTap,
    VoidCallback? onFocus,
    ValueChanged<String>? onChanged,
  }) {
    final borderColor = isLocked
        ? const Color(0xFFFACC15)
        : const Color(0x00000000);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              ?labelAccessory,
              if (labelTrailing != null) ...[const Spacer(), labelTrailing],
            ],
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onDoubleTap: isLocked ? null : onDoubleTapLock,
          behavior: HitTestBehavior.translucent,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Listener(
                onPointerDown: onTap == null ? null : (_) => onTap(),
                child: Container(
                  key: fieldKeySuffix == null
                      ? null
                      : Key('meal-input-$fieldKeySuffix'),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2F4F8),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: borderColor,
                      width: isLocked ? 2 : 0,
                    ),
                  ),
                  child: Focus(
                    onFocusChange: (hasFocus) {
                      if (hasFocus) onFocus?.call();
                    },
                    child: TextField(
                      controller: controller,
                      readOnly: readOnly,
                      showCursor: !readOnly,
                      onTap: onTap,
                      onChanged: onChanged,
                      keyboardType: numeric
                          ? const TextInputType.numberWithOptions(decimal: true)
                          : TextInputType.text,
                      decoration: InputDecoration(
                        hintText: hint,
                        suffixText: suffixText,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        suffixStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                        filled: true,
                        fillColor: Colors.transparent,
                        contentPadding: EdgeInsets.fromLTRB(
                          14,
                          14,
                          isLocked ? 40 : 14,
                          14,
                        ),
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
                          borderSide: BorderSide(
                            color: isLocked
                                ? const Color(0xFFFACC15)
                                : const Color(0xFF7E9EF1),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (isLocked && onUnlock != null)
                Positioned(
                  right: -6,
                  bottom: -6,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: Key('meal-lock-${fieldKeySuffix ?? label}'),
                      onTap: onUnlock,
                      borderRadius: BorderRadius.circular(16),
                      child: Ink(
                        width: 26,
                        height: 26,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFACC15),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x22000000),
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.lock_rounded,
                          size: 14,
                          color: Color(0xFF7C2D12),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mealTypeTile({
    required Key key,
    required MealType mealType,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 88,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEFF4FF) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? const Color(0xFF2563EB) : const Color(0xFFD5DAE5),
            width: selected ? 2 : 1.2,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              mealTypeIcon(mealType),
              color: selected
                  ? const Color(0xFF2563EB)
                  : const Color(0xFF8E97A8),
              size: 26,
            ),
            const SizedBox(height: 6),
            Text(
              mealTypeLabel(mealType),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected
                    ? const Color(0xFF1E3A8A)
                    : const Color(0xFF111827),
              ),
            ),
          ],
        ),
      ),
    );
  }

  _MealEntry? _buildManualMeal({
    required bool portionReviewed,
    required _MealEntry? original,
    required String name,
    required _MealFormDraft draft,
    required MealType mealType,
  }) {
    final mealName = name.trim();
    if (mealName.isEmpty || draft.grams <= 0) {
      return null;
    }

    if (original != null) {
      final per100Factor = 100.0 / draft.grams;
      final historyMode = _historyModeForMealType(
        consumedAt: original.consumedAt,
        mealType: mealType,
      );
      final categoryPlacedAt = historyMode == MealHistoryMode.categoryOnly
          ? (original.historyMode != MealHistoryMode.categoryOnly ||
                    original.finalType != mealType
                ? _now
                : original.categoryPlacedAt ?? original.loggedAt)
          : null;

      return _MealEntry(
        requestId: original.requestId,
        origin: original.origin,
        name: mealName,
        day: original.day,
        timestamp: original.timestamp,
        loggedAt: original.loggedAt,
        historyMode: historyMode,
        categoryPlacedAt: categoryPlacedAt,
        kcal: draft.kcal,
        proteinG: draft.proteinG,
        carbsG: draft.carbsG,
        fatG: draft.fatG,
        portionG: draft.grams,
        confidence: original.confidence,
        portionReviewed: portionReviewed,
        revision: original.revision + 1,
        per100Kcal: draft.kcal * per100Factor,
        per100ProteinG: draft.proteinG * per100Factor,
        per100CarbsG: draft.carbsG * per100Factor,
        per100FatG: draft.fatG * per100Factor,
        userSelectedType: mealType,
        sessionId: original.sessionId,
        autoDetectedType: original.autoDetectedType,
        autoDetectedTier: original.autoDetectedTier,
        finalType: mealType,
        finalTier: original.finalTier,
      );
    }

    final factor = 100.0 / draft.grams;
    final now = _now;
    final entryTimestamp = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
      now.microsecond,
    );
    final historyMode = _historyModeForMealType(
      consumedAt: entryTimestamp,
      mealType: mealType,
    );
    return _MealEntry(
      requestId: 'manual_${DateTime.now().microsecondsSinceEpoch}',
      origin: MealOrigin.manual,
      name: mealName,
      day: _selectedDate,
      timestamp: entryTimestamp,
      loggedAt: now,
      historyMode: historyMode,
      categoryPlacedAt: historyMode == MealHistoryMode.categoryOnly
          ? now
          : null,
      kcal: draft.kcal,
      proteinG: draft.proteinG,
      carbsG: draft.carbsG,
      fatG: draft.fatG,
      portionG: draft.grams,
      confidence: 1.0,
      portionReviewed: true,
      per100Kcal: draft.kcal * factor,
      per100ProteinG: draft.proteinG * factor,
      per100CarbsG: draft.carbsG * factor,
      per100FatG: draft.fatG * factor,
      userSelectedType: mealType,
      sessionId: '',
      autoDetectedType: MealType.snack,
      autoDetectedTier: MealSessionTier.extra,
      finalType: mealType,
      finalTier: MealSessionTier.extra,
    );
  }

  MealHistoryMode _historyModeForMealType({
    required DateTime consumedAt,
    required MealType mealType,
  }) => classifyMealTypeByTime(consumedAt) == mealType
      ? MealHistoryMode.timed
      : MealHistoryMode.categoryOnly;

  double? _parseNonNegative(String value) {
    final parsed = parseMeasurement(value);
    if (parsed == null || parsed < 0) return null;
    return parsed;
  }

  String _formatMealSheetNumber(double value) {
    if ((value - value.roundToDouble()).abs() < 0.0001) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(1);
  }

  Future<void> _showPortionBottomSheet() async {
    final response = widget.controller.state.response;
    if (response == null) return;
    final baseRevision = _mealById(response.requestId)?.revision ?? 0;
    final foodUnit = MeasurementUnitsScope.of(context).units.foodWeight;
    final aiEstimate = response.meta.estimatedPortionG;
    final initialGrams = aiEstimate ?? 250.0;
    final initialText = foodUnit.inputText(initialGrams);
    final inputController = TextEditingController(text: initialText);

    double? enteredGrams() {
      if (inputController.text == initialText) return initialGrams;
      final amount = parseMeasurement(inputController.text);
      if (amount == null) return null;
      final grams = foodUnit.toGrams(amount);
      return grams.isFinite ? grams : null;
    }

    String? localError;
    bool submittingPortion = false;
    bool submittingAiEstimate = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        final media = MediaQuery.of(context);
        final bottomInset = max(
          media.viewInsets.bottom,
          media.padding.bottom + 16,
        );

        return AnimatedPadding(
          key: const Key('portion-sheet'),
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset),
          child: StatefulBuilder(
            builder: (context, setModalState) {
              final isLoading =
                  submittingPortion ||
                  widget.controller.state.status ==
                      HomeStatus.confirmingPortion;
              final previewGrams = enteredGrams();

              Future<void> submit({double? grams}) async {
                setModalState(() {
                  submittingPortion = true;
                  submittingAiEstimate = grams == null;
                  localError = null;
                });
                final ok = grams == null
                    ? await widget.controller.confirmPortionWithAiEstimate(
                        baseRevision: baseRevision,
                      )
                    : await widget.controller.confirmPortion(
                        grams,
                        baseRevision: baseRevision,
                      );
                if (!context.mounted) return;
                if (ok) {
                  Navigator.of(context).pop();
                  return;
                }
                final error = widget.controller.state.error;
                setModalState(() {
                  submittingPortion = false;
                  submittingAiEstimate = false;
                  if (error != null) {
                    localError = mapErrorCodeToMessage(
                      error.code,
                      foodWeightUnit: foodUnit,
                    );
                  }
                });
              }

              return Material(
                color: Colors.transparent,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Confirm portion',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Total weight of all food, including sides, without the plate. Enter it if known to refine the estimate.',
                      ),
                      const SizedBox(height: 6),
                      Text(
                        aiEstimate == null
                            ? 'AI estimate is unavailable.'
                            : 'AI estimate: ${foodUnit.format(aiEstimate)}',
                        key: const Key('portion-ai-estimate'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('portion-input'),
                        controller: inputController,
                        onChanged: (_) =>
                            setModalState(() => localError = null),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Total food weight (${foodUnit.name})',
                          helperText:
                              foodUnit == FoodWeightUnit.oz &&
                                  previewGrams != null &&
                                  previewGrams > 0
                              ? '≈ ${FoodWeightUnit.g.format(previewGrams)}'
                              : null,
                          errorText: localError,
                          errorMaxLines: 3,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const Key('portion-confirm'),
                          onPressed: isLoading
                              ? null
                              : () async {
                                  final grams = enteredGrams();
                                  final validation = foodUnit
                                      .validateConfirmation(grams);
                                  if (validation != null) {
                                    setModalState(
                                      () => localError = validation,
                                    );
                                    return;
                                  }
                                  await submit(grams: grams!);
                                },
                          child: isLoading && !submittingAiEstimate
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Confirm portion'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          key: const Key('portion-use-ai-estimate'),
                          onPressed: isLoading || aiEstimate == null
                              ? null
                              : () => submit(),
                          child: submittingAiEstimate
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Not sure, use AI estimate'),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<PhotoClarificationInput?> _showClarificationBottomSheet() async {
    PhotoClarificationInput? result;
    var skipTracked = false;
    DishCategory? selectedCategory;
    final selectedHints = <String>{};

    _trackClarificationEvent('prompt_shown', <String, Object?>{
      'categories': _clarificationOptions
          .map((option) => option.category.apiValue)
          .toList(growable: false),
    });

    await showModalBottomSheet<void>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        final media = MediaQuery.of(context);
        final bottomInset = max(
          media.viewInsets.bottom,
          media.padding.bottom + 20,
        );

        return StatefulBuilder(
          builder: (context, setModalState) {
            _ClarificationOption? activeOption;
            for (final option in _clarificationOptions) {
              if (option.category == selectedCategory) {
                activeOption = option;
                break;
              }
            }

            return SingleChildScrollView(
              key: const Key('clarification-sheet'),
              padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF4FF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Optional',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E3A8A),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Add a quick hint',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Best for soups, salads, pasta, and mixed dishes.',
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _clarificationOptions
                        .map(
                          (option) => ChoiceChip(
                            key: Key(
                              'clarification-category-${option.category.apiValue}',
                            ),
                            label: Text(option.label),
                            selected: selectedCategory == option.category,
                            onSelected: (selected) {
                              if (selected && option.hints.isEmpty) {
                                result = PhotoClarificationInput(
                                  dishCategory: option.category,
                                );
                                _trackClarificationEvent(
                                  'submitted',
                                  <String, Object?>{
                                    'category': option.category.apiValue,
                                    'hintCount': 0,
                                  },
                                );
                                Navigator.of(context).pop();
                                return;
                              }
                              setModalState(() {
                                selectedCategory = selected
                                    ? option.category
                                    : null;
                                selectedHints.clear();
                              });
                            },
                          ),
                        )
                        .toList(growable: false),
                  ),
                  if (activeOption != null &&
                      activeOption.hints.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Optional hints',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: activeOption.hints
                          .map(
                            (hint) => FilterChip(
                              key: Key('clarification-hint-$hint'),
                              label: Text(_clarificationHintLabel(hint)),
                              selected: selectedHints.contains(hint),
                              onSelected: (selected) {
                                setModalState(() {
                                  if (selected) {
                                    selectedHints.add(hint);
                                  } else {
                                    selectedHints.remove(hint);
                                  }
                                });
                              },
                            ),
                          )
                          .toList(growable: false),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('clarification-skip'),
                          onPressed: () {
                            skipTracked = true;
                            _trackClarificationEvent('prompt_skipped', {
                              'source': 'button',
                            });
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                          label: const Text('Skip'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          key: const Key('clarification-continue'),
                          onPressed: selectedCategory == null
                              ? null
                              : () {
                                  result = PhotoClarificationInput(
                                    dishCategory: selectedCategory,
                                    ingredientHints: selectedHints.toList(
                                      growable: false,
                                    ),
                                  );
                                  _trackClarificationEvent(
                                    'submitted',
                                    <String, Object?>{
                                      'category': selectedCategory!.apiValue,
                                      'hintCount': selectedHints.length,
                                    },
                                  );
                                  Navigator.of(context).pop();
                                },
                          child: const Text('Continue'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (result == null && !skipTracked) {
      _trackClarificationEvent('prompt_skipped', {'source': 'dismiss'});
    }
    return result;
  }

  void _showMealDetails(_MealEntry meal) {
    if (!widget.showDebugMealDetails) {
      _showManualMealSheet(editingMeal: meal);
      return;
    }
    final foodUnit = MeasurementUnitsScope.of(context).units.foodWeight;
    final grams = meal.portionG;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          insetPadding: const EdgeInsets.fromLTRB(16, 48, 16, 16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meal.name,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text('Meal type: ${mealTypeLabel(meal.finalType)}'),
                Text(
                  'Confidence: ${(meal.confidence * 100).toStringAsFixed(0)}%',
                ),
                if (!meal.isCategoryOnly)
                  Text('Time: ${_timeLabelFromDateTime(meal.consumedAt)}'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Portion: ${grams == null ? '—' : foodUnit.format(grams)}',
                      ),
                    ),
                    if (meal.origin == MealOrigin.ai && !meal.portionReviewed)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Tooltip(
                          message: 'Portion not yet checked',
                          child: Icon(
                            Icons.fact_check_outlined,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                  ],
                ),
                Text('Calories: ${meal.kcal.toStringAsFixed(1)} kcal'),
                Text('Protein: ${meal.proteinG.toStringAsFixed(1)} g'),
                Text('Fat: ${meal.fatG.toStringAsFixed(1)} g'),
                Text('Carbs: ${meal.carbsG.toStringAsFixed(1)} g'),
                const Divider(height: 24),
                const Text(
                  'Per 100 g',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text('Kcal: ${meal.per100Kcal.toStringAsFixed(1)}'),
                Text('P: ${meal.per100ProteinG.toStringAsFixed(1)} g'),
                Text('F: ${meal.per100FatG.toStringAsFixed(1)} g'),
                Text('C: ${meal.per100CarbsG.toStringAsFixed(1)} g'),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          _showManualMealSheet(editingMeal: meal);
                        },
                        child: const Text('Edit'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonal(
                        onPressed: () {
                          setState(() {
                            meals.removeWhere(
                              (m) => m.requestId == meal.requestId,
                            );
                            _rebuildSessionsForDay(meal.day, notify: false);
                          });
                          _notifyMealsChanged();
                          widget.analytics.track(
                            AnalyticsEvent(
                              AnalyticsEvents.mealDeleted,
                              properties: {'source': meal.origin.name},
                            ),
                          );
                          Navigator.of(dialogContext).pop();
                        },
                        child: const Text('Delete'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  _MealEntry? _mealById(String mealId) {
    for (final meal in meals) {
      if (meal.requestId == mealId) {
        return meal;
      }
    }
    return null;
  }

  double _categoryGoalKcal(MealType type, double dailyTarget) {
    switch (type) {
      case MealType.breakfast:
        return dailyTarget * 0.30;
      case MealType.lunch:
        return dailyTarget * 0.40;
      case MealType.dinner:
        return dailyTarget * 0.25;
      case MealType.snack:
        return dailyTarget * 0.05;
    }
  }

  List<_CategorySectionModel> _buildCategorySections(
    List<MealSession> sessions,
    List<_MealEntry> categoryOnlyMeals,
    double dailyTarget,
  ) {
    const orderedTypes = [
      MealType.breakfast,
      MealType.lunch,
      MealType.dinner,
      MealType.snack,
    ];

    final grouped = <MealType, List<MealSession>>{
      MealType.breakfast: <MealSession>[],
      MealType.lunch: <MealSession>[],
      MealType.dinner: <MealSession>[],
      MealType.snack: <MealSession>[],
    };

    for (final session in sessions) {
      grouped[session.finalType]!.add(session);
    }

    final categoryOnlyByType = <MealType, List<_MealEntry>>{
      for (final type in orderedTypes) type: <_MealEntry>[],
    };
    for (final meal in categoryOnlyMeals) {
      categoryOnlyByType[meal.finalType]!.add(meal);
    }

    for (final type in orderedTypes) {
      grouped[type]!.sort((a, b) => b.startTime.compareTo(a.startTime));
      categoryOnlyByType[type]!.sort((a, b) {
        final aPosition = a.categoryPlacedAt ?? a.loggedAt;
        final bPosition = b.categoryPlacedAt ?? b.loggedAt;
        final byPosition = aPosition.compareTo(bPosition);
        return byPosition != 0
            ? byPosition
            : a.requestId.compareTo(b.requestId);
      });
    }

    return orderedTypes
        .map((type) {
          final categorySessions = grouped[type]!;
          final categoryOnlyEntries = categoryOnlyByType[type]!;
          final mainSessions = <MealSession>[];
          final extraSessions = <MealSession>[];
          final snackSessions = <MealSession>[];

          if (type == MealType.snack) {
            snackSessions.addAll(categorySessions);
          } else {
            for (final session in categorySessions) {
              if (session.finalTier == MealSessionTier.mainMeal) {
                mainSessions.add(session);
              } else {
                extraSessions.add(session);
              }
            }
          }

          return _CategorySectionModel(
            type: type,
            goalKcal: _categoryGoalKcal(type, dailyTarget),
            consumedKcal:
                categorySessions.fold(
                  0.0,
                  (sum, session) => sum + session.totalKcal,
                ) +
                categoryOnlyEntries.fold(0.0, (sum, meal) => sum + meal.kcal),
            mainSessions: mainSessions,
            extraSessions: extraSessions,
            snackSessions: snackSessions,
            categoryOnlyMeals: categoryOnlyEntries,
          );
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final units = MeasurementUnitsScope.of(context).units;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final daySessions = _selectedSessions;
        final categoryOnlyMeals = _selectedMeals
            .where((meal) => meal.isCategoryOnly)
            .toList(growable: false);
        final latestMeal = _latestAddedMealForSelectedDay;
        final hasMealsForSelectedDay = _selectedMeals.isNotEmpty;
        final now = _now;

        final consumed = _sumKcal;
        final calorieTarget =
            widget.onboardingResult?.plan.calorieTarget.toDouble() ?? 2000.0;
        final remaining = max(0.0, calorieTarget - consumed);
        final over = max(0.0, consumed - calorieTarget);
        final progress = consumed <= 0
            ? 0.0
            : (consumed / calorieTarget).clamp(0.0, 1.0);
        final categorySections = _buildCategorySections(
          daySessions,
          categoryOnlyMeals,
          calorieTarget,
        );

        final protein = _sumProtein;
        final carbs = _sumCarbs;
        final fat = _sumFats;
        final proteinTarget =
            widget.onboardingResult?.plan.proteinTargetG.toDouble() ?? 150.0;
        final selectedDate = _selectedDate;
        final yesterday = DateTime(
          selectedDate.year,
          selectedDate.month,
          selectedDate.day - 1,
        );
        final coachContent = _coachEvaluator.evaluate(
          selectedDate: selectedDate,
          now: now,
          hasMealsForSelectedDay: hasMealsForSelectedDay,
          consumedKcal: consumed,
          consumedProtein: protein,
          calorieTarget: calorieTarget,
          proteinTarget: proteinTarget,
          yesterdayProtein: _proteinForDay(yesterday),
          hasMealsYesterday: meals.any(
            (meal) => _isSameDate(meal.day, yesterday),
          ),
        );

        final isLoading =
            state.status == HomeStatus.pickingImage ||
            state.status == HomeStatus.uploading ||
            state.status == HomeStatus.confirmingPortion;

        return Stack(
          children: [
            SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(fireCount: daySessions.length),
                    if (widget.isDemoQuickStart) ...[
                      const SizedBox(height: 14),
                      _buildDemoQuickStartCard(units),
                    ],
                    const SizedBox(height: 18),
                    _buildDaysRow(),
                    const SizedBox(height: 18),
                    if (state.error != null) ...[
                      _buildPhotoErrorCard(state.error!, units.foodWeight),
                      const SizedBox(height: 14),
                    ],
                    if (state.status == HomeStatus.draftReady) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFFE2E6EF)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Your photo is ready',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const Text(
                              'Continue when you are ready to log it.',
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilledButton(
                                  key: const Key('photo-draft-continue'),
                                  onPressed: _resumePhotoDraft,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF2B66F6),
                                  ),
                                  child: const Text('Continue'),
                                ),
                                TextButton(
                                  key: const Key('photo-draft-discard'),
                                  onPressed: widget.controller.discardPending,
                                  child: const Text('Discard'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    _buildCaloriesCard(
                      consumed: consumed,
                      target: calorieTarget,
                      remaining: remaining,
                      over: over,
                      progress: progress,
                    ),
                    const SizedBox(height: 14),
                    _CoachCard(content: coachContent),
                    const SizedBox(height: 14),
                    _buildMacros(protein: protein, carbs: carbs, fat: fat),
                    if (latestMeal != null) ...[
                      const SizedBox(height: 14),
                      _LatestAddedMealCard(
                        meal: latestMeal,
                        foodUnit: units.foodWeight,
                        onTap: () => _showMealDetails(latestMeal),
                      ),
                    ],
                    const SizedBox(height: 20),
                    const Text(
                      'History',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!hasMealsForSelectedDay)
                      const _HistoryEmptyCard()
                    else
                      ...categorySections.map(
                        (section) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _CategorySectionCard(
                            model: section,
                            expanded: _expandedCategories.contains(
                              section.type,
                            ),
                            onToggle: () {
                              setState(() {
                                if (_expandedCategories.contains(
                                  section.type,
                                )) {
                                  _expandedCategories.remove(section.type);
                                } else {
                                  _expandedCategories.add(section.type);
                                }
                              });
                            },
                            onTapMeal: (mealId) {
                              final meal = _mealById(mealId);
                              if (meal != null) {
                                _showMealDetails(meal);
                              }
                            },
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            if (state.status == HomeStatus.uploading)
              Positioned.fill(
                child: AbsorbPointer(
                  key: const Key('photo-analysis-progress'),
                  child: ColoredBox(
                    color: const Color(0xB2F7F8FA),
                    child: Center(
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 260),
                        margin: const EdgeInsets.all(20),
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: const [
                            BoxShadow(color: Color(0x180F172A), blurRadius: 24),
                          ],
                        ),
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text(
                              'Analyzing your meal…',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'This can take a moment.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (isLoading && state.status != HomeStatus.uploading)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: LinearProgressIndicator(
                    key: Key('photo-background-progress'),
                    minHeight: 2,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildHeader({required int fireCount}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'Calories',
              style: TextStyle(fontSize: 38, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF1DC),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.local_fire_department_outlined,
                color: Color(0xFFE38A1F),
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                fireCount.toString(),
                style: const TextStyle(
                  color: Color(0xFFB47628),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDemoQuickStartCard(MeasurementUnits units) {
    final height = units.height.format(_demoSampleResult.heightCm);
    final weight = units.bodyWeight.format(_demoSampleResult.weightKg);
    return Container(
      key: const Key('demo-quick-start-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF3EC),
        border: Border.all(color: const Color(0xFFC8DFCE)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'SAMPLE PLAN',
            style: TextStyle(
              color: Color(0xFF2C6A48),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Explore without setting up a profile',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Example: woman, 30 · $height · $weight · lightly active. Maintenance goal.',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF52685B),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                key: const Key('demo-try-sample-meal'),
                onPressed: widget.photoAnalysisAvailable
                    ? _onSampleMealTap
                    : null,
                icon: const Icon(Icons.restaurant_outlined, size: 17),
                label: const Text('Try a sample meal'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF173E32),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                key: const Key('demo-personalize'),
                onPressed: widget.onPersonalizeDemo,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF245C41),
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Set my own plan'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDaysRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      child: Row(
        children: List.generate(days.length, (index) {
          final isSelected = index == selectedDay;
          return Padding(
            padding: EdgeInsets.only(right: index == days.length - 1 ? 0 : 10),
            child: GestureDetector(
              key: Key('day-chip-$index'),
              onTap: () => setState(() => selectedDay = index),
              child: Column(
                children: [
                  Text(
                    days[index].weekDay,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? const Color(0xFF2B66F6)
                          : const Color(0xFF6F7282),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF2B66F6)
                          : const Color(0xFFECEEF2),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      days[index].dayNum,
                      style: TextStyle(
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF34374A),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildCaloriesCard({
    required double consumed,
    required double target,
    required double remaining,
    required double over,
    required double progress,
  }) {
    final isOverTarget = over > 0;
    return Container(
      key: const Key('calorie-status-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: const [Color(0xFF2140A8), Color(0xFF482A99)],
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CalorieStatusValue(
                label: 'Consumed',
                value: consumed.toStringAsFixed(0),
                subtitle: 'kcal',
                alignEnd: false,
                color: Colors.white,
              ),
              const SizedBox(width: 20),
              _CalorieStatusValue(
                label: isOverTarget ? 'Over goal' : 'Remaining',
                value: isOverTarget
                    ? '+${over.toStringAsFixed(0)}'
                    : remaining.toStringAsFixed(0),
                subtitle: 'kcal',
                alignEnd: true,
                color: isOverTarget ? const Color(0xFFFF6B75) : Colors.white,
                valueFontSize: isOverTarget ? 36 : 42,
              ),
            ],
          ),
          const SizedBox(height: 18),
          _CalorieProgressBar(progress: progress, over: over, target: target),
        ],
      ),
    );
  }

  Widget _buildPhotoErrorCard(ApiError error, FoodWeightUnit foodUnit) {
    final diagnosticId = error.diagnosticId;
    return Container(
      key: const Key('photo-analysis-error-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7F5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFEC9C3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xFFDC3A31),
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'We couldn\'t analyze this photo',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                key: const Key('photo-error-close'),
                tooltip: 'Dismiss',
                onPressed: widget.controller.clearError,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 32, right: 6),
            child: Text(
              mapErrorCodeToMessage(error.code, foodWeightUnit: foodUnit),
              style: const TextStyle(
                color: Color(0xFF6B3A36),
                fontSize: 13,
                height: 1.3,
              ),
            ),
          ),
          if (diagnosticId != null) ...[
            const SizedBox(height: 7),
            Padding(
              padding: const EdgeInsets.only(left: 32),
              child: InkWell(
                key: const Key('copy-photo-diagnostic-id'),
                onTap: () =>
                    Clipboard.setData(ClipboardData(text: diagnosticId)),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.copy_outlined, size: 13),
                      const SizedBox(width: 5),
                      Text(
                        'Copy diagnostic ID',
                        style: TextStyle(
                          color: Colors.blue.shade800,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 32),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('photo-error-retry'),
                  onPressed: () async {
                    await widget.controller.retryLastAnalysis();
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    widget.controller.hasPendingScan
                        ? 'Check scan'
                        : 'Try again',
                  ),
                ),
                if (widget.controller.hasPendingScan)
                  TextButton(
                    key: const Key('photo-error-discard'),
                    onPressed: () async {
                      final discard = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Discard saved scan?'),
                          content: const Text(
                            'The unfinished scan will be removed from this device.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Keep'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('Discard'),
                            ),
                          ],
                        ),
                      );
                      if (discard == true) {
                        await widget.controller.discardPending();
                      }
                    },
                    child: const Text('Discard scan'),
                  ),
                OutlinedButton(
                  key: const Key('photo-error-add-manually'),
                  onPressed: () async {
                    widget.analytics.track(
                      AnalyticsEvent(
                        AnalyticsEvents.manualFallbackUsed,
                        properties: {'error_code': error.code},
                      ),
                    );
                    widget.controller.clearError();
                    await _showManualMealSheet();
                  },
                  child: const Text('Add manually'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMacros({
    required double protein,
    required double carbs,
    required double fat,
  }) {
    final targetProtein =
        widget.onboardingResult?.plan.proteinTargetG.toDouble() ?? 150;
    final targetCarbs =
        widget.onboardingResult?.plan.carbsTargetG.toDouble() ?? 200;
    final targetFat = widget.onboardingResult?.plan.fatTargetG.toDouble() ?? 60;

    return Row(
      children: [
        Expanded(
          child: _MacroCard(
            title: 'Protein',
            amount: '${protein.toStringAsFixed(0)}g',
            amountColor: const Color(0xFF2B66F6),
            goal: 'of ${targetProtein.toStringAsFixed(0)}g',
            left:
                '${max(0.0, targetProtein - protein).toStringAsFixed(0)}g left',
            value: (protein / targetProtein).clamp(0.0, 1.0),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MacroCard(
            title: 'Carbs',
            amount: '${carbs.toStringAsFixed(0)}g',
            amountColor: const Color(0xFFE5793A),
            goal: 'of ${targetCarbs.toStringAsFixed(0)}g',
            left: '${max(0.0, targetCarbs - carbs).toStringAsFixed(0)}g left',
            value: (carbs / targetCarbs).clamp(0.0, 1.0),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MacroCard(
            title: 'Fats',
            amount: '${fat.toStringAsFixed(0)}g',
            amountColor: const Color(0xFF25A55F),
            goal: 'of ${targetFat.toStringAsFixed(0)}g',
            left: '${max(0.0, targetFat - fat).toStringAsFixed(0)}g left',
            value: (fat / targetFat).clamp(0.0, 1.0),
          ),
        ),
      ],
    );
  }
}

enum _AddAction { camera, gallery, sample, manual }

const _sampleMeals = <({String name, String path})>[
  (name: 'Chicken, rice & broccoli', path: 'assets/demo_food/chicken_rice.jpg'),
  (name: 'Salmon & quinoa', path: 'assets/demo_food/salmon_quinoa.jpg'),
  (
    name: 'Spaghetti Bolognese',
    path: 'assets/demo_food/spaghetti_bolognese.jpg',
  ),
  (name: 'Burger & fries', path: 'assets/demo_food/burger_fries.jpg'),
  (name: 'Oatmeal & berries', path: 'assets/demo_food/oatmeal_berries.jpg'),
];

enum MealOrigin { ai, manual }

enum MealHistoryMode { timed, categoryOnly }

class _ClarificationOption {
  final DishCategory category;
  final String label;
  final List<String> hints;

  const _ClarificationOption({
    required this.category,
    required this.label,
    required this.hints,
  });
}

const List<_ClarificationOption> _clarificationOptions = [
  _ClarificationOption(
    category: DishCategory.soup,
    label: 'Soup',
    hints: ['chicken', 'meat', 'vegetables', 'beans', 'creamy'],
  ),
  _ClarificationOption(
    category: DishCategory.salad,
    label: 'Salad',
    hints: ['chicken', 'cheese', 'egg', 'dressing', 'avocado'],
  ),
  _ClarificationOption(
    category: DishCategory.bowl,
    label: 'Bowl / Rice dish',
    hints: [],
  ),
  _ClarificationOption(
    category: DishCategory.pasta,
    label: 'Pasta / Noodles',
    hints: ['meat', 'cream_sauce', 'tomato_sauce', 'seafood'],
  ),
  _ClarificationOption(
    category: DishCategory.mixedPlate,
    label: 'Mixed plate',
    hints: [],
  ),
];

String _clarificationHintLabel(String hint) {
  return switch (hint) {
    'meat' => 'Meat',
    'chicken' => 'Chicken',
    'vegetables' => 'Vegetables',
    'beans' => 'Beans',
    'creamy' => 'Creamy',
    'potato' => 'Potato',
    'cheese' => 'Cheese',
    'egg' => 'Egg',
    'avocado' => 'Avocado',
    'croutons' => 'Croutons',
    'dressing' => 'Dressing',
    'beef' => 'Beef',
    'tofu' => 'Tofu',
    'rice' => 'Rice',
    'sauce' => 'Sauce',
    'cream_sauce' => 'Cream sauce',
    'tomato_sauce' => 'Tomato sauce',
    'seafood' => 'Seafood',
    _ => hint,
  };
}

class _MealEntry {
  final String requestId;
  final MealOrigin origin;
  final String name;
  final DateTime day;
  final DateTime timestamp;
  final DateTime loggedAt;
  final MealHistoryMode historyMode;
  final DateTime? categoryPlacedAt;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double? portionG;
  final double confidence;
  final bool portionReviewed;
  final int revision;
  final double per100Kcal;
  final double per100ProteinG;
  final double per100CarbsG;
  final double per100FatG;
  final MealType? userSelectedType;
  final MealType autoDetectedType;
  final MealType finalType;
  final MealSessionTier autoDetectedTier;
  final MealSessionTier finalTier;
  final String sessionId;

  const _MealEntry({
    required this.requestId,
    required this.origin,
    required this.name,
    required this.day,
    required this.timestamp,
    required this.loggedAt,
    required this.historyMode,
    required this.categoryPlacedAt,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.portionG,
    required this.confidence,
    this.portionReviewed = false,
    this.revision = 0,
    required this.per100Kcal,
    required this.per100ProteinG,
    required this.per100CarbsG,
    required this.per100FatG,
    required this.userSelectedType,
    required this.autoDetectedType,
    required this.finalType,
    required this.autoDetectedTier,
    required this.finalTier,
    required this.sessionId,
  });

  /// Legacy storage calls this value `timestamp`; it is the known meal time.
  DateTime get consumedAt => timestamp;
  bool get isCategoryOnly => historyMode == MealHistoryMode.categoryOnly;
  String? get time =>
      isCategoryOnly ? null : _timeLabelFromDateTime(consumedAt);
  MealType get mealType => finalType;
  String get title => mealTypeLabel(finalType);
  IconData get icon => mealTypeIcon(finalType);

  _MealEntry copyWith({
    String? requestId,
    MealOrigin? origin,
    String? name,
    DateTime? day,
    DateTime? timestamp,
    DateTime? loggedAt,
    MealHistoryMode? historyMode,
    DateTime? categoryPlacedAt,
    bool clearCategoryPlacedAt = false,
    double? kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    double? portionG,
    bool clearPortionG = false,
    double? confidence,
    bool? portionReviewed,
    int? revision,
    double? per100Kcal,
    double? per100ProteinG,
    double? per100CarbsG,
    double? per100FatG,
    MealType? userSelectedType,
    bool clearUserSelectedType = false,
    MealType? autoDetectedType,
    MealType? finalType,
    MealSessionTier? autoDetectedTier,
    MealSessionTier? finalTier,
    String? sessionId,
  }) {
    return _MealEntry(
      requestId: requestId ?? this.requestId,
      origin: origin ?? this.origin,
      name: name ?? this.name,
      day: day ?? this.day,
      timestamp: timestamp ?? this.timestamp,
      loggedAt: loggedAt ?? this.loggedAt,
      historyMode: historyMode ?? this.historyMode,
      categoryPlacedAt: clearCategoryPlacedAt
          ? null
          : (categoryPlacedAt ?? this.categoryPlacedAt),
      kcal: kcal ?? this.kcal,
      proteinG: proteinG ?? this.proteinG,
      carbsG: carbsG ?? this.carbsG,
      fatG: fatG ?? this.fatG,
      portionG: clearPortionG ? null : (portionG ?? this.portionG),
      confidence: confidence ?? this.confidence,
      portionReviewed: portionReviewed ?? this.portionReviewed,
      revision: revision ?? this.revision,
      per100Kcal: per100Kcal ?? this.per100Kcal,
      per100ProteinG: per100ProteinG ?? this.per100ProteinG,
      per100CarbsG: per100CarbsG ?? this.per100CarbsG,
      per100FatG: per100FatG ?? this.per100FatG,
      userSelectedType: clearUserSelectedType
          ? null
          : (userSelectedType ?? this.userSelectedType),
      autoDetectedType: autoDetectedType ?? this.autoDetectedType,
      finalType: finalType ?? this.finalType,
      autoDetectedTier: autoDetectedTier ?? this.autoDetectedTier,
      finalTier: finalTier ?? this.finalTier,
      sessionId: sessionId ?? this.sessionId,
    );
  }

  Map<String, dynamic> toJson() => {
    'requestId': requestId,
    'origin': origin.name,
    'name': name,
    'day': day.toIso8601String(),
    'timestamp': timestamp.toIso8601String(),
    'consumedAt': consumedAt.toIso8601String(),
    'loggedAt': loggedAt.toIso8601String(),
    'historyMode': historyMode.name,
    'categoryPlacedAt': categoryPlacedAt?.toIso8601String(),
    'kcal': kcal,
    'proteinG': proteinG,
    'carbsG': carbsG,
    'fatG': fatG,
    'portionG': portionG,
    'confidence': confidence,
    'portionReviewed': portionReviewed,
    'revision': revision,
    'per100Kcal': per100Kcal,
    'per100ProteinG': per100ProteinG,
    'per100CarbsG': per100CarbsG,
    'per100FatG': per100FatG,
    'userSelectedType': userSelectedType?.name,
    'autoDetectedType': autoDetectedType.name,
    'finalType': finalType.name,
    'autoDetectedTier': autoDetectedTier.name,
    'finalTier': finalTier.name,
    'sessionId': sessionId,
  };

  static _MealEntry? fromJson(Map<String, dynamic> json) {
    final origin = _enumByNameMain(
      MealOrigin.values,
      json['origin'] as String?,
    );
    if (origin == null) return null;

    final legacyMealType = _enumByNameMain(
      MealType.values,
      json['mealType'] as String?,
    );
    final userSelectedType = _enumByNameMain(
      MealType.values,
      json['userSelectedType'] as String?,
    );
    final autoDetectedType =
        _enumByNameMain(MealType.values, json['autoDetectedType'] as String?) ??
        legacyMealType ??
        MealType.snack;
    final finalType =
        _enumByNameMain(MealType.values, json['finalType'] as String?) ??
        legacyMealType ??
        autoDetectedType;
    final autoDetectedTier =
        _enumByNameMain(
          MealSessionTier.values,
          json['autoDetectedTier'] as String?,
        ) ??
        MealSessionTier.extra;
    final finalTier =
        _enumByNameMain(MealSessionTier.values, json['finalTier'] as String?) ??
        autoDetectedTier;
    final day =
        DateTime.tryParse((json['day'] as String?) ?? '') ?? DateTime.now();
    final parsedTimestamp =
        DateTime.tryParse((json['consumedAt'] as String?) ?? '') ??
        DateTime.tryParse((json['timestamp'] as String?) ?? '');
    final legacyTime = (json['time'] as String?) ?? '';
    final timestamp =
        parsedTimestamp ?? _timestampFromDayAndTime(day, legacyTime);
    final loggedAt =
        DateTime.tryParse((json['loggedAt'] as String?) ?? '') ?? timestamp;
    final storedHistoryMode = _enumByNameMain(
      MealHistoryMode.values,
      json['historyMode'] as String?,
    );
    final inferredHistoryMode =
        userSelectedType != null &&
            userSelectedType != classifyMealTypeByTime(timestamp)
        ? MealHistoryMode.categoryOnly
        : MealHistoryMode.timed;
    final historyMode = storedHistoryMode ?? inferredHistoryMode;
    final categoryPlacedAt = DateTime.tryParse(
      (json['categoryPlacedAt'] as String?) ?? '',
    );

    return _MealEntry(
      requestId: (json['requestId'] as String?) ?? '',
      origin: origin,
      name: (json['name'] as String?) ?? '',
      day: _dateOnly(day),
      timestamp: timestamp,
      loggedAt: loggedAt,
      historyMode: historyMode,
      categoryPlacedAt: historyMode == MealHistoryMode.categoryOnly
          ? (categoryPlacedAt ?? loggedAt)
          : null,
      kcal: (json['kcal'] as num?)?.toDouble() ?? 0,
      proteinG: (json['proteinG'] as num?)?.toDouble() ?? 0,
      carbsG: (json['carbsG'] as num?)?.toDouble() ?? 0,
      fatG: (json['fatG'] as num?)?.toDouble() ?? 0,
      portionG: (json['portionG'] as num?)?.toDouble(),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      portionReviewed:
          json['portionReviewed'] as bool? ?? origin == MealOrigin.manual,
      revision: json['revision'] as int? ?? 0,
      per100Kcal: (json['per100Kcal'] as num?)?.toDouble() ?? 0,
      per100ProteinG: (json['per100ProteinG'] as num?)?.toDouble() ?? 0,
      per100CarbsG: (json['per100CarbsG'] as num?)?.toDouble() ?? 0,
      per100FatG: (json['per100FatG'] as num?)?.toDouble() ?? 0,
      userSelectedType: userSelectedType,
      autoDetectedType: autoDetectedType,
      finalType: finalType,
      autoDetectedTier: autoDetectedTier,
      finalTier: finalTier,
      sessionId: (json['sessionId'] as String?) ?? '',
    );
  }
}

Map<String, dynamic> _encodeOnboardingResult(OnboardingResult result) {
  return {
    'goalType': result.goalType.name,
    'sex': result.sex.name,
    'age': result.age,
    'heightCm': result.heightCm,
    'weightKg': result.weightKg,
    'activityLevel': result.activityLevel.name,
    'targetPace': result.targetPace.name,
    'macroProfile': result.macroProfile.name,
    'plan': {
      'calorieTarget': result.plan.calorieTarget,
      'proteinTargetG': result.plan.proteinTargetG,
      'fatTargetG': result.plan.fatTargetG,
      'carbsTargetG': result.plan.carbsTargetG,
    },
  };
}

@visibleForTesting
OnboardingResult? decodeOnboardingResultForTest(String? raw) =>
    _decodeOnboardingResult(raw);

OnboardingResult? _decodeOnboardingResult(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final json = jsonDecode(raw);
    if (json is! Map<String, dynamic>) return null;
    final goalType =
        _enumByNameMain(GoalType.values, json['goalType'] as String?) ??
        GoalType.maintain;
    final sex =
        _enumByNameMain(SexType.values, json['sex'] as String?) ?? SexType.male;
    final activityLevel =
        _enumByNameMain(
          ActivityLevel.values,
          json['activityLevel'] as String?,
        ) ??
        ActivityLevel.moderatelyActive;
    final fallbackPace = switch (goalType) {
      GoalType.loseWeight => TargetPace.balanced,
      GoalType.gainWeight => TargetPace.leanBulk,
      GoalType.maintain || GoalType.trackOnly => TargetPace.maintain,
    };
    final targetPace =
        _enumByNameMain(TargetPace.values, json['targetPace'] as String?) ??
        fallbackPace;
    final macroProfile =
        _enumByNameMain(MacroProfile.values, json['macroProfile'] as String?) ??
        MacroProfile.balanced;
    final age = (json['age'] as num?)?.toInt() ?? 30;
    final heightCm = (json['heightCm'] as num?)?.toDouble() ?? 170;
    final weightKg = (json['weightKg'] as num?)?.toDouble() ?? 70;
    final planJson = json['plan'] as Map<String, dynamic>?;
    final fallbackPlan = calculateNutritionPlan(
      goalType: goalType,
      sex: sex,
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
      activityLevel: activityLevel,
      pace: targetPace,
      macroProfile: macroProfile,
    );
    final plan = planJson == null
        ? fallbackPlan
        : NutritionPlan(
            calorieTarget:
                (planJson['calorieTarget'] as num?)?.toInt() ??
                fallbackPlan.calorieTarget,
            proteinTargetG:
                (planJson['proteinTargetG'] as num?)?.toInt() ??
                fallbackPlan.proteinTargetG,
            fatTargetG:
                (planJson['fatTargetG'] as num?)?.toInt() ??
                fallbackPlan.fatTargetG,
            carbsTargetG:
                (planJson['carbsTargetG'] as num?)?.toInt() ??
                fallbackPlan.carbsTargetG,
          );
    return OnboardingResult(
      goalType: goalType,
      sex: sex,
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
      activityLevel: activityLevel,
      targetPace: targetPace,
      macroProfile: macroProfile,
      plan: plan,
    );
  } catch (_) {
    return null;
  }
}

OnboardingDraft? _decodeOnboardingDraft(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final json = jsonDecode(raw);
    if (json is! Map<String, dynamic>) return null;
    return OnboardingDraft.fromJson(json);
  } catch (_) {
    return null;
  }
}

List<_MealEntry> _decodeMeals(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final json = jsonDecode(raw);
    if (json is! List) return const [];
    return json
        .whereType<Map<String, dynamic>>()
        .map(_MealEntry.fromJson)
        .whereType<_MealEntry>()
        .toList(growable: false);
  } catch (_) {
    return const [];
  }
}

T? _enumByNameMain<T extends Enum>(List<T> values, String? name) {
  if (name == null) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

class _DayItem {
  final String weekDay;
  final String dayNum;
  final DateTime date;

  const _DayItem({
    required this.weekDay,
    required this.dayNum,
    required this.date,
  });
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);
bool _isSameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _weekdayLabel(int weekday) {
  switch (weekday) {
    case DateTime.monday:
      return 'MON';
    case DateTime.tuesday:
      return 'TUE';
    case DateTime.wednesday:
      return 'WED';
    case DateTime.thursday:
      return 'THU';
    case DateTime.friday:
      return 'FRI';
    case DateTime.saturday:
      return 'SAT';
    default:
      return 'SUN';
  }
}

String _timeLabelFromDateTime(DateTime value) {
  return '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

DateTime _timestampFromDayAndTime(DateTime day, String timeLabel) {
  final parts = timeLabel.split(':');
  if (parts.length == 2) {
    final hours = int.tryParse(parts[0]);
    final minutes = int.tryParse(parts[1]);
    if (hours != null &&
        minutes != null &&
        hours >= 0 &&
        hours < 24 &&
        minutes >= 0 &&
        minutes < 60) {
      return DateTime(day.year, day.month, day.day, hours, minutes);
    }
  }
  return day;
}

class _CalculatedFieldBadge extends StatelessWidget {
  const _CalculatedFieldBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('calorie-calculated-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF0FF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.auto_awesome_rounded, size: 13, color: Color(0xFF356AE6)),
          SizedBox(width: 4),
          Text(
            'Calculated',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF2856C8),
            ),
          ),
        ],
      ),
    );
  }
}

class _CoachCard extends StatelessWidget {
  final CoachCardContent content;

  const _CoachCard({required this.content});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('coach-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D111827),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  content.accentColor.withValues(alpha: 0.18),
                  content.accentColor.withValues(alpha: 0.08),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: content.accentColor.withValues(alpha: 0.18),
              ),
            ),
            child: Icon(content.icon, color: content.accentColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              key: Key('coach-card-${content.state.name}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: content.accentColor.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Today\'s tip',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                          color: content.accentColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  content.primary,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  content.secondary,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CalorieStatusValue extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final bool alignEnd;
  final Color color;
  final double valueFontSize;

  const _CalorieStatusValue({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.alignEnd,
    required this.color,
    this.valueFontSize = 42,
  });

  @override
  Widget build(BuildContext context) {
    final alignment = alignEnd
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final label = Text(
      this.label,
      key: alignEnd ? const Key('calorie-status-label') : null,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.95),
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    );
    final metric = Column(
      crossAxisAlignment: alignment,
      children: [
        label,
        const SizedBox(height: 10),
        SizedBox(
          height: 48,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
            child: Text(
              value,
              key: alignEnd ? const Key('calorie-status-value') : null,
              style: TextStyle(
                color: color,
                fontSize: valueFontSize,
                height: 1.1,
                letterSpacing: -1,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          key: alignEnd ? const Key('calorie-status-subtitle') : null,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.85),
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
    return Expanded(child: metric);
  }
}

class _CalorieProgressBar extends StatelessWidget {
  final double progress;
  final double over;
  final double target;

  const _CalorieProgressBar({
    required this.progress,
    required this.over,
    required this.target,
  });

  @override
  Widget build(BuildContext context) {
    final isOverTarget = over > 0;
    // Once over the goal, the whole rail becomes a scaled comparison of
    // target versus consumed calories. It ends with the overflow segment,
    // so there is no ambiguous unfilled tail.
    final targetPosition = isOverTarget
        ? target <= 0
              ? 0.0
              : (target / (target + over)).clamp(0.0, 1.0)
        : 1.0;
    final filledPosition = isOverTarget
        ? targetPosition
        : progress.clamp(0.0, 1.0);
    final overflowPosition = isOverTarget ? 1.0 - targetPosition : 0.0;

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            return SizedBox(
              height: 10,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0x42FFFFFF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: constraints.maxWidth * filledPosition,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFA8DCFF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  if (isOverTarget)
                    Positioned(
                      key: const Key('calorie-overflow-segment'),
                      left: constraints.maxWidth * targetPosition,
                      top: 0,
                      bottom: 0,
                      width: constraints.maxWidth * overflowPosition,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF6B75),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  if (isOverTarget)
                    Positioned(
                      key: const Key('calorie-target-marker'),
                      left: (constraints.maxWidth * targetPosition - 2).clamp(
                        0.0,
                        constraints.maxWidth - 4,
                      ),
                      top: -4,
                      bottom: -4,
                      child: Container(
                        width: 4,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Daily goal: ${target.toStringAsFixed(0)} kcal',
                style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              target > 0
                  ? '${((isOverTarget ? (target + over) / target : progress) * 100).round()}% of goal'
                  : '--',
              style: const TextStyle(
                color: Color(0xE6FFFFFF),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MacroCard extends StatelessWidget {
  final String title;
  final String amount;
  final Color amountColor;
  final String goal;
  final String left;
  final double value;

  const _MacroCard({
    required this.title,
    required this.amount,
    required this.amountColor,
    required this.goal,
    required this.left,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE9EBF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 12, color: Color(0xFF7E8293)),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            height: 38,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amount,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: amountColor,
                ),
              ),
            ),
          ),
          Text(
            goal,
            style: const TextStyle(fontSize: 12, color: Color(0xFF7E8293)),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 6,
              child: LinearProgressIndicator(
                value: value,
                backgroundColor: const Color(0xFFD7D9DE),
                valueColor: const AlwaysStoppedAnimation<Color>(
                  Color(0xFF111322),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            left,
            style: const TextStyle(fontSize: 12, color: Color(0xFF7E8293)),
          ),
        ],
      ),
    );
  }
}

class _CategorySectionModel {
  final MealType type;
  final double goalKcal;
  final double consumedKcal;
  final List<MealSession> mainSessions;
  final List<MealSession> extraSessions;
  final List<MealSession> snackSessions;
  final List<_MealEntry> categoryOnlyMeals;

  const _CategorySectionModel({
    required this.type,
    required this.goalKcal,
    required this.consumedKcal,
    required this.mainSessions,
    required this.extraSessions,
    required this.snackSessions,
    required this.categoryOnlyMeals,
  });
}

class _LatestAddedMealCard extends StatelessWidget {
  final _MealEntry? meal;
  final FoodWeightUnit foodUnit;
  final VoidCallback? onTap;

  const _LatestAddedMealCard({
    required this.meal,
    required this.foodUnit,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final grams = meal?.portionG;
    final portionText = grams == null ? null : foodUnit.format(grams);
    final isEstimate = meal?.origin == MealOrigin.ai && !meal!.portionReviewed;
    final content = meal == null
        ? const Column(
            key: Key('latest-added-empty'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Latest Added',
                style: TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
              ),
              SizedBox(height: 4),
              Text(
                'No meals for this day yet',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 4),
              Text(
                'Add a meal to see it here.',
                style: TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
              ),
            ],
          )
        : Column(
            key: const Key('latest-added-filled'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Latest Added',
                style: TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 4),
              Text(
                meal!.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (portionText != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${isEstimate ? '≈ ' : ''}$portionText',
                  key: const Key('latest-added-portion'),
                  semanticsLabel:
                      '${isEstimate ? 'Estimated portion' : 'Portion'}, $portionText',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF4B5563),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                spacing: 10,
                overflowSpacing: 4,
                children: [
                  Wrap(
                    spacing: 10,
                    children: [
                      Text(
                        mealTypeLabel(meal!.finalType),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF4B5563),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!meal!.isCategoryOnly)
                        Text(
                          _timeLabelFromDateTime(meal!.consumedAt),
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    '${meal!.kcal.toStringAsFixed(0)} kcal',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF111827),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          );

    return InkWell(
      key: const Key('latest-added-card'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE5E7EB)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0D111827),
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: content,
      ),
    );
  }
}

class _HistoryEmptyCard extends StatelessWidget {
  const _HistoryEmptyCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('history-empty-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2A2F37), Color(0xFF1E2229)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF4B5563), width: 1.1),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: const Color(0xFF374151),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF6B7280)),
            ),
            child: const Icon(
              Icons.schedule_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nothing logged yet',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Your meals for this day will appear here after the first added dish.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CategorySectionCard extends StatelessWidget {
  final _CategorySectionModel model;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<String> onTapMeal;

  const _CategorySectionCard({
    required this.model,
    required this.expanded,
    required this.onToggle,
    required this.onTapMeal,
  });

  String _typeKey(MealType type) {
    switch (type) {
      case MealType.breakfast:
        return 'breakfast';
      case MealType.lunch:
        return 'lunch';
      case MealType.dinner:
        return 'dinner';
      case MealType.snack:
        return 'snacks';
    }
  }

  Widget _buildSessionList(List<MealSession> sessions) {
    return Column(
      children: List.generate(sessions.length, (index) {
        final session = sessions[index];
        return Container(
          padding: const EdgeInsets.only(top: 10, bottom: 10),
          decoration: BoxDecoration(
            border: index == 0
                ? null
                : const Border(top: BorderSide(color: Color(0xFF4B5563))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_timeLabelFromDateTime(session.startTime)}-${_timeLabelFromDateTime(session.endTime)} • ${session.totalKcal.toStringAsFixed(0)} kcal',
                style: const TextStyle(
                  color: Color(0xFFD1D5DB),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              ...session.entries.map(
                (entry) => InkWell(
                  key: Key('category-entry-${entry.id}'),
                  onTap: () => onTapMeal(entry.id),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 2,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _timeLabelFromDateTime(entry.timestamp),
                          style: const TextStyle(
                            color: Color(0xFF9CA3AF),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${entry.kcal.toStringAsFixed(0)} kcal',
                          style: const TextStyle(
                            color: Color(0xFFD1D5DB),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildCategoryOnlyList(List<_MealEntry> meals) {
    return Column(
      children: meals
          .map(
            (meal) => InkWell(
              key: Key('category-entry-${meal.requestId}'),
              onTap: () => onTapMeal(meal.requestId),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        meal.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${meal.kcal.toStringAsFixed(0)} kcal',
                      style: const TextStyle(
                        color: Color(0xFFD1D5DB),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keySuffix = _typeKey(model.type);
    return Container(
      key: Key('category-card-$keySuffix'),
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2A2F37), Color(0xFF1E2229)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF4B5563), width: 1.1),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFF374151),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF6B7280)),
                    ),
                    child: Icon(
                      mealTypeIcon(model.type),
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              model.type == MealType.snack
                                  ? 'Snacks'
                                  : mealTypeLabel(model.type),
                              style: const TextStyle(
                                fontSize: 31 / 1.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              expanded
                                  ? Icons.keyboard_arrow_down
                                  : Icons.arrow_forward,
                              color: const Color(0xFFD1D5DB),
                              size: 20,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${model.consumedKcal.toStringAsFixed(0)} / ${model.goalKcal.toStringAsFixed(0)} Cal',
                          key: Key('category-kcal-$keySuffix'),
                          style: const TextStyle(
                            fontSize: 17 / 1.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD1D5DB),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Container(
              key: Key('category-content-$keySuffix'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child:
                  (model.mainSessions.isEmpty &&
                      model.extraSessions.isEmpty &&
                      model.snackSessions.isEmpty &&
                      model.categoryOnlyMeals.isEmpty)
                  ? const Padding(
                      padding: EdgeInsets.only(top: 8, bottom: 4),
                      child: Text(
                        'No sessions yet',
                        style: TextStyle(color: Color(0xFF9CA3AF)),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (model.type == MealType.snack) ...[
                          _buildSessionList(model.snackSessions),
                          if (model.snackSessions.isNotEmpty &&
                              model.categoryOnlyMeals.isNotEmpty)
                            const SizedBox(height: 4),
                          if (model.categoryOnlyMeals.isNotEmpty)
                            _buildCategoryOnlyList(model.categoryOnlyMeals),
                        ] else ...[
                          if (model.mainSessions.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(top: 6, bottom: 4),
                              child: Text(
                                'Main meal',
                                key: Key('main-meal-section-title'),
                                style: TextStyle(
                                  color: Color(0xFFE5E7EB),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            _buildSessionList(model.mainSessions),
                          ],
                          if (model.extraSessions.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(top: 6, bottom: 4),
                              child: Text(
                                'Extras',
                                key: Key('extras-section-title'),
                                style: TextStyle(
                                  color: Color(0xFFE5E7EB),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            _buildSessionList(model.extraSessions),
                          ],
                          if ((model.mainSessions.isNotEmpty ||
                                  model.extraSessions.isNotEmpty) &&
                              model.categoryOnlyMeals.isNotEmpty)
                            const SizedBox(height: 4),
                          if (model.categoryOnlyMeals.isNotEmpty)
                            _buildCategoryOnlyList(model.categoryOnlyMeals),
                        ],
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? const Color(0xFF2B66F6) : const Color(0xFF8E92A3);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 70,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 1),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
