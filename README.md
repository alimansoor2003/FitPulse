# FitPulse
<img width="220" height="163" alt="bh187-family-guy" src="https://github.com/user-attachments/assets/c78a8bcb-1f0b-4c66-8bb2-6ec5e0ee2a2c" />

# 🏋️‍♂️ Why I Built My Own AI Fitness Tracker (And Canceled My $15/mo Subscription).
Paying $180 a year just to log my bench press and basic workouts felt wrong especially as an AI Engineer.

Like many of us trying to stay in shape, I used popular fitness apps to track my sets, reps, and gym progress. But month after month, seeing that $15/month charge on my credit card statement started to bug me.
Paying a recurring fee just to store my own workout history felt unnecessary. I didn't want bloated feature sets, paywalled basic analytics, or third-party servers tracking my daily routines. I wanted:

-Zero monthly fees

-Total **privacy** & data ownership.

-Full customization to fit my exact training split.

-Smart, lightweight AI features without the corporate bloat.

As an AI Engineer, I realized the solution was simple: Stop paying for what I can build.
So, I built my own personal workout tracker.

# 📱 Screenshots
**Today, a live workout, and progress over time**

<img src="docs/screenshots/today-workout-progress.webp" width="800" alt="Three FitPulse screens: the Today page with weekly stats and nutrition, a Back and Biceps workout in progress, and the Progress page with nutrition trends" />

**Food logging, hydration with the training split, and settings**

<img src="docs/screenshots/food-hydration-settings.webp" width="800" alt="Three FitPulse screens: logging a meal with AI, the hydration tracker above the training split, and the Settings page" />

# 🍽️ AI Food & Macro Logging (optional)
Type what you ate in plain English - *"3 eggs, 2 slices of sourdough toast, black coffee"* - and it comes back split into items with calories and macros. You review and edit every row before anything is saved.

This is the one part of the app that talks to the internet, and it stays **off until you turn it on**: paste your own Gemini API key under **Settings → Nutrition → AI food parsing** and it is stored on your device only. Without a key the app makes no network calls at all, and meals can still be logged by hand. Workouts, sets and food all live in the same local SQLite database either way.

# 🚀 Current State & Future Roadmap
**Status:** Currently in Active Personal Development.

# 🔮 What’s Next?
If there's enough interest from fellow gym rats, developers, and lifters, my goal is to polish this into a clean, open-source tool and give it away to the community for free.

# ⭐ Support & Follow Along
If you're tired of subscription fatigue for simple tracking tools, give this repo a Star ⭐ to follow the development!


