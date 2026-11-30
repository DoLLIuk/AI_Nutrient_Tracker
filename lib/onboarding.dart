import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'macro_grid.dart';
import 'measurement_units.dart';
import 'measurement_units_scope.dart';

export 'measurement_units.dart' show HeightUnit, WeightUnit;

enum GoalType { loseWeight, maintain, gainWeight, trackOnly }

enum SexType { male, female }

enum ActivityLevel {
  sedentary,
  lightlyActive,
  moderatelyActive,
  veryActive,
  athlete,
}

enum TargetPace { slow, balanced, fast, leanBulk, moderateBulk, maintain }

enum MacroProfile { balanced, highProtein, lowCarb }

enum _ProfileField { sex, age, height, weight }

class NutritionPlan {
  final int calorieTarget;
  final int proteinTargetG;
  final int fatTargetG;
  final int carbsTargetG;

  const NutritionPlan({
    required this.calorieTarget,
    required this.proteinTargetG,
    required this.fatTargetG,
    required this.carbsTargetG,
  });
}

class OnboardingResult {
  final GoalType goalType;
  final SexType sex;
  final int age;
  final double heightCm;
  final double weightKg;
  final ActivityLevel activityLevel;
  final TargetPace targetPace;
  final MacroProfile macroProfile;
  final NutritionPlan plan;

  const OnboardingResult({
    required this.goalType,
    required this.sex,
    required this.age,
    required this.heightCm,
    required this.weightKg,
    required this.activityLevel,
    required this.targetPace,
    required this.macroProfile,
    required this.plan,
  });
}

typedef OnboardingCompletion = ({
  OnboardingResult result,
  HeightUnit heightUnit,
  WeightUnit weightUnit,
});

class OnboardingFlow extends StatefulWidget {
  final Future<void> Function(OnboardingCompletion completion) onCompleted;
  final ValueChanged<OnboardingDraft>? onDraftChanged;
  final VoidCallback? onStarted;
  final VoidCallback? onExploreSample;
  final ValueChanged<int>? onStepViewed;
  final OnboardingDraft? initialDraft;
  final MeasurementUnits initialUnits;
  final bool popOnBackAtEntryStep;

  const OnboardingFlow({
    super.key,
    required this.onCompleted,
    this.onDraftChanged,
    this.onStarted,
    this.onExploreSample,
    this.onStepViewed,
    this.initialDraft,
    this.initialUnits = const MeasurementUnits(),
    this.popOnBackAtEntryStep = false,
  });

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  int _step = 0;
  late final int _entryStep;
  GoalType? _goalType;
  SexType? _sexType;
  ActivityLevel? _activityLevel;
  TargetPace? _targetPace;
  MacroProfile _macroProfile = MacroProfile.balanced;

  final TextEditingController _ageController = TextEditingController();
  final TextEditingController _heightController = TextEditingController();
  final TextEditingController _feetController = TextEditingController();
  final TextEditingController _inchesController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();

  late HeightUnit _heightUnit;
  late WeightUnit _weightUnit;
  // Retain the metric values behind generated or prefilled field text.
  double? _preciseHeightCm;
  double? _preciseWeightKg;
  final _profileErrorAnchor = GlobalKey();
  ({_ProfileField field, String message})? _profileError;
  bool _isCompleting = false;
  int? _lastReportedStep;

  @override
  void initState() {
    super.initState();
    _heightUnit = widget.initialUnits.height;
    _weightUnit = widget.initialUnits.bodyWeight;
    _restoreDraft(widget.initialDraft);
    _entryStep = _step;
    _notifyDraftChanged();
    _reportCurrentStepIfNeeded();
  }

  void _restoreDraft(OnboardingDraft? draft) {
    if (draft == null) return;
    _step = draft.step;
    _goalType = draft.goalType;
    _sexType = draft.sexType;
    _activityLevel = draft.activityLevel;
    _targetPace = _paceForGoal(_goalType, draft.targetPace);
    if (_step > 4 && _targetPace == null) _step = 4;
    _macroProfile = draft.macroProfile;
    _heightUnit = draft.heightUnit;
    _weightUnit = draft.weightUnit;
    _preciseHeightCm = draft.preciseHeightCm;
    _preciseWeightKg = draft.preciseWeightKg;
    _ageController.text = draft.ageText;
    _heightController.text = draft.heightText;
    _feetController.text = draft.feetText;
    _inchesController.text = draft.inchesText;
    _weightController.text = draft.weightText;
  }

  OnboardingDraft _buildDraft() {
    return OnboardingDraft(
      step: _step,
      goalType: _goalType,
      sexType: _sexType,
      activityLevel: _activityLevel,
      targetPace: _targetPace,
      macroProfile: _macroProfile,
      heightUnit: _heightUnit,
      weightUnit: _weightUnit,
      ageText: _ageController.text,
      heightText: _heightController.text,
      feetText: _feetController.text,
      inchesText: _inchesController.text,
      weightText: _weightController.text,
      preciseHeightCm: _preciseHeightCm,
      preciseWeightKg: _preciseWeightKg,
    );
  }

  void _notifyDraftChanged() {
    widget.onDraftChanged?.call(_buildDraft());
  }

  void _setStateAndNotify(VoidCallback fn) {
    setState(fn);
    _notifyDraftChanged();
  }

  void _reportCurrentStepIfNeeded() {
    if (_lastReportedStep == _step) return;
    _lastReportedStep = _step;
    widget.onStepViewed?.call(_step);
  }

  void _startOnboarding() {
    widget.onStarted?.call();
    _nextStep();
  }

  void _continueWithSampleProfile() {
    _setStateAndNotify(() {
      _sexType = SexType.female;
      _ageController.text = '30';
      _writeHeight(165);
      _writeWeight(65);
      _profileError = null;
    });
    if (_validateBasicProfile()) _nextStep();
  }

  @override
  void dispose() {
    _ageController.dispose();
    _heightController.dispose();
    _feetController.dispose();
    _inchesController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  void _nextStep() {
    if (_step < 6) {
      FocusScope.of(context).unfocus();
      _setStateAndNotify(() => _step += 1);
      _reportCurrentStepIfNeeded();
    }
  }

  void _previousStep() {
    if (_step > 0) {
      _setStateAndNotify(() => _step -= 1);
      _reportCurrentStepIfNeeded();
    }
  }

  Future<void> _completeOnboarding() async {
    if (_isCompleting) return;
    setState(() => _isCompleting = true);
    try {
      await widget.onCompleted((
        result: _buildResult(),
        heightUnit: _heightUnit,
        weightUnit: _weightUnit,
      ));
    } finally {
      if (mounted) {
        setState(() => _isCompleting = false);
      }
    }
  }

  int? _toInt(String raw) => int.tryParse(raw.trim());

  double? _heightInCm() {
    if (_preciseHeightCm case final height?) return height;
    if (_heightUnit == HeightUnit.cm) {
      return parseMeasurement(_heightController.text);
    }
    final feet = parseMeasurement(_feetController.text);
    final inches = parseMeasurement(_inchesController.text);
    if (feet == null || inches == null) return null;
    final height = HeightUnit.toCentimeters(feet, inches);
    return height.isFinite ? height : null;
  }

  double? _weightInKg() {
    if (_preciseWeightKg case final weight?) return weight;
    final value = parseMeasurement(_weightController.text);
    if (value == null) return null;
    return _weightUnit.toKilograms(value);
  }

  void _writeHeight(double? heightCm) {
    _preciseHeightCm = heightCm;
    if (_heightUnit == HeightUnit.cm) {
      _heightController.text = heightCm == null
          ? ''
          : formatMeasurement(heightCm, 1);
      return;
    }
    final height = heightCm == null
        ? null
        : HeightUnit.feetAndInches(heightCm, decimalPlaces: 1);
    _feetController.text = height?.feet.toString() ?? '';
    _inchesController.text = height == null
        ? ''
        : formatMeasurement(height.inches, 1);
  }

  void _writeWeight(double? weightKg) {
    _preciseWeightKg = weightKg;
    _weightController.text = weightKg == null
        ? ''
        : formatMeasurement(_weightUnit.fromKilograms(weightKg), 1);
  }

  void _selectHeightUnit(HeightUnit unit) {
    if (unit == _heightUnit) return;
    final height = _heightInCm();
    _setStateAndNotify(() {
      _heightUnit = unit;
      _writeHeight(height);
      _clearProfileError(_ProfileField.height);
    });
  }

  void _selectWeightUnit(WeightUnit unit) {
    if (unit == _weightUnit) return;
    final weight = _weightInKg();
    _setStateAndNotify(() {
      _weightUnit = unit;
      _writeWeight(weight);
      _clearProfileError(_ProfileField.weight);
    });
  }

  _ProfileData? _buildProfileData() {
    final age = _toInt(_ageController.text);
    final heightCm = _heightInCm();
    final weightKg = _weightInKg();
    if (_sexType == null ||
        age == null ||
        heightCm == null ||
        weightKg == null) {
      return null;
    }
    return _ProfileData(
      sex: _sexType!,
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
    );
  }

  TargetPace? _paceForGoal(GoalType? goal, TargetPace? pace) =>
      switch ((goal, pace)) {
        (GoalType.maintain || GoalType.trackOnly, _) => TargetPace.maintain,
        (
          GoalType.loseWeight,
          TargetPace.slow || TargetPace.balanced || TargetPace.fast,
        ) =>
          pace,
        (GoalType.gainWeight, TargetPace.leanBulk || TargetPace.moderateBulk) =>
          pace,
        _ => null,
      };

  void _clearProfileError(_ProfileField field) {
    if (_profileError?.field == field) _profileError = null;
  }

  bool _showProfileError(_ProfileField field, String message) {
    setState(() => _profileError = (field: field, message: message));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _profileErrorAnchor.currentContext;
      if (mounted && _step == 2 && anchor != null) {
        Scrollable.ensureVisible(
          anchor,
          alignment: 0.7,
          duration: const Duration(milliseconds: 180),
        );
      }
    });
    return false;
  }

  Widget? _errorFor(_ProfileField field) {
    final error = _profileError;
    if (error == null || error.field != field) return null;
    return Semantics(
      key: _profileErrorAnchor,
      liveRegion: true,
      child: Text(
        error.message,
        style: const TextStyle(color: AppColors.error, fontSize: 13),
      ),
    );
  }

  bool _validateBasicProfile() {
    if (_sexType == null) {
      return _showProfileError(_ProfileField.sex, 'Select an option.');
    }
    final age = _toInt(_ageController.text);
    if (age == null || age < 13 || age > 100) {
      return _showProfileError(
        _ProfileField.age,
        'Age must be between 13 and 100.',
      );
    }
    final height = _heightInCm();
    if (height == null || height < 70 || height > 220) {
      return _showProfileError(
        _ProfileField.height,
        _heightUnit == HeightUnit.cm
            ? 'Height must be between 70 and 220 cm.'
            : 'Height must be between ${_heightUnit.format(70, decimalPlaces: 1)} '
                  'and ${_heightUnit.format(220, decimalPlaces: 1)}.',
      );
    }
    final weight = _weightInKg();
    if (weight == null || weight < 30 || weight > 250) {
      final min = (_weightUnit.fromKilograms(30) * 100).ceil() / 100;
      final max = (_weightUnit.fromKilograms(250) * 100).floor() / 100;
      return _showProfileError(
        _ProfileField.weight,
        'Weight must be between ${formatMeasurement(min, 2)} and '
        '${formatMeasurement(max, 2)} ${_weightUnit.name}.',
      );
    }
    _profileError = null;
    return true;
  }

  OnboardingResult _buildResult() {
    final profile = _buildProfileData()!;
    final plan = calculateNutritionPlan(
      goalType: _goalType!,
      sex: profile.sex,
      age: profile.age,
      heightCm: profile.heightCm,
      weightKg: profile.weightKg,
      activityLevel: _activityLevel!,
      pace: _targetPace!,
      macroProfile: _macroProfile,
    );
    return OnboardingResult(
      goalType: _goalType!,
      sex: profile.sex,
      age: profile.age,
      heightCm: profile.heightCm,
      weightKg: profile.weightKg,
      activityLevel: _activityLevel!,
      targetPace: _targetPace!,
      macroProfile: _macroProfile,
      plan: plan,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _step == 0
          ? null
          : AppBar(
              backgroundColor: AppColors.background,
              elevation: 0,
              scrolledUnderElevation: 0,
              automaticallyImplyLeading: false,
              leading: IconButton(
                key: const Key('onboarding-back'),
                tooltip: 'Back',
                onPressed: () {
                  if (widget.popOnBackAtEntryStep && _step == _entryStep) {
                    Navigator.of(context).maybePop();
                    return;
                  }
                  _previousStep();
                },
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: AppColors.text,
                ),
              ),
              actions: [
                if (widget.onExploreSample != null)
                  TextButton(
                    key: const Key('onboarding-explore-sample'),
                    onPressed: widget.onExploreSample,
                    child: const Text('Try sample plan'),
                  ),
              ],
            ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: switch (_step) {
          0 => _WelcomeScreen(
            onContinue: _startOnboarding,
            onExploreSample: widget.onExploreSample,
          ),
          1 => _StepScaffold(
            key: const ValueKey('goal-step'),
            step: 1,
            title: "What's your goal?",
            subtitle: 'Choose what you want to achieve',
            canContinue: _goalType != null,
            onContinue: _nextStep,
            child: _GoalStep(
              selected: _goalType,
              onSelected: (goal) => _setStateAndNotify(() {
                _goalType = goal;
                _targetPace = _paceForGoal(goal, _targetPace);
              }),
            ),
          ),
          2 => _StepScaffold(
            key: const ValueKey('profile-step'),
            step: 2,
            title: 'Basic profile',
            subtitle: 'We use these details to estimate your daily targets.',
            canContinue: true,
            onContinue: () {
              if (_validateBasicProfile()) _nextStep();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (kIsWeb) ...[
                  _SampleProfileCard(
                    heightUnit: _heightUnit,
                    weightUnit: _weightUnit,
                    onContinue: _continueWithSampleProfile,
                  ),
                  const SizedBox(height: 22),
                ],
                _BasicProfileStep(
                  sexType: _sexType,
                  ageController: _ageController,
                  heightController: _heightController,
                  feetController: _feetController,
                  inchesController: _inchesController,
                  weightController: _weightController,
                  heightUnit: _heightUnit,
                  weightUnit: _weightUnit,
                  sexError: _errorFor(_ProfileField.sex),
                  ageError: _errorFor(_ProfileField.age),
                  heightError: _errorFor(_ProfileField.height),
                  weightError: _errorFor(_ProfileField.weight),
                  onSexChanged: (v) => _setStateAndNotify(() {
                    _sexType = v;
                    _clearProfileError(_ProfileField.sex);
                  }),
                  onAgeChanged: (_) => _setStateAndNotify(
                    () => _clearProfileError(_ProfileField.age),
                  ),
                  onHeightChanged: (_) => _setStateAndNotify(() {
                    _preciseHeightCm = null;
                    _clearProfileError(_ProfileField.height);
                  }),
                  onWeightChanged: (_) => _setStateAndNotify(() {
                    _preciseWeightKg = null;
                    _clearProfileError(_ProfileField.weight);
                  }),
                  onHeightUnitChanged: _selectHeightUnit,
                  onWeightUnitChanged: _selectWeightUnit,
                ),
              ],
            ),
          ),
          3 => _StepScaffold(
            key: const ValueKey('activity-step'),
            step: 3,
            title: 'Activity level',
            subtitle: 'How active are you on a typical day?',
            canContinue: _activityLevel != null,
            onContinue: _nextStep,
            child: _ActivityStep(
              selected: _activityLevel,
              onSelected: (v) => _setStateAndNotify(() => _activityLevel = v),
            ),
          ),
          4 => _StepScaffold(
            key: const ValueKey('pace-step'),
            step: 4,
            title: 'Choose your pace',
            subtitle: _goalType == GoalType.gainWeight
                ? 'How fast do you want to gain weight?'
                : 'How fast do you want to reach your goal?',
            canContinue: _targetPace != null,
            onContinue: _nextStep,
            child: _PaceStep(
              goalType: _goalType,
              selected: _targetPace,
              onSelected: (v) => _setStateAndNotify(() => _targetPace = v),
            ),
          ),
          5 => _StepScaffold(
            key: const ValueKey('macro-step'),
            step: 5,
            title: 'Macro preference',
            subtitle: 'How do you want to split your macros?',
            canContinue: true,
            onContinue: _nextStep,
            child: _MacroStep(
              goalType: _goalType ?? GoalType.maintain,
              weightUnit: _weightUnit,
              selected: _macroProfile,
              onSelected: (v) => _setStateAndNotify(() => _macroProfile = v),
              onSkip: _nextStep,
            ),
          ),
          _ => _StepScaffold(
            key: const ValueKey('result-step'),
            step: 6,
            title: 'Your plan is ready',
            subtitle: 'Based on your goal and activity level',
            primaryLabel: 'Start tracking',
            canContinue: !_isCompleting,
            onContinue: _completeOnboarding,
            secondaryAction: _OnboardingButton(
              label: 'Edit macro preference',
              secondary: true,
              onPressed: _isCompleting ? null : _previousStep,
            ),
            child: _PlanSummary(result: _buildResult()),
          ),
        },
      ),
    );
  }
}

class _StepScaffold extends StatelessWidget {
  final int step;
  final String title;
  final String subtitle;
  final Widget child;
  final bool canContinue;
  final VoidCallback onContinue;
  final String primaryLabel;
  final Widget? secondaryAction;

  const _StepScaffold({
    super.key,
    required this.step,
    required this.title,
    required this.subtitle,
    required this.child,
    required this.canContinue,
    required this.onContinue,
    this.primaryLabel = 'Continue',
    this.secondaryAction,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Step $step of 6',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.mutedText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: step / 6,
                        minHeight: 5,
                        borderRadius: BorderRadius.circular(999),
                        backgroundColor: AppColors.divider,
                        color: AppColors.primary,
                      ),
                      const SizedBox(height: 22),
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 30,
                          height: 1.12,
                          color: AppColors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.mutedText,
                        ),
                      ),
                      const SizedBox(height: 18),
                      child,
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: const BoxDecoration(
                  color: AppColors.background,
                  border: Border(top: BorderSide(color: AppColors.divider)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _OnboardingButton(
                      label: primaryLabel,
                      onPressed: canContinue ? onContinue : null,
                    ),
                    if (secondaryAction != null) ...[
                      const SizedBox(height: 8),
                      secondaryAction!,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool secondary;

  const _OnboardingButton({
    required this.label,
    required this.onPressed,
    this.secondary = false,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    if (secondary) {
      return OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.text,
          backgroundColor: AppColors.surface,
          side: const BorderSide(color: AppColors.outline),
          shape: shape,
          minimumSize: const Size.fromHeight(48),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        child: Text(label, textAlign: TextAlign.center),
      );
    }
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.surface,
        disabledBackgroundColor: AppColors.divider,
        disabledForegroundColor: AppColors.mutedText,
        shape: shape,
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

class _WelcomeScreen extends StatelessWidget {
  final VoidCallback onContinue;
  final VoidCallback? onExploreSample;

  const _WelcomeScreen({required this.onContinue, this.onExploreSample});

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: AppColors.background,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: ColoredBox(
        color: AppColors.calories,
        child: SafeArea(
          bottom: false,
          child: ColoredBox(
            color: AppColors.background,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 650;
                final imageHeight =
                    (constraints.maxHeight * (compact ? 0.35 : 0.42)).clamp(
                      110.0,
                      344.0,
                    );
                return Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ColoredBox(
                              color: AppColors.calories,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  22,
                                  compact ? 18 : 38,
                                  22,
                                  compact ? 2 : 13,
                                ),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 420,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Text(
                                          'Track calories from food photos',
                                          style: TextStyle(
                                            fontSize: compact ? 28 : 34,
                                            height: 1.1,
                                            letterSpacing: -0.9,
                                            color: AppColors.surface,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        SizedBox(height: compact ? 16 : 32),
                                        _WelcomePhoto(height: imageHeight),
                                        Transform.translate(
                                          offset: const Offset(0, -15),
                                          child: const Center(
                                            child: _CalorieEstimate(),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                28,
                                24,
                                28,
                                12,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 350,
                                  ),
                                  child: const Text(
                                    'Log meals, track calories and macros, and stay on plan.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 16,
                                      height: 1.4,
                                      color: AppColors.mutedText,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _OnboardingButton(
                                label: 'Get started',
                                onPressed: onContinue,
                              ),
                              if (onExploreSample != null) ...[
                                const SizedBox(height: 4),
                                TextButton(
                                  key: const Key('onboarding-explore-sample'),
                                  onPressed: onExploreSample,
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.primary,
                                    textStyle: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  child: const Text(
                                    'Explore the sample plan',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CalorieEstimate extends StatelessWidget {
  const _CalorieEstimate();

  @override
  Widget build(BuildContext context) {
    // Rounded estimate for the salmon photo used above.
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F2EB),
        borderRadius: BorderRadius.circular(24),
      ),
      child: const Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 5,
        children: [
          Text(
            'Calorie estimate',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.mutedText,
              fontWeight: FontWeight.w600,
            ),
          ),
          ExcludeSemantics(
            child: Text('·', style: TextStyle(color: AppColors.mutedText)),
          ),
          Text(
            '709 kcal',
            style: TextStyle(
              fontSize: 18,
              color: AppColors.text,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomePhoto extends StatelessWidget {
  final double height;

  const _WelcomePhoto({required this.height});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/demo_food/salmon_quinoa.jpg', fit: BoxFit.cover),
          const Positioned.fill(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: CustomPaint(painter: _FocusCornersPainter()),
            ),
          ),
        ],
      ),
    );
  }
}

class _FocusCornersPainter extends CustomPainter {
  const _FocusCornersPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const length = 20.0;
    const radius = 6.0;
    final path = Path()
      ..moveTo(0, length)
      ..lineTo(0, radius)
      ..quadraticBezierTo(0, 0, radius, 0)
      ..lineTo(length, 0)
      ..moveTo(size.width - length, 0)
      ..lineTo(size.width - radius, 0)
      ..quadraticBezierTo(size.width, 0, size.width, radius)
      ..lineTo(size.width, length)
      ..moveTo(size.width, size.height - length)
      ..lineTo(size.width, size.height - radius)
      ..quadraticBezierTo(
        size.width,
        size.height,
        size.width - radius,
        size.height,
      )
      ..lineTo(size.width - length, size.height)
      ..moveTo(length, size.height)
      ..lineTo(radius, size.height)
      ..quadraticBezierTo(0, size.height, 0, size.height - radius)
      ..lineTo(0, size.height - length);
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.text.withValues(alpha: 0.85)
        ..strokeWidth = 5.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GoalStep extends StatelessWidget {
  final GoalType? selected;
  final ValueChanged<GoalType> onSelected;

  const _GoalStep({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _ChoiceCard(
          title: 'Lose fat',
          subtitle: 'Burn calories and lose weight',
          selected: selected == GoalType.loseWeight,
          icon: Icons.trending_down_rounded,
          onTap: () => onSelected(GoalType.loseWeight),
        ),
        _ChoiceCard(
          title: 'Maintain',
          subtitle: 'Stay at current weight',
          selected: selected == GoalType.maintain,
          icon: Icons.graphic_eq_rounded,
          onTap: () => onSelected(GoalType.maintain),
        ),
        _ChoiceCard(
          title: 'Gain muscle',
          subtitle: 'Build strength and mass',
          selected: selected == GoalType.gainWeight,
          icon: Icons.trending_up_rounded,
          onTap: () => onSelected(GoalType.gainWeight),
        ),
        _ChoiceCard(
          title: 'Just track',
          subtitle: 'Monitor nutrition habits',
          selected: selected == GoalType.trackOnly,
          icon: Icons.my_location_rounded,
          onTap: () => onSelected(GoalType.trackOnly),
        ),
      ],
    );
  }
}

class _SampleProfileCard extends StatelessWidget {
  final HeightUnit heightUnit;
  final WeightUnit weightUnit;
  final VoidCallback onContinue;

  const _SampleProfileCard({
    required this.heightUnit,
    required this.weightUnit,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryContainer,
        border: Border.all(color: AppColors.divider),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Just exploring?',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            'Sample details: female · 30 years · ${heightUnit.format(165)} · '
            '${weightUnit.format(65)}',
            style: const TextStyle(fontSize: 13, color: AppColors.mutedText),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const Key('use-sample-profile'),
              onPressed: onContinue,
              child: const Text('Continue with sample profile'),
            ),
          ),
        ],
      ),
    );
  }
}

class _BasicProfileStep extends StatelessWidget {
  final SexType? sexType;
  final HeightUnit heightUnit;
  final WeightUnit weightUnit;
  final TextEditingController ageController;
  final TextEditingController heightController;
  final TextEditingController feetController;
  final TextEditingController inchesController;
  final TextEditingController weightController;
  final Widget? sexError;
  final Widget? ageError;
  final Widget? heightError;
  final Widget? weightError;
  final ValueChanged<SexType> onSexChanged;
  final ValueChanged<String> onAgeChanged;
  final ValueChanged<String> onHeightChanged;
  final ValueChanged<String> onWeightChanged;
  final ValueChanged<HeightUnit> onHeightUnitChanged;
  final ValueChanged<WeightUnit> onWeightUnitChanged;

  const _BasicProfileStep({
    required this.sexType,
    required this.heightUnit,
    required this.weightUnit,
    required this.ageController,
    required this.heightController,
    required this.feetController,
    required this.inchesController,
    required this.weightController,
    this.sexError,
    this.ageError,
    this.heightError,
    this.weightError,
    required this.onSexChanged,
    required this.onAgeChanged,
    required this.onHeightChanged,
    required this.onWeightChanged,
    required this.onHeightUnitChanged,
    required this.onWeightUnitChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Sex',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _ChipButton(
                label: 'Male',
                selected: sexType == SexType.male,
                onTap: () => onSexChanged(SexType.male),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ChipButton(
                label: 'Female',
                selected: sexType == SexType.female,
                onTap: () => onSexChanged(SexType.female),
              ),
            ),
          ],
        ),
        if (sexError != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: sexError!),
        const SizedBox(height: 18),
        _LabeledInput(
          controller: ageController,
          label: 'Age',
          hint: 'e.g. 24',
          onChanged: onAgeChanged,
          error: ageError,
        ),
        const SizedBox(height: 14),
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            const Text(
              'Height',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            MeasurementUnitSelector<HeightUnit>(
              key: const Key('onboarding-height-unit'),
              values: HeightUnit.values,
              selected: heightUnit,
              label: (unit) => unit.label,
              onChanged: onHeightUnitChanged,
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (heightUnit == HeightUnit.cm)
          _LabeledInput(
            controller: heightController,
            label: 'Height, cm',
            hint: 'e.g. 178',
            error: heightError,
            onChanged: onHeightChanged,
          )
        else
          Row(
            children: [
              Expanded(
                child: _LabeledInput(
                  controller: feetController,
                  label: 'Feet',
                  hint: 'e.g. 5',
                  onChanged: onHeightChanged,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _LabeledInput(
                  controller: inchesController,
                  label: 'Inches',
                  hint: 'e.g. 10',
                  onChanged: onHeightChanged,
                ),
              ),
            ],
          ),
        if (heightUnit != HeightUnit.cm && heightError != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: heightError!),
        const SizedBox(height: 14),
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            const Text(
              'Weight',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            MeasurementUnitSelector<WeightUnit>(
              key: const Key('onboarding-weight-unit'),
              values: WeightUnit.values,
              selected: weightUnit,
              label: (unit) => unit.name,
              onChanged: onWeightUnitChanged,
            ),
          ],
        ),
        const SizedBox(height: 10),
        _LabeledInput(
          controller: weightController,
          label: 'Weight, ${weightUnit.name}',
          hint: weightUnit == WeightUnit.kg ? 'e.g. 82' : 'e.g. 181',
          onChanged: onWeightChanged,
          error: weightError,
        ),
      ],
    );
  }
}

class _ActivityStep extends StatelessWidget {
  final ActivityLevel? selected;
  final ValueChanged<ActivityLevel> onSelected;

  const _ActivityStep({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _ChoiceCard(
          title: 'Sedentary',
          subtitle: 'Mostly sitting, little exercise',
          selected: selected == ActivityLevel.sedentary,
          icon: Icons.chair_outlined,
          onTap: () => onSelected(ActivityLevel.sedentary),
        ),
        _ChoiceCard(
          title: 'Lightly active',
          subtitle: 'Light workouts 1-2 times/week',
          selected: selected == ActivityLevel.lightlyActive,
          icon: Icons.person_outline_rounded,
          onTap: () => onSelected(ActivityLevel.lightlyActive),
        ),
        _ChoiceCard(
          title: 'Moderately active',
          subtitle: 'Moderate activity (3-5 workouts/week)',
          selected: selected == ActivityLevel.moderatelyActive,
          icon: Icons.fitness_center_rounded,
          onTap: () => onSelected(ActivityLevel.moderatelyActive),
        ),
        _ChoiceCard(
          title: 'Very active',
          subtitle: 'High activity (6-7 workouts/week)',
          selected: selected == ActivityLevel.veryActive,
          icon: Icons.local_fire_department_outlined,
          onTap: () => onSelected(ActivityLevel.veryActive),
        ),
      ],
    );
  }
}

class _PaceStep extends StatelessWidget {
  final GoalType? goalType;
  final TargetPace? selected;
  final ValueChanged<TargetPace> onSelected;

  const _PaceStep({
    required this.goalType,
    required this.selected,
    required this.onSelected,
  });

  String _dailyAdjustment(TargetPace pace) {
    final amount = _calorieAdjustment(goalType ?? GoalType.loseWeight, pace);
    return '${amount > 0 ? '+' : ''}$amount kcal/day';
  }

  @override
  Widget build(BuildContext context) {
    if (goalType == GoalType.maintain || goalType == GoalType.trackOnly) {
      return _ChoiceCard(
        title: 'Maintain calories',
        subtitle: 'No deficit or surplus',
        selected: selected == TargetPace.maintain,
        icon: Icons.horizontal_rule_rounded,
        onTap: () => onSelected(TargetPace.maintain),
        badge: 'Recommended',
      );
    }

    if (goalType == GoalType.gainWeight) {
      return Column(
        children: [
          _ChoiceCard(
            title: 'Lean bulk',
            subtitle: 'Controlled gain',
            selected: selected == TargetPace.leanBulk,
            icon: Icons.trending_up_rounded,
            onTap: () => onSelected(TargetPace.leanBulk),
            footnote: _dailyAdjustment(TargetPace.leanBulk),
          ),
          _ChoiceCard(
            title: 'Moderate bulk',
            subtitle: 'Faster gain',
            selected: selected == TargetPace.moderateBulk,
            icon: Icons.flash_on_rounded,
            onTap: () => onSelected(TargetPace.moderateBulk),
            footnote: _dailyAdjustment(TargetPace.moderateBulk),
          ),
        ],
      );
    }

    return Column(
      children: [
        _ChoiceCard(
          title: 'Slow',
          subtitle: 'Easier to sustain',
          selected: selected == TargetPace.slow,
          icon: Icons.adjust_rounded,
          onTap: () => onSelected(TargetPace.slow),
          footnote: _dailyAdjustment(TargetPace.slow),
        ),
        _ChoiceCard(
          title: 'Balanced',
          subtitle: 'Steady progress',
          selected: selected == TargetPace.balanced,
          icon: Icons.trending_up_rounded,
          onTap: () => onSelected(TargetPace.balanced),
          badge: 'Recommended',
          footnote: _dailyAdjustment(TargetPace.balanced),
        ),
        _ChoiceCard(
          title: 'Faster',
          subtitle: 'More aggressive',
          selected: selected == TargetPace.fast,
          icon: Icons.bolt_rounded,
          onTap: () => onSelected(TargetPace.fast),
          footnote: _dailyAdjustment(TargetPace.fast),
        ),
      ],
    );
  }
}

class _MacroStep extends StatelessWidget {
  final GoalType goalType;
  final WeightUnit weightUnit;
  final MacroProfile selected;
  final ValueChanged<MacroProfile> onSelected;
  final VoidCallback onSkip;

  const _MacroStep({
    required this.goalType,
    required this.weightUnit,
    required this.selected,
    required this.onSelected,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final balanced = _macroRates(goalType, MacroProfile.balanced);
    final highProtein = _macroRates(goalType, MacroProfile.highProtein);
    return Column(
      children: [
        _ChoiceCard(
          title: 'Balanced',
          subtitle: 'Balanced macro targets',
          selected: selected == MacroProfile.balanced,
          icon: Icons.balance_rounded,
          onTap: () => onSelected(MacroProfile.balanced),
          badge: 'Recommended',
          footnote:
              'Protein ${weightUnit.formatNutrientRate(balanced.protein)}, '
              'Fat ${weightUnit.formatNutrientRate(balanced.fat)}',
        ),
        _ChoiceCard(
          title: 'High protein',
          subtitle: 'Higher protein target',
          selected: selected == MacroProfile.highProtein,
          icon: Icons.set_meal_outlined,
          onTap: () => onSelected(MacroProfile.highProtein),
          footnote:
              'Protein ${weightUnit.formatNutrientRate(highProtein.protein)}',
        ),
        _ChoiceCard(
          title: 'Low carb',
          subtitle: 'Lower carbs, higher fats',
          selected: selected == MacroProfile.lowCarb,
          icon: Icons.grain_outlined,
          onTap: () => onSelected(MacroProfile.lowCarb),
          footnote: 'Fat priority with carbs from remaining calories',
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: onSkip, child: const Text("I'll edit later")),
      ],
    );
  }
}

class _PlanSummary extends StatelessWidget {
  final OnboardingResult result;

  const _PlanSummary({required this.result});

  @override
  Widget build(BuildContext context) {
    final plan = result.plan;
    final goal = switch (result.goalType) {
      GoalType.loseWeight => 'Lose fat',
      GoalType.maintain => 'Maintain weight',
      GoalType.gainWeight => 'Gain muscle',
      GoalType.trackOnly => 'Track nutrition',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.calories,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Daily calories',
                    style: TextStyle(
                      color: AppColors.calorieProgress,
                      fontSize: 14,
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        goal,
                        style: const TextStyle(
                          color: AppColors.surface,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${plan.calorieTarget} kcal',
                style: const TextStyle(
                  color: AppColors.surface,
                  fontSize: 36,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        MacroGrid(
          protein: (amount: '${plan.proteinTargetG} g', progress: null),
          carbs: (amount: '${plan.carbsTargetG} g', progress: null),
          fats: (amount: '${plan.fatTargetG} g', progress: null),
        ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;
  final String? badge;
  final String? footnote;

  const _ChoiceCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.icon,
    required this.onTap,
    this.badge,
    this.footnote,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        selected: selected,
        child: Material(
          color: selected ? AppColors.selectedOption : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? AppColors.primary : AppColors.divider,
              width: selected ? 2 : 1.2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          animationDuration: const Duration(milliseconds: 140),
          child: InkWell(
            onTap: onTap,
            focusColor: AppColors.primary.withValues(alpha: 0.16),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      color: selected
                          ? AppColors.surface
                          : AppColors.background,
                    ),
                    child: Icon(
                      icon,
                      color: selected ? AppColors.primary : AppColors.mutedText,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 17,
                            color: AppColors.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (badge != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              badge!,
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.mutedText,
                          ),
                        ),
                        if (footnote != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            footnote!,
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.mutedText,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 8),
                    const CircleAvatar(
                      radius: 13,
                      backgroundColor: AppColors.primary,
                      child: Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.outline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.text,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _LabeledInput extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final Widget? error;
  final ValueChanged<String> onChanged;

  const _LabeledInput({
    required this.controller,
    required this.label,
    required this.hint,
    required this.onChanged,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(color: AppColors.text),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppColors.mutedText),
        hintText: hint,
        hintStyle: const TextStyle(color: AppColors.mutedText),
        error: error,
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
      ),
    );
  }
}

class _ProfileData {
  final SexType sex;
  final int age;
  final double heightCm;
  final double weightKg;

  const _ProfileData({
    required this.sex,
    required this.age,
    required this.heightCm,
    required this.weightKg,
  });
}

NutritionPlan calculateNutritionPlan({
  required GoalType goalType,
  required SexType sex,
  required int age,
  required double heightCm,
  required double weightKg,
  required ActivityLevel activityLevel,
  required TargetPace pace,
  required MacroProfile macroProfile,
}) {
  final bmr =
      (10 * weightKg) +
      (6.25 * heightCm) -
      (5 * age) +
      (sex == SexType.male ? 5 : -161);
  final tdee = bmr * _activityMultiplier(activityLevel);
  final calorieTarget = _targetCalories(
    tdee: tdee,
    goalType: goalType,
    pace: pace,
  );

  final rates = _macroRates(goalType, macroProfile);
  final proteinG = rates.protein * weightKg;
  final fatG = rates.fat * weightKg;
  final carbsG = max(0.0, (calorieTarget - (proteinG * 4) - (fatG * 9)) / 4);
  return NutritionPlan(
    calorieTarget: calorieTarget.round(),
    proteinTargetG: proteinG.round(),
    fatTargetG: fatG.round(),
    carbsTargetG: carbsG.round(),
  );
}

({double protein, double fat}) _macroRates(
  GoalType goalType,
  MacroProfile macroProfile,
) {
  final baseProteinPerKg = switch (goalType) {
    GoalType.loseWeight => 2.0,
    GoalType.maintain || GoalType.trackOnly => 1.6,
    GoalType.gainWeight => 1.8,
  };

  final proteinDelta = switch (macroProfile) {
    MacroProfile.balanced => 0.0,
    MacroProfile.highProtein => 0.2,
    MacroProfile.lowCarb => 0.0,
  };
  final fatDelta = switch (macroProfile) {
    MacroProfile.balanced => 0.0,
    MacroProfile.highProtein => 0.0,
    MacroProfile.lowCarb => 0.15,
  };

  return (protein: baseProteinPerKg + proteinDelta, fat: 0.8 + fatDelta);
}

double _activityMultiplier(ActivityLevel level) {
  switch (level) {
    case ActivityLevel.sedentary:
      return 1.2;
    case ActivityLevel.lightlyActive:
      return 1.375;
    case ActivityLevel.moderatelyActive:
      return 1.55;
    case ActivityLevel.veryActive:
      return 1.725;
    case ActivityLevel.athlete:
      return 1.725;
  }
}

double _targetCalories({
  required double tdee,
  required GoalType goalType,
  required TargetPace pace,
}) {
  switch (goalType) {
    case GoalType.maintain:
    case GoalType.trackOnly:
      return tdee;
    case GoalType.loseWeight:
      return tdee + _calorieAdjustment(goalType, pace);
    case GoalType.gainWeight:
      return tdee + _calorieAdjustment(goalType, pace);
  }
}

int _calorieAdjustment(GoalType goal, TargetPace pace) {
  if (goal == GoalType.loseWeight) {
    switch (pace) {
      case TargetPace.slow:
        return -300;
      case TargetPace.balanced:
        return -400;
      case TargetPace.fast:
        return -500;
      default:
        return -400;
    }
  }

  if (goal == GoalType.gainWeight) {
    switch (pace) {
      case TargetPace.leanBulk:
        return 250;
      case TargetPace.moderateBulk:
        return 350;
      default:
        return 300;
    }
  }

  return 0;
}

class OnboardingDraft {
  final int step;
  final GoalType? goalType;
  final SexType? sexType;
  final ActivityLevel? activityLevel;
  final TargetPace? targetPace;
  final MacroProfile macroProfile;
  final HeightUnit heightUnit;
  final WeightUnit weightUnit;
  final String ageText;
  final String heightText;
  final String feetText;
  final String inchesText;
  final String weightText;
  final double? preciseHeightCm;
  final double? preciseWeightKg;

  const OnboardingDraft({
    required this.step,
    required this.goalType,
    required this.sexType,
    required this.activityLevel,
    required this.targetPace,
    required this.macroProfile,
    required this.heightUnit,
    required this.weightUnit,
    required this.ageText,
    required this.heightText,
    required this.feetText,
    required this.inchesText,
    required this.weightText,
    this.preciseHeightCm,
    this.preciseWeightKg,
  });

  Map<String, dynamic> toJson() => {
    'step': step,
    'goalType': goalType?.name,
    'sexType': sexType?.name,
    'activityLevel': activityLevel?.name,
    'targetPace': targetPace?.name,
    'macroProfile': macroProfile.name,
    'heightUnit': heightUnit.name,
    'weightUnit': weightUnit.name,
    'ageText': ageText,
    'heightText': heightText,
    'feetText': feetText,
    'inchesText': inchesText,
    'weightText': weightText,
    if (preciseHeightCm != null) 'preciseHeightCm': preciseHeightCm,
    if (preciseWeightKg != null) 'preciseWeightKg': preciseWeightKg,
  };

  static OnboardingDraft? fromJson(Map<String, dynamic> json) {
    return OnboardingDraft(
      step: ((json['step'] as num?) ?? 0).toInt().clamp(0, 6),
      goalType: _enumByName(GoalType.values, json['goalType'] as String?),
      sexType: _enumByName(SexType.values, json['sexType'] as String?),
      activityLevel: _enumByName(
        ActivityLevel.values,
        json['activityLevel'] as String?,
      ),
      targetPace: _enumByName(TargetPace.values, json['targetPace'] as String?),
      macroProfile:
          _enumByName(MacroProfile.values, json['macroProfile'] as String?) ??
          MacroProfile.balanced,
      heightUnit:
          _enumByName(HeightUnit.values, json['heightUnit'] as String?) ??
          HeightUnit.cm,
      weightUnit:
          _enumByName(WeightUnit.values, json['weightUnit'] as String?) ??
          WeightUnit.kg,
      ageText: (json['ageText'] as String?) ?? '',
      heightText: (json['heightText'] as String?) ?? '',
      feetText: (json['feetText'] as String?) ?? '',
      inchesText: (json['inchesText'] as String?) ?? '',
      weightText: (json['weightText'] as String?) ?? '',
      preciseHeightCm: (json['preciseHeightCm'] as num?)?.toDouble(),
      preciseWeightKg: (json['preciseWeightKg'] as num?)?.toDouble(),
    );
  }
}

T? _enumByName<T extends Enum>(List<T> values, String? name) {
  if (name == null) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}
