# Neo Pulse – iPhone MVP

Native SwiftUI, iOS 16+, local storage, no server or account inside the app. Multiple reminders, custom categories, emoji, colors, category pause, per-task pause, custom 1–1440 minute intervals, sleep mode, and manual notification tests.

## Build without a Mac
1. Create a new GitHub repository. Public repositories get free standard hosted runner minutes; private repositories use your plan quota.
2. Extract the source ZIP, then push **the contents of the NeoPulse folder** to the repository root (including the hidden .github directory). From that folder:
   ```sh
   git init -b main
   git add .
   git commit -m "Initial Neo Pulse"
   git remote add origin YOUR_REPOSITORY_URL
   git push -u origin main
   ```
3. In GitHub open Actions > Build iPhone IPA > Run workflow if the push did not trigger it.
4. When green, download the NeoPulse-IPA artifact, extract NeoPulse.ipa.
5. On Windows install Sideloadly (https://sideloadly.io/), connect and trust the iPhone via USB, choose the IPA, enter your Apple account and start signing.
6. Follow the iPhone prompts for Developer Mode/trust if required. Free signing expires after seven days; refresh periodically using Sideloadly.

Alternatively use XcodeGen and Xcode on a Mac, select your Personal Team and run on your connected iPhone.

## First test
Open Settings inside Neo Pulse and tap Send test notification. Grant permission, dismiss the confirmation and lock the phone. The manual test fires after five seconds even during sleep mode. Enable Share System Notifications for the band in iPhone Bluetooth settings and notifications for Neo Pulse in iPhone settings and Huawei Health if listed. Test notification forwarding before relying on it.

## Scheduling behavior
- Sleep off: one repeating iOS interval trigger per active task, restarting its countdown when the configuration changes.
- Sleep on: repeated daily calendar times anchored at wake; end strictly before bedtime. Supports overnight sleeping. A 24-hour interval gives one reminder at wake. Changes replace schedules. This is a daily waking-hours cadence, not an uninterrupted stopwatch across overnight sleep.
- iOS has a limited number of pending local notification requests. The MVP deliberately caps normal schedules at 63, reserving one manual test slot. When a new setup exceeds capacity the app refuses the change rather than silently dropping reminders. For instance, a 16-hour waking day with a 15-minute task would need 64 slots, so choose a longer interval or turn sleep off. Multiple tasks consume the shared budget.
- Manual send/test intentionally bypasses quiet hours.
- Category deletion keeps its tasks, moving them to Uncategorized; if the category was paused, the tasks remain disabled.
- iOS Focus, permissions, Bluetooth and Huawei forwarding can affect delivery. This is not a medical or emergency alarm.
- No completion tracking in this MVP; tasks can be toggled, edited or deleted. No custom watch app is installed.

## Build status
Source supplied for a first cloud build. This workspace has no Xcode/iOS SDK; the binary has not been compiled or tested on an iPhone here. The GitHub workflow performs the actual compile. If it fails, share the build log.
