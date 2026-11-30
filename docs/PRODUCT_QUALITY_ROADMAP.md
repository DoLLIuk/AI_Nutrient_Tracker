# Product Quality Roadmap Through Public v1

This is the canonical roadmap from internal alpha through public release and the first 30 days that follow.

Last revised July 11, 2026.

## 1. Purpose and precedence

This roadmap identifies the next product stage, the quality each stage must reach, the scope of Public v1, and the evidence needed to launch, pause, or iterate.

Prioritize a reliable, understandable, and honest core experience. For every proposed feature, identify the user problem, expected metric, effect on quality, and cost of support.

### 1.1. Document hierarchy

- This roadmap defines the stage sequence and overall quality gates through Public v1.
- [BETA_V1_CHECKLIST.md](BETA_V1_CHECKLIST.md) defines the closed beta checklist.
- [ANALYTICS.md](ANALYTICS.md) is the source of truth for telemetry.
- [PROJECT_WORK_BACKLOG.md](PROJECT_WORK_BACKLOG.md) lists practical work items.
- [MVP_PRD.md](MVP_PRD.md), [FUTURE_PRODUCT_GOALS.md](FUTURE_PRODUCT_GOALS.md), and the documents in `planning/` supply detail. This roadmap governs the stage order.

## 2. How to use this roadmap

### 2.1. Statuses

- `[ ]` — Not started.
- `[~]` — In progress or partially verified.
- `[x]` — Completed and verified for the specified scope.
- `[!]` — Blocker. Resolve it before advancing.

### 2.2. Advancing between stages

- Resolve every open `[!]` in the current stage before distributing the next stage.
- Mark an item `[x]` after the indicated check passes. Implementation awaiting verification stays `[~]`.
- If beta or production exposes a new critical risk, return to the previous quality gate and pause feature expansion until the issue is fixed.
- After each stage, update the revision date, measured results, three main findings, and the list of resolved and newly identified risks.

### 2.3. Definition of quality

At every stage, all of the following must hold:

- Users can identify the next step without help from the creator.
- The manual path always lets users complete the core task.
- Data persists through normal use.
- The app explains the limits of its AI estimates and data.
- The team can observe errors and users can understand them.
- Every claim in the interface reflects working functionality.

## 3. Public v1 product direction

### 3.1. Audience and platforms

- First public audience: English-first and global.
- Platforms: Android and iOS.
- Russian is used in internal documentation. Design the public UI, store metadata, help, and support experience in English first.
- Public v1 is the first mature public release, following the demo and closed beta.

### 3.2. Core value

`Photograph or manually log a meal → see daily calorie and macro progress → return to the habit the next day`

### 3.3. Product boundaries

- Manual logging is always available and never uses the AI quota.
- AI photo analysis is a core v1 feature with a manual fallback.
- AI coaching, chat advice, meal schedules, proactive AI notifications, and health integrations are outside Public v1.
- Basic logging remains available regardless of paywall, AI errors, or account status.

## 4. Public v1 features and entitlements

| Feature | Free | Premium | Stage | Quality criterion | Measurement | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Manual food logging | Unlimited | Unlimited | Beta v1 | Logging, editing, deleting, and viewing meal history do not require payment | `meal_logged`, edit and delete success | `[~]` |
| AI photo analysis | Five analyses per calendar day, provisional until the pricing and entitlement gate `[~]` | Higher configurable limit | Beta v1 → Public v1 entitlement | Users can see the limit before using their quota. A failure always offers manual entry | Photo success and failure, limit reached, fallback | `[~]` |
| Recent history | Today and the previous two calendar days, provisional until the pricing and entitlement gate `[~]` | Full history | Public v1 | The date boundary is clear and older data stays stored when hidden in the Free interface | History open, upgrade intent | `[~]` |
| Weekly in-app report | — | After a full week of data | Public v1 | Explain data sources and gaps. Avoid medical claims | Report generated and opened | `[ ]` |
| Account backup and restore | Optional | Optional | Public v1 | Users can restore onboarding and meal history after reinstalling | Sign-in, backup, restore success and failure | `[ ]` |
| Proactive AI Nutrition Coach, routine, and push reminders | — | Premium | After Public v1 | Explicit routine, consent, safety review, verified recipe and food database, and validated demand | Coach and routine metrics | `[ ]` |

### 4.1. Pricing and entitlement gate

Complete before the Public v1 release candidate:

- [ ] Confirm or revise the provisional Free photo limit of five analyses per calendar day using analysis cost, beta usage, and abuse risk.
- [ ] Confirm or revise the provisional Free history window of today plus the previous two calendar days as part of the value and cost review.
- [ ] Confirm the exact Premium photo limit using analysis cost, beta usage, and abuse risk.
- [ ] Set the price, monthly or annual plan, and trial after reviewing unit economics.
- [ ] Write clear Free-to-Premium copy without artificial urgency.
- [ ] Verify purchase restoration, billing errors, cancellation, and support on both platforms.
- [ ] Store purchase entitlements beyond the local device.

The proposed Free limits of five analyses and two prior days remain working hypotheses until this gate closes.

## 5. Public v1 account and data policy

### 5.1. User experience

- An account is optional. New users can complete onboarding and keep a local diary.
- Profile offers **Sign in to back up your data**.
- Public v1 supports Google and Apple sign-in.
- After signing in, users understand what will be saved in the cloud and why.
- v1 supports backup and restore after a reinstall or device change. Live sync between two devices in simultaneous use is deferred.

### 5.2. First sign-in and data conflicts

If local data exists on the device and cloud data already exists in the account:

- [ ] Offer an explicit choice between **Restore cloud data** and **Back up this device**.
- [ ] Require confirmation before deleting either data set. Disable automatic merging.
- [ ] Before confirmation, show which data set will be replaced and when it was last updated.
- [ ] Make restore transactional so local data remains available if restoration fails.

### 5.3. Privacy and control

- [ ] The privacy policy covers local storage, cloud backup, analytics, subscriptions, retention, and third parties.
- [ ] Show the medical and nutrition disclaimer where users make decisions based on app data.
- [ ] Users can delete the account and cloud data in the app without contacting support.
- [ ] Users can request or export their data. Finalize the format before the release candidate.
- [ ] Sign-in, restore, and billing support can operate without asking users to send sensitive data in plaintext.

## 6. Stage 0 — Internal alpha snapshot

### Objective

The team can complete the core flow on physical devices without guidance or data loss.

### Confirmed in this snapshot

- `[x]` An approved Beta v1 checklist exists.
- `[x]` Basic Firebase Analytics integration and its event contract are in place.
- `[x]` Firebase DebugView was verified on a physical Android device.
- `[x]` The manual form has a fixed submit action and name validation. Widget tests cover compact screens.
- `[x]` Manual Add Meal is ready for the closed beta and feature-frozen except for bug fixes. Widget tests cover calorie calculation and safe manual overrides.
- `[x]` Late manual logging and safe meal category changes are implemented. The optional meal-time picker is deferred.
- `[x]` Placeholder account, Premium, and security interfaces were removed or updated to reflect working behavior.
- `[~]` A physical Android walkthrough took place. The physical iOS walkthrough remains unverified.

### Usability

- [ ] New users complete onboarding without help from the creator.
- [ ] Each screen makes the outcome of its primary action clear.
- [ ] Camera, gallery, and manual entry each have understandable cancellation and error states.
- [ ] Empty states show how to get the first useful result.
- [ ] Editing and deleting meals ask for confirmation and keep totals and history predictable.
- [ ] Interface copy and promises reflect working features.

### Reliability, performance, and offline use

- [ ] Onboarding, meals, and the plan survive a normal restart on Android and iOS.
- [ ] Saved data is available offline. The interface distinguishes being offline from having no saved data.
- [ ] AI timeouts, invalid responses, denied permissions, and canceled photo pickers lead to clear, recoverable states.
- [ ] Key screens remain responsive with large histories.
- [ ] The beta build includes API configuration and requires no developer-only `dart-define` steps from testers.

### Tests and device coverage

- [ ] `flutter analyze` passes.
- [ ] The unit and widget test suite passes.
- [ ] The manual acceptance script in [BETA_V1_CHECKLIST.md](BETA_V1_CHECKLIST.md) passes on a physical Android device.
- [ ] The same script passes on a physical iPhone.
- [ ] At least one compact and one large screen are tested on each platform.
- [ ] Enable crash and error monitoring before the external beta and verify it with a test crash and a non-fatal error.

### Exit gate

- Resolve every `[!]` in core logging, persistence, photo fallback, and build installation.
- Pass physical-device smoke tests on Android and iOS.
- Resolve all beta no-go conditions in [BETA_V1_CHECKLIST.md](BETA_V1_CHECKLIST.md).

## 7. Stage 1 — Closed Beta v1

### Objective

Find out whether users build a habit around the existing core experience before expanding the product.

### Format

- [ ] External TestFlight and Google Play Closed Testing are ready.
- [ ] Recruit 20–50 testers for 14 full days (`t0 → t0 + 336h`).
- [ ] Include users who complete onboarding by `t0 + 120h` (the end of day five) in the measured D2 cohort. Later testers can provide qualitative feedback and are excluded from the final D2 cohort.
- [ ] Prepare a dedicated feedback email address, assign a support owner, and write short instructions before inviting testers.
- [ ] Provide a clear build version, release notes, and known limitations.

### Quality checklist

#### Product and usability

- [ ] A tester activates by completing onboarding and logging at least three meals across at least two separate app logging sessions. Sessions use the diary day and a gap of no more than 15 minutes between logging timestamps. Logging several meals in one batch does not count as repeat use.
- [ ] The photo flow is useful, with a visible and working manual fallback.
- [ ] Users understand the Free scope and can see the product's value before encountering a paywall.
- [ ] Keep accounts, subscriptions, weekly reports, and coaching out of the beta unless a change is required to resolve a release blocker.

#### Analytics and feedback

- [ ] Track app open → onboarding start and steps → onboarding completion → first meal → photo success or failure → manual fallback → D2 app and logging return.
- [ ] Dashboards or queries report the full and D2 cohorts separately, including the app-open denominator, onboarding drop-off, 168-hour activation, eligible D2 return, and the same-session logging diagnostic. Collect only the data needed.
- [ ] Capture platform, app version, expected result, and reproduction steps in feedback whenever possible.
- [ ] Triage feedback weekly by severity: blocker, trust issue, friction, or enhancement.

#### Reliability

- [ ] Check for recurring crashes or data loss.
- [ ] Prepare support wording and a plan to notify testers about network or API incidents.
- [ ] Reproduce each outstanding critical issue and verify the fix before sending a new beta build.

### No-go

- `[!]` Pause invitations if data is lost, manual meal logging is unavailable, the fallback is missing, the build cannot be installed, or a critical crash recurs.

### Exit gate

- [ ] Collect the onboarding funnel, 168-hour activation, same-session logging diagnostic, eligible D2 app and logging return, photo and manual usage, and the five main feedback themes. Show both cohort sizes next to the percentages.
- [ ] For every critical theme, decide whether to fix it before public release, validate it in the next beta, or explicitly defer it.
- [ ] Collect evidence that users understand the product and return without being prompted by the creator.

## 8. Stage 2 — Beta findings and stabilization

### Objective

Use beta evidence to improve product quality and set priorities.

### Checklist

- [ ] Write a beta review covering full and D2 cohort sizes, app opens, the onboarding funnel, activation, the same-session logging diagnostic, D2 return, AI success, fallback, bugs, and user quotes. Add Day-7 retention after defining its measurement window separately.
- [ ] Separate core-flow defects from feature requests.
- [ ] Fix the main trust, reliability, and usability issues and rerun the acceptance script.
- [ ] Run another short validation beta if the changes affect onboarding, the data model, persistence, or the photo flow.
- [ ] Finalize Public v1 scope and record what is outside v1.

### Exit gate

- [ ] Resolve all beta blockers.
- [ ] Define acceptance criteria for Public v1 additions and preserve the validated manual-first flow.

## 9. Stage 3 — Public v1 foundations

### Objective

Establish account restore, entitlements, and the legal and operational foundations for public release. Coaching follows a separate stage.

### Account backup and restore

- [ ] Choose and document the cloud data model, ownership, encryption and transport assumptions, and retention.
- [ ] Implement Google and Apple sign-in.
- [ ] Back up a local profile and history to an empty account.
- [ ] Restore after a clean install or on a new device.
- [ ] Implement the explicit conflict choice in section 5.2.
- [ ] Test failed uploads and downloads, cancellation, sign-out, and account deletion on Android and iOS.
- [ ] Add monitoring for sign-in, backup, and restore. Keep meal contents out of analytics.

### Premium and the weekly report

- [ ] Implement one entitlement layer for Free and Premium.
- [ ] Implement the Free history window of today and the previous two days. Keep older data stored.
- [ ] Implement full Premium history and a higher configurable photo limit.
- [ ] Generate the weekly in-app report only when enough data is available. Show gaps and draw conclusions only from the available data.
- [ ] Test billing, purchase restoration, cancellation, refunds and support, and paywall errors on both platforms.

### Security, privacy, and operations

- [ ] Keep Firebase and backend keys and environment configuration out of public Git history. Supply them securely to CI and store builds.
- [ ] Apply server-side authorization rules to cloud data. Enforce data protection independently of client configuration.
- [ ] Prepare a privacy policy, terms, medical disclaimer, and contact or support URL for the app stores.
- [ ] Approve the incident process, including who sees alerts, how to disable a faulty endpoint or feature, and how to communicate critical incidents.

### Exit gate

- [ ] Account restore, entitlements, and billing preserve data and keep manual logging available.
- [ ] Legal, support, and privacy requirements are satisfied for the initial release regions.
- [ ] Verify every Premium claim in the relevant store sandbox.

## 10. Stage 4 — Public v1 release candidate

### Objective

Produce store-ready builds and verify that they deliver on the product's promises.

### UX and content

- [ ] Review the English UI, onboarding, errors, support copy, and paywall copy.
- [ ] Use store screenshots of working features.
- [ ] Record a short demo video showing onboarding → photo or manual meal entry → daily progress → history.
- [ ] Identify **Today’s tip** accurately in store screenshots, the demo video, landing copy, and beta invitations. Reserve AI Coach and future AI claims for their actual release.
- [ ] Publish the landing or project page, FAQ, and contact information.

### Release engineering

- [ ] Prepare versioning, signing, production API configuration, and release notes for iOS and Android.
- [ ] Pass clean-install, upgrade, and signed-out and signed-in restore smoke tests on both platforms.
- [ ] Verify crash and error monitoring, the analytics dashboard, and the support inbox on a production-like build.
- [ ] Run analysis and tests in CI before creating the release candidate and attach manual test evidence.
- [ ] Document rollback and kill-switch strategies for the photo API, account restore, and paywall.

### Store readiness

- [ ] Complete the App Store Connect and Google Play listings with accurate descriptions, privacy disclosures, and age and content settings.
- [ ] Align purchase metadata, purchase restoration, and cancellation wording with the actual product.
- [ ] Publish the privacy policy and medical disclaimer at stable URLs.

### No-go

- `[!]` Hold Public v1 for unverified restore, a billing bug, a critical privacy or security issue, a recurring crash, or a misleading store claim.

### Exit gate

- [ ] Pass the full manual acceptance script on iOS and Android.
- [ ] Assign an owner, telemetry, and a support path to every Public v1 feature in the matrix.
- [ ] Use the release checklist to decide whether to publish.

## 11. Stage 5 — Public v1 launch

### Objective

Launch in stages and protect quality during the first wave of real users.

### Checklist

- [ ] Start with a limited first wave and expand if no critical issues emerge.
- [ ] Have the landing page, store links, feedback address, FAQ, privacy policy, and disclaimer available before the announcement.
- [ ] Prepare launch copy, screenshots, a demo video, and a changelog.
- [ ] Announce AI Coach, notifications, live sync, and integrations after they ship.
- [ ] Assign an owner for daily monitoring and support responses.

### First 72 hours

- [ ] Check installation, onboarding, meal logging, the photo API, billing, authentication and restore, and crash alerts daily.
- [ ] If a critical incident occurs, pause promotion, disable the affected feature if safe, notify users when needed, and issue a hotfix.
- [ ] Record feedback as evidence and wait for a broader pattern before changing pricing or limits.

## 12. Stage 6 — First 30 days after Public v1

### Objective

Evaluate stability at real-world scale and identify where to invest next.

### Weekly operating rhythm

- [ ] Review activation, eligible D2 app and logging return, photo success, manual fallback, Free-to-Premium conversion, restore success, crashes, and recurring support themes. Add Day-7 retention after defining its measurement window separately.
- [ ] Assign a severity, owner, target build, and verification method to each issue.
- [ ] Add feature requests to the backlog with a user problem and an expected metric.
- [ ] Use usage and cost data to review pricing, photo quotas, and the weekly report.

### 30-day decision gate

- [ ] Compile the Public v1 review with quantitative metrics and user quotes.
- [ ] Decide whether to stabilize v1, improve retention, expand Premium, or begin a separate stage.
- [ ] Start Premium AI Coach only after a separate PRD, safety and copy rules, a consent model, and validated demand.
- [ ] Start live multi-device sync only after backup and restore operate without data-loss incidents.

## 13. Cross-cutting quality checklist

Apply these requirements to every change.

### Usability

- [ ] Design clear empty, loading, error, and success states.
- [ ] Keep the primary action accessible on compact screens and with the keyboard open.
- [ ] Verify accessibility labels, tap targets, contrast, and text scaling along the core flow.
- [ ] Ship functional controls and accurate account and Premium messaging.

### Performance and reliability

- [ ] Keep heavy work off the UI thread in the core flow.
- [ ] Verify loading and caching strategies for history lists and images.
- [ ] Verify that repeated taps, network retries, backgrounding and resuming, and interruptions do not duplicate meals or purchases.
- [ ] Plan local data migration and backup before changing the storage schema.

### Tests

- [ ] Cover calculations, entitlements, quotas, sync conflicts, and serialization with unit tests.
- [ ] Cover onboarding, manual and photo flows, paywall states, and account restore choices with widget tests.
- [ ] Cover real authentication, store sandbox billing, camera and gallery, offline use, and restore after reinstall with integration or manual tests.
- [ ] Add a regression test for each fixed production or beta bug where technically feasible.

### Observability

- [ ] Record success and failure for new user-critical flows. Collect only the personal data necessary.
- [ ] Include version, platform, and context in crash and error reports. Exclude meal contents, tokens, and configuration secrets.
- [ ] Use the dashboard to identify where users fail to get value and which failures are most frequent.

## 14. Outside Public v1 scope

- Full AI nutrition coaching, chat, and proactive coaching.
- User-defined meal schedules and AI meal reminders.
- A push notification system.
- Health Connect, Apple HealthKit, wearables, and fitness integrations.
- Live simultaneous multi-device sync and automatic conflict merging.
- Advertising, social features, and broad fitness tracking.

Proactive AI Coach is a candidate for the first Premium initiative after Public v1. It requires separate discovery or concierge-testing evidence, a defined scope, a privacy and safety review, a verified recipe and food database, a measurable rationale, and a new quality gate.

## 15. Post-Public v1 Premium candidate — Personal AI Coach

### Objective

Add paid personalization to a diary whose core value has already been validated.

See [AI_NUTRITION_COACH.md](AI_NUTRITION_COACH.md) for the candidate specification and validation criteria.

### Premium capability

- [ ] The coach uses the user's goal, targets, meal history, and a rolling average of estimated deficits from the previous three days.
- [ ] Users explicitly set and edit wake and meal times in the future Coach settings. Learning schedules is outside this stage.
- [ ] Opt-in push reminders aim for roughly 20 minutes before a meal. A soft delivery window of ±30–40 minutes, quiet hours, and a clear off switch are required.
- [ ] For the first 3–7 days, the coach provides a general cold-start prompt without a specific dish or recipe.
- [ ] A verified recipe and food database chooses the dish, portion, calories, and macros. The LLM writes the message. The provider, license, API, and data model are open decisions.
- [ ] Users can see which data informed a recommendation and dismiss or correct it.
- [ ] Weekly reports and coaching avoid weight-loss guarantees, diagnoses, and medical outcome claims.

### Boundaries and exit gate

- Protect Free manual logging, basic targets, and history while adding the Premium coach.
- Start coaching work after validating demand through discovery or concierge testing, reviewing consent and privacy, preparing the recipe and food database, and defining a measurable retention hypothesis.
- Before adding health data, verify the usefulness of coaching cards, low rates of complaints and opt-outs, and the absence of safety incidents.
