# Feedback and optional store reviews

Implemented on 19 December 2026 in English and Romanian. The API and privacy page went live on 20 December 2026. Awaiting device checks and app release.

## Private messages

Open **Settings → Send feedback** or **Setări → Trimite feedback**. Choose Idea, Problem or Other, write up to 2,000 characters and optionally add an email address for a reply. No account is needed.

- The form posts only the category, message and optional reply address to `POST /v1/feedback`. Enfold does not prefill a sign-in email, attach care records, send diagnostics or share messages with a partner.
- The API validates the fields and uses the existing mail service to send plain text to the support inbox. It sends no auto-reply and stores no feedback in the app database. The development mail logger is disabled for these messages. Redis limits submissions to five per IP and 100 overall per hour.
- Keep the form open to retry or copy a message if delivery fails. Leaving the form discards the draft. There is no background queue. A timeout can leave delivery uncertain.

## Reviews

**Rate Enfold** / **Evaluează Enfold** opens the [App Store review page](https://apps.apple.com/app/id6811765288?action=write-review) or the [Google Play listing](https://play.google.com/store/apps/details?id=baby.enfold.app). This link works independently of the prompt preference and feedback form. Enfold neither asks for a rating in its own UI nor checks what someone wrote.

**Review requests** / **Solicitări de evaluare** starts on and can be turned off per device. Automatic requests use [StoreKit](https://developer.apple.com/documentation/storekit/appstore/requestreview%28in%3A%29-1q8qs/) and [Play In-App Review](https://developer.android.com/guide/playcore/in-app-review/kotlin-java).

- Count seven distinct days of opening or resuming a store release. Keep a capped count and last counted date in device secure storage. Skip the first onboarding session for requests.
- After viewing Trends with entries, switch back to List and pause for three seconds. Navigation, touch, backgrounding, a sheet or a shortcut cancels the opportunity. Check for active writes, Undo, an update notice and running timers for any baby. Check again after Play prepares the request.
- Allow at most one attempt per app version with a minimum 180-day interval. Record the version and time before asking the store. A successful manual link visit also starts this wait. The store decides whether to display anything. A suppressed request remains silent.

## Release checks

- [ ] The endpoint is live with the support mail provider configured. Verify delivery through an approved test inbox, with and without a reply address. Check the recipient, Romanian accents and reply behavior. Verify rate limits, offline retry and a timeout.
- [ ] Check the privacy page and both store disclosures for the optional message and email address. Confirm that no care data is attached.
- [ ] On iPhone and Android, open the manual review link in both languages and verify that the switch survives a restart. No real review needs to be submitted.
- [ ] Use a development StoreKit test and a Play internal test account to exercise the native bridges. The normal release checks exclude debug and TestFlight installs. Test navigation during Play preparation and a sibling’s running timer.
- [ ] Verify public availability on both stores before moving this item to Shipped.
