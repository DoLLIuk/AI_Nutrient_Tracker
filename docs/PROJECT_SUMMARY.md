# AI Nutrient Tracker — Project Summary

Updated September 26, 2026. The interactive web demo went live on GitHub Pages. The mobile app remains in internal alpha ahead of the closed Beta v1. The mobile release gates apply separately. This summary covers the product, its implementation, decisions, and immediate priorities for a project handoff.

### Live web demo

- [AI Nutrient Tracker](https://dolliuk.github.io/AI_Nutrient_Tracker/) runs in Flutter Web with a sample profile, five sample photos, photo uploads, and manual logging.
- GitHub Actions automatically publishes verified changes from `main`. The Cloud Run gateway deploys separately.
- AI requests pass through `demo_gateway/` and the key stays in Secret Manager. Firestore stores daily quotas and pseudonymous events. The demo uses its own web telemetry.
- The browser stores the profile and meals. Feedback goes directly to Formspree. Confirming that the owner receives feedback emails is still pending.
- Current limits, security boundaries, and operating procedures are in [WEB_DEMO.md](WEB_DEMO.md).

## 1. Product overview

AI Nutrient Tracker is a mobile nutrition diary for iOS and Android. Users photograph a meal or enter it manually, get calorie and macronutrient estimates or totals, and see their daily progress and meal history.

The core value is simple:

`log a meal quickly → understand daily progress → return the next day`

The product must avoid medical claims, diagnoses, treatment claims, and promises of weight loss.

## 2. Current user experience

### Onboarding and nutrition plan

- The welcome screen leads to a choice of goals: losing fat, maintaining weight, gaining muscle, or simply tracking nutrition.
- The basic profile collects sex, age, height, weight, and measurement units.
- Users select an activity level, pace, and macro preference.
- The app calculates daily calorie and macro targets and displays the resulting plan.
- Users can edit their profile. Restarting onboarding preserves local meal history.

### Adding a meal

- Users can take a photo, choose one from the gallery, or enter a meal manually.
- The photo flow can request clarification for ambiguous meals, ask users to confirm portions when the backend requests it, and offer understandable errors and an explicit **Add manually** fallback.
- Manual Add Meal supports a name, weight, protein, fat, carbs, calculated or manually entered calories, and meal type. It is ready for the closed beta and feature-frozen except for bug fixes.
- The submit action stays at the bottom and remains accessible on a compact screen and with the keyboard open.
- The app rejects empty or whitespace-only names.

### Home, history, and profile

- Home shows calories consumed and remaining, macros, and **Today’s tip**, which uses rules based on the day's progress. The AI Coach is a future feature.
- The diary groups entries into meal sessions. Breakfast, Lunch, Dinner, and Snacks are assigned using time and calorie content.
- Meals entered late or moved to another category appear at the end of the chosen category. The app leaves their time unset and keeps neighboring timed entries in place.
- Users can open, edit, or delete meals. Manual editing supports linked macro and calorie recalculation, field locks, restoring or resetting values, and conflict handling.
- Profile shows onboarding data and the current daily plan. Accounts, Premium entitlements, and cloud sync are future features.

## 3. Technical overview

| Area | Current implementation |
| --- | --- |
| Client | Flutter, Dart, and Material 3. Most orchestration and UI are currently in `lib/main.dart`. |
| AI photo backend | A separate backend. Native clients use `X-API-Key`. The public web build calls the `demo_gateway/` gateway without embedding that key. |
| Local data | `SharedPreferences` persists the onboarding result, draft, and meal history on the device. Cloud backup is a future feature. |
| Meal model | Local entries → rebuild sessions by diary day → assign category and tier → Home and history. |
| Analytics | A provider-neutral `Analytics` interface. Android and iOS use Firebase Analytics, web uses a limited `WebDemoAnalytics` implementation via Cloud Run and Firestore, and native desktop uses a debug implementation. Web sends the event name and an optional onboarding step. Gateway operational logs separately record the time and trace ID. |
| Firebase configuration | Android and iOS config files stay local and are ignored by Git. Release and CI builds must obtain them securely. Keep them out of public Git history. |
| Tests | Unit and widget tests cover onboarding, photo clarification and portions, API parsing, sessions, manual editing and recalculation, analytics, and key UI states. |

### Running locally

Photo analysis requires `API_BASE_URL` and `API_KEY` via `--dart-define`. The backend must be available separately. Android and iOS builds need Firebase Analytics and Firebase configuration in addition to access to the photo API.

## 4. Analytics and quality checks

### Built-in beta telemetry

Events include `app_opened` for launch and return from the background, `onboarding_started`, `onboarding_step_viewed`, `onboarding_completed`, `first_meal_logged`, `meal_logged`, `meal_logged_in_existing_session`, `photo_analysis_succeeded`, `photo_analysis_failed`, `manual_fallback_used`, `meal_edited`, and `meal_deleted`.

These events support separate reporting for the full and D2 cohorts, the app-open denominator, onboarding drop-off by step, activation, the same-session logging diagnostic, D2 app and logging return, photo success and failure, and manual fallback usage. They omit meal contents and personal measurements.

### Confirmed in this snapshot

- `flutter analyze` passed on July 16, 2026.
- `flutter test` passed 78 tests on July 16, 2026.
- Android Firebase DebugView was verified on a physical device.
- The Android internal-alpha walkthrough began. The full acceptance script still needs formal sign-off.

### Pending verification or implementation

- Complete the physical-device acceptance script on Android and iPhone.
- Verify Firebase DebugView on iOS.
- Set up crash and error monitoring for beta.
- Configure the production API so testers can use the build without developer-only values.
- Prepare a feedback email address, privacy policy, and medical and nutrition disclaimer.
- Prepare builds for external TestFlight and Google Play Closed Testing.

## 5. Beta v1 scope

### Beta objective

The closed beta validates the core habit:

`complete onboarding → log meals → understand daily progress → return the next day`

### Format and success criteria

- iOS and Android. A closed group of 20–50 testers over exactly 14 full days.
- The measured D2 cohort completes onboarding by the end of day five (`t0 + 120h`). Later testers can provide feedback and are excluded from the final D2 result.
- Activation requires at least three meals and at least two new app logging sessions within 168 hours after onboarding. The session definition uses the diary day and a gap of no more than 15 minutes between logging timestamps. Logging several meals in one batch does not count as repeat use.
- D2 logging return requires at least one logged meal 18–42 hours after activation. D2 app return measures an app open in the same window. Report separate counts and denominators for the full cohort and the eligible D2 cohort.
- The decision after beta draws on activation, return, the same-session diagnostic, photo and manual logging behavior, failures, and recurring feedback.

### Outside the beta scope

- Accounts and cloud sync
- Subscriptions and paywalls
- Limits on Free history
- Weekly reports
- AI Coach, schedules, and notifications
- Health integrations

See [BETA_V1_CHECKLIST.md](BETA_V1_CHECKLIST.md) for the full checklist and no-go criteria.

## 6. Public v1 decisions

Public v1 is a public release for an English-first global audience, with its own quality gates.

### Free

- Unlimited manual logging indefinitely.
- `[~]` Provisional allowance of five AI photo analyses per calendar day.
- `[~]` Provisional history access for today and the previous two calendar days.

### Premium

- A higher, configurable photo-analysis limit.
- Full history.
- A weekly in-app report after a full week of data. The report must avoid medical claims.
- Confirm or revise the price, trial, Premium photo quota, Free photo limit, and Free history window at the pricing and entitlement gate, after reviewing beta usage and costs and before the Public v1 release candidate. The proposed Free limits are provisional until that decision.

### Optional account backup and restore

- Start in Profile via **Sign in to back up your data**.
- Google and Apple are the sign-in providers.
- Onboarding and manual logging are available without an account.
- Public v1 supports backup and restore after a reinstall or on a new device. Live sync between two devices is future work.
- If data exists both locally and in the cloud, the user explicitly selects **Restore cloud data** or **Back up this device**. Automatic merging is prohibited.
- Public v1 requires clear account and cloud-data deletion, a privacy policy, a disclaimer, and a support and recovery path.

## 7. After Public v1

The first post-v1 Premium initiative is the proposed [Proactive AI Nutrition Coach](AI_NUTRITION_COACH.md):

- Users explicitly set and edit their routine and meal times in Coach settings.
- Opt-in push reminders aim for roughly 20 minutes before a meal, with a soft delivery window of ±30–40 minutes.
- Estimated deficits use a rolling average from the previous three days. For the first 3–7 days, the coach gives a general cold-start prompt.
- A separate verified recipe and food database supplies specific meals, portions, calories, and macros. The LLM writes the message.
- Users can edit the schedule, set quiet hours, or turn reminders off. Safety rules prohibit shaming, medical claims, and automatic goal changes.

The recipe and food database is a required infrastructure dependency. Its provider, license, API, and data model are open decisions.

Other post-v1 work includes live multi-device sync, Health Connect, HealthKit and other integrations, broader fitness tracking, advertising, and social features.

## 8. Key risks

| Risk | Why it matters | Response |
| --- | --- | --- |
| Unavailable or inaccurate photo backend | The photo flow depends on an external service | Show a clear error, keep manual logging available, and measure failures. |
| Local-only persistence | Reinstalling or switching devices can make saved data unavailable | Explain local storage in beta and provide optional backup and restore for Public v1. |
| Insufficient physical-device QA | Camera, permissions, and release builds need device testing | Complete the manual acceptance script on Android and iPhone before sending invitations. |
| No crash monitoring | Production crashes are invisible to the team | Enable and verify monitoring before beta. |
| API and configuration secrets | Build and release mistakes may expose secrets or break configuration | Keep secret configuration out of Git and set up a secure build and CI workflow. |
| Premature feature work | Coaching, subscriptions, and sync may obscure problems in the core experience | Use stage gates and require evidence before expanding scope. |

## 9. Immediate priorities

1. Complete the internal alpha quality gates. Run the full acceptance script on a physical Android device and iPhone, including camera, gallery, manual entry, edit, delete, restart, offline, and error paths.
2. Set up crash and error monitoring and verify it on a real build.
3. Prepare the production API configuration, feedback email, privacy policy, and medical disclaimer.
4. Produce installable TestFlight and Google Play Closed Testing builds.
5. Run Closed Beta v1 and use the results to decide what to do next.
6. After beta stabilization, start the Public v1 foundations for account restore and Premium entitlements, history, and reporting.

## 10. Project references

- [PRODUCT_QUALITY_ROADMAP.md](PRODUCT_QUALITY_ROADMAP.md) covers stages and quality gates.
- [BETA_V1_CHECKLIST.md](BETA_V1_CHECKLIST.md) provides the beta release checklist.
- [ANALYTICS.md](ANALYTICS.md) defines the event contract and privacy boundary.
- [AI_NUTRITION_COACH.md](AI_NUTRITION_COACH.md) covers the proposed post-v1 Premium coach.
- [agent_guide.md](agent_guide.md) describes the engineering structure.

## 11. Handoff summary

Photo and manual logging already support the core nutrition diary. The immediate priority is proving that people can rely on it and return to it in closed beta, with real-device testing, production readiness, and a feedback loop. Public v1 adds optional backup and restore and Premium monetization. A coach with a routine and reminders follows once the public diary has demonstrated value.
