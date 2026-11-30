# AI Food Logger — Product Requirements Document (Beta v1 MVP)

Version 1.1 · iOS and Android · Focused MVP for fast meal logging

Updated July 6, 2026

Changes in v1.1

- Set Beta v1 as the next release milestone.
- Placed the AI nutrition coach, integrations, monetization, and push reminders after the MVP.
- Identified foundations to consider early for analytics, launch, and the future coach.
- Aligned the scope with `docs/FUTURE_PRODUCT_GOALS.md`, `docs/AI_NUTRITION_COACH.md`, and `planning/`.

## 1. Purpose

This PRD defines the scope of the Beta v1 MVP, which is close to a working release. It identifies the core product, sets expectations, and keeps future AI, monetization, and integration ideas outside the MVP. Until the core experience proves its value, work that does not help users log meals quickly and regularly belongs after the MVP.

## 2. Product definition

AI Food Logger makes meal logging fast and simple enough to do every day.

`Photograph or manually enter a meal → get calories and macros immediately → see how the day is going against your target`

The MVP focuses on practical daily tracking. Coaching, long-term analysis, and deeper personalization belong to later releases.

## 3. User problem

Tracking calories and macros consistently is difficult. Logging can take too long, manual entry can feel tedious, and it can be hard to see how one meal affects the entire day. Many trackers ask users to navigate too much interface to answer that basic question.

## 4. Target audience

- People who want a straightforward way to track calories and macros.
- Users who want to lose, maintain, or gain weight.
- Users looking for a practical tracking tool.

Likely early segments include gym and fitness users, people working toward weight loss, and people building consistent eating habits without working with a dietitian.

## 5. Primary user journey

1. Complete onboarding.
2. Get personalized calorie and macro targets.
3. Add meals throughout the day by photo or manual entry.
4. See how much has been consumed and how much remains.
5. Edit an entry when needed.
6. Return to keep tracking the day.

## 6. Core value loop

`Log a meal → see daily progress → decide what to do next → log the next meal`

This loop takes priority over advanced coaching, subscriptions, gamification, and detailed history or trends during the MVP.

## 7. MVP objectives

### Primary objectives

- Make meal entry fast and easy to understand.
- Give immediate feedback on calories and macros.
- Make daily progress easy to scan.
- Learn whether users return over several consecutive days.
- Prepare the product for a closed beta with real users.

### What to validate

- Users understand the product on the first day.
- Photo logging or manual entry saves time.
- Users log several meals past the first entry.
- The daily summary gives users a reason to return.

### Beta v1 release criteria

- A new user can complete onboarding without guidance from the creator.
- A user can add a first meal by photo or manual entry.
- Photo analysis failures have a clear manual fallback.
- Home clearly shows calories consumed and remaining.
- Saved data is restored after an app restart.
- Testers can install the build and provide actionable feedback.
- Key metrics can be measured, with manual collection available if necessary.

## 8. MVP scope

### 8.1 Onboarding

- Collect basic user details.
- Let users select a weight-loss, maintenance, or weight-gain goal.
- Calculate daily calorie and macro targets.
- Save the draft and the completed plan.

### 8.2 Home and daily summary

- Show daily calorie and macro progress.
- List meals for the selected day and identify the latest entry.
- Show a brief, contextual **Today’s tip** as supporting information on Home. Generate it with deterministic rules or heuristics. The AI Coach and a dedicated coaching flow are outside the MVP.

### 8.3 Meal logging

- Add a meal by photographing it for AI analysis or selecting a photo from the gallery.
- Add a meal manually.
- Confirm the portion when the backend requires it.
- Edit or delete an entry.
- Recalculate calories and macros when the weight in grams changes.

### 8.4 History

- Browse a simple history by day.
- Use Breakfast, Lunch, Dinner, and Snacks as meal categories.
- Group entries into sessions when doing so makes the diary easier to read.

The MVP history is a practical daily diary. Advanced historical analytics belong to later releases.

### 8.5 Local persistence

- Preserve onboarding and meal history across launches.
- Keep data available during ordinary day-to-day use on the same device.

### 8.6 Beta feedback readiness

- Give testers a simple way to send feedback.
- Provide clear errors and fallback instructions.
- Explain empty states.
- Prepare screenshots or a demo flow for recruiting testers.

## 9. Outside the MVP scope

- A full AI Coach as the primary product experience.
- Proactive AI Coach, including a `Today + Ask` experience, pending separate validation of demand.
- LLM dependence in the core loop.
- Advanced weekly or monthly insights and analytics.
- Streak mechanics.
- Paywall triggers tied to several events.
- A 50% introductory offer.
- Full subscriptions and billing.
- Mandatory Free and Premium segmentation on first launch.
- Adaptive schedules.
- Recipes and meal recommendations.
- Water and weight tracking.
- Apple Health, Android Health Connect, and Fitbit/Google Health integrations.
- Activity calorie imports.
- First-party workout tracking.
- Sleep coaching.
- Medical use cases.
- Two-factor authentication, passwords, or account-like screens without a working backend account system.

## 10. MVP UX principles

- Prioritize speed and clarity.
- Make the day’s status understandable in a few seconds.
- Make manual entry easy to find after an AI failure.
- Describe features that are available in the current build.
- Keep the core flow easy to understand as personalization is added.

## 11. MVP screens

### 11.1 Splash and loading

- Restore local state.
- Route the user to onboarding or the main app.

### 11.2 Onboarding

- Basic profile form.
- Goal selection.
- Calculated plan.

### 11.3 Home

- Calories and macros.
- A brief deterministic daily tip.
- The latest meal and the day’s entries.
- An action to add a meal.

### 11.4 Add Meal

- Camera.
- Gallery.
- Manual entry.

### 11.5 Meal Edit

- Edit an entry and its weight in grams.
- Change its meal type.
- Delete the entry.

### 11.6 Profile and settings

Include settings backed by working product behavior.

### 11.7 Beta feedback

Provide a feedback form, an email address or contact in the test instructions, or clear instructions outside the app. A dedicated in-app feedback center is optional.

## 12. Non-functional requirements

- Launch reliably offline for users who have completed onboarding.
- Restore local data after an app restart.
- Provide a clear fallback when photo analysis fails.
- Keep meal entry short and resilient to interruptions.

## 13. Success metrics

### Primary metrics

- Onboarding completion rate.
- First-meal logging rate.
- Meals logged per active day.
- D2 app and logging return as defined in [ANALYTICS.md](ANALYTICS.md). An eligible activated user returns 18–42 elapsed hours after activation.
- Day-7 retention after approval of a separate elapsed-time window and denominator. It is outside the Beta v1 decision metrics.
- Photo flow completion rate.
- Manual fallback rate.

### Operational metrics

- Median time to log a meal.
- Photo-analysis failure rate.
- Edit and delete usage rate.
- Percentage of users who log more than one meal on the first day.

### Beta learning metrics

- Number of testers recruited.
- Number of testers who installed or opened the app.
- Number of testers who logged at least one meal.
- Number of testers who logged two or more meals in one day.
- Five most frequent user complaints.

## 14. MVP hypotheses

- People will log meals consistently if doing so is faster and easier than in conventional calorie trackers.
- Photo logging increases the likelihood of a successful first entry.
- A straightforward daily summary provides value without complex charts.
- A brief deterministic tip may improve clarity. The core value does not depend on it.

## 15. Risks

### Product risks

- Users may find manual entry more convenient than AI photo logging.
- The app may prove useful once without becoming a habit.
- The daily summary may be useful and still give users little reason to return.

### UX risks

- Frequent AI errors can erode trust.
- Settings that do nothing can make the app feel unreliable.
- Complex history or session logic can make the diary harder to use.

### Business risks

- Introducing monetization too early can interfere with learning from early users.
- Missing analytics makes it difficult to identify what works.
- A public launch without beta feedback can make a poor first impression in the stores.

### Strategic risks

- Introducing an AI coach too early can divert attention from an unproven core loop.
- Integrations can expand the app into a broad health product.
- Copy about future features can enter the public UI and create false expectations.

## 16. Post-MVP goals

After the core loop is validated, consider:

- Push reminders.
- Premium subscriptions, photo limits, and extended history.
- Streaks and deeper insights.
- Coaching as a separate way to improve retention.
- Proactive AI Coach after separate validation of demand.
- Apple Health, Android Health Connect, and Fitbit/Google Health integrations.
- Activity calories as context for nutrition guidance.
- Cloud sync and accounts.
- Monetization and paywall strategy.

See [FUTURE_PRODUCT_GOALS.md](FUTURE_PRODUCT_GOALS.md) for the broader roadmap and [AI_NUTRITION_COACH.md](AI_NUTRITION_COACH.md) for the future coach specification.

## 17. Strategy

First prove the value of a focused daily meal logger. If the core loop retains users, expand with one validated proactive coaching use case, push notifications, subscriptions, integrations that provide nutrition context, and richer progress views. If the core loop fails, address that before expanding.
