# Pricing: free download, 14-day trial, one-time unlock (iOS)

Decided December 13, 2026. **iOS only.** Android stays a $4.99 paid download with no in-app purchases.

## How it works
- VoiceMapper is a free download. Onboarding (goal, baseline, microphone) is always free.
- After onboarding, Live, Range and Exercises show a "Start your free trial" screen. It states, before the trial starts, how long it lasts, what closes afterwards and the later price (App Review Guideline 3.1.1). Buttons: **Start 14-day free trial**, **Unlock now ($4.99, one time)**, **Restore purchases**.
- The trial is a $0 non-consumable named "14-day Trial", the pattern Guideline 3.1.1 describes for time-based trials of non-subscription apps. Its start is the date Apple signed on that transaction, so reinstalling, a new iPhone or changing the clock doesn't restart it.
- The trial lasts to the end of the 14th day after the start day (at least 14 full days).
- Afterwards, without the unlock, Live, Range and Exercises show a calm "Unlock VoiceMapper" screen. **History and Settings stay open**, so people keep their data, can delete it, and can still find a voice therapist.
- The unlock is a $4.99 non-consumable. It isn't a subscription and never renews.
- If the App Store answers but doesn't offer the trial (for example the in-app purchases aren't approved yet), nobody is locked out: Live, Range and Exercises stay open ("Free trial not available yet" in Settings) until the trial can be started. This happened with 1.0, which went live before its purchases were reviewed; 1.0.1 added the safety net. A network failure doesn't count: then the screen shows as usual with a "check your connection" message.
- Access is checked only at launch and on return to the app, so a session or exercise that's running when the trial ends is never cut short. Strain alerts, the daily cap and sick day mode work the same in the trial as after unlocking.

## Tone rules
No countdown on screen, no "X days left", no reminders or notifications about the trial, no urgency words. The only place the trial date appears is Settings ▸ Purchase ("Free trial, through Dec 27"). `Tools/MappingTests` checks the wording for pressure phrases.

## Code
- `Analysis/Access.swift`: product IDs, trial length, the state rules and the wording (tested in `Tools/MappingTests`, "Access").
- `App/Purchases.swift`: StoreKit 2. Reads `Transaction.currentEntitlements`, listens to `Transaction.updates`, buys and restores (`AppStore.sync()`). Caches the last answer in UserDefaults so the right screen shows at once.
- `UI/AccessView.swift`: the trial and unlock screen, and the `.accessGated(_:)` modifier on the three tabs.
- Debug: `-debugAccess <notStarted|trial|ended|unlocked>` forces a state for simulator screenshots.

## Product IDs
| Reference name | Product ID | Type | Price |
|---|---|---|---|
| 14-day Trial | `com.thrivestorm2.VoiceMapper.trial14` | Non-Consumable | Free ($0.00) |
| Unlock VoiceMapper | `com.thrivestorm2.VoiceMapper.unlock` | Non-Consumable | $4.99 (USD price; App Store sets the other countries) |

## App Store Connect steps
appstoreconnect.apple.com ▸ Apps ▸ VoiceMapper.

**1. Take 1.0 out of review.** On the 1.0 version page, click **Remove from Review**. The page goes back to editable; nothing is lost.

**2. Make the app free.** Left sidebar ▸ **Pricing and Availability** ▸ Price Schedule ▸ edit (pencil or "Add Pricing") ▸ base country United States ▸ price **Free (USD 0.00)** ▸ Next ▸ Confirm. Keep Availability on the six launch countries. The Paid Apps Agreement stays as it is: in-app purchases need it.

**3. Create the trial.** Left sidebar ▸ Monetization ▸ **In-App Purchases** ▸ **+** (or "Create").
- Type: **Non-Consumable**. Reference Name: `14-day Trial`. Product ID: `com.thrivestorm2.VoiceMapper.trial14` (product IDs can never be reused, so copy it exactly). Create.
- Availability: the same six countries.
- Price Schedule: Add Pricing ▸ **Free (USD 0.00)** ▸ Confirm.
- App Store Localization ▸ English (U.S.): Display Name `14-day Trial`, Description `Try every feature free for 14 days.`
- Family Sharing: leave off.
- Review Information: Screenshot (any iPhone screenshot of the "Start your free trial" screen; it's in TestFlight build 58). Review Notes: `Free 14-day trial of all features, per Guideline 3.1.1. Unlock VoiceMapper is the one-time purchase offered after it.`
- Save. Status should read "Ready to Submit".

**4. Create the unlock.** Same place, **+** again.
- Type: **Non-Consumable**. Reference Name: `Unlock VoiceMapper`. Product ID: `com.thrivestorm2.VoiceMapper.unlock`.
- Availability: the six countries. Price Schedule: **USD 4.99** (let App Store Connect set the other countries).
- English (U.S.) Display Name `Unlock VoiceMapper`, Description `Keep every feature. One time, no renewal.` (descriptions max 55 characters)
- Family Sharing: your choice. On lets up to five family members share the unlock; once turned on it can't be turned off.
- Review Information: screenshot of the "Unlock VoiceMapper" screen; notes `One-time unlock of Live, Range and Exercises after the free trial. Not a subscription.`
- Save.

**5. Version 1.0 page.**
- Build: remove 57 and choose **58** (or later).
- Section **In-App Purchases and Subscriptions** ▸ select both items. The first in-app purchases can only be reviewed together with an app version, so this step matters.
- Description: replace with the new text in the release kit (`1-Listing.md`), which mentions the trial and unlock and no longer says "no internet connection".
- App Review Information ▸ Notes: replace with the new text in `3-App-Review-Notes.md`.
- Save, then **Add for Review** ▸ **Submit to App Review**.

**6. App Privacy.** No change: still "Data Not Collected". Apple handles the purchases, and developers aren't responsible for disclosing data Apple collects (Apple's App Privacy details page). The privacy policy now says this.

## Testing in TestFlight
TestFlight purchases are never charged. The trial and unlock work there once both products exist in App Store Connect (status "Ready to Submit" is enough; they needn't be approved). Before then the screen shows, but the buttons say the App Store isn't available. TestFlight remembers a started trial or unlock for your Apple Account, like the real store, so the "trial over" screen is easiest to check in the simulator with `-debugAccess ended`.

## Gifting free access (offer codes)
Offer codes give the one-time unlock free (they work for non-consumables on iOS 16.3+). The app redeems them three ways, all handled: the **Redeem a code** button (trial screen and Settings ▸ Purchase, Apple's own sheet), a redemption link, or the App Store's own Redeem screen. Codes redeemed outside the app arrive on `Transaction.updates` while it runs, and on the next launch or return through `currentEntitlements` (unfinished transactions are finished in `refresh()`).

Codes can only be made once the app is Ready for Distribution and "Unlock VoiceMapper" is **Approved**:
1. Monetization ▸ In-App Purchases ▸ **Unlock VoiceMapper** ▸ Offer Codes ▸ **Create Offer**.
2. Reference name (e.g. `Gift unlock`; can't be changed). Eligibility: tick all three (anyone). Countries: the six launch countries.
3. Choose **Free Offer** ▸ Next ▸ Confirm.
4. Open the offer: **Create Custom Codes** for one shareable code (e.g. `VOICEFRIENDS`, set a redemption limit, optional expiry up to 6 months), or **Create One-Time Use Codes** (500 minimum per batch, expiry up to 6 months, download them as a file).
5. Codes can take up to an hour to work. Each person can redeem an offer once.
Recipients enter the code in VoiceMapper (Redeem a code), or in the App Store app (tap your photo ▸ Redeem Gift Card or Code).
