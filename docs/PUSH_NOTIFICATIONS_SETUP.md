# Phone notifications: how to switch them on (no billing)

The app can send **real phone notifications**: a message that appears on a locked
phone, even when the app is closed. Firebase's messaging itself is free. What
sends the messages is a small server in the `alerts-server` folder, hosted free
on **Vercel**, so the Firebase project can stay on the no-cost (Spark) plan.

Until the steps below are done the app hides the "Get alerts on this phone" card,
so it is safe to publish the app first.

## What people get

| Who | Told about |
|---|---|
| Pastor and Admin | a leader sent a **ministry report** |
| The leader | their report was **reviewed** (with the Pastor's reply) |
| Admin | someone asked for a **role** or a **ministry position** |
| Elders, or Elders, Deacons and Deaconesses (as the Pastor chose) | the Pastor **shared a prayer request** (never its wording) |
| Finance, Financial Oversight, Pastor, Admin | a **Sunday income form was saved** (who and when, never an amount) |
| Everyone | a new **event**; a new **announcement** (leaders only for a leaders-only one) |

The person who caused a change is not told about their own change.

## Before you start

* **Vercel's free (Hobby) plan is for "personal or non-commercial use" only**
  (Section 4 of its Terms, as read on 29 November 2026). The terms read then did
  not mention churches. This app sells nothing, but read the section yourself and
  be satisfied before using it. Limits can change.
* If Vercel asks for a card for the free plan, stop there.

## Steps

The app (with the `alerts-server` folder) must be on GitHub first.

### 1. Make the Vercel project
1. Go to <https://vercel.com>, sign up for **Hobby** and choose **Continue with
   GitHub**.
2. **Add New -> Project**. When GitHub asks what Vercel may see, choose **Only
   select repositories** and pick only the church app's repository.
3. Import it. Set **Root Directory** to `alerts-server` and **Framework Preset**
   to **Other**, then **Deploy**.
4. Note the address it gives you, like `https://something.vercel.app` (the one
   for *Production*, under **Domains**).

### 2. Make a key that can do only what the server needs
The key is a password for the server. Give it as little power as possible.

1. Open <https://console.cloud.google.com/iam-admin/serviceaccounts> and choose
   the project **kasonde-bbuku**.
2. **Create service account**. Name it `alerts-sender`.
3. Give it exactly these two roles, then **Done**:
   * **Cloud Datastore User** (reads the records and notes what was sent)
   * **Firebase Cloud Messaging API Admin** (sends the alerts)
4. Click the new account -> **Keys -> Add key -> Create new key -> JSON**. A file
   downloads.

> **This file is secret.** It can read and change the church's database. Never put
> it in a chat, an email, WhatsApp or GitHub (the repository is public). Do not
> use the more powerful "Generate new private key" button in Firebase's settings.

### 3. Give the key to Vercel, and only to Vercel
1. In Vercel, open the project -> **Settings -> Environment Variables**.
2. **Name:** `FIREBASE_SERVICE_ACCOUNT`. **Value:** open the downloaded file in
   Notepad, select all, copy, and paste it here.
3. Choose **Production** only, turn on **Sensitive** if offered, and **Save**.
4. Delete the downloaded file, and empty the Recycle Bin.
5. **Deployments -> ... on the newest one -> Redeploy**, so it picks up the key.
6. Open `https://YOUR-ADDRESS.vercel.app/api/notify` in a browser. It must say
   `{"ok":true,"configured":true}`. If it says `false`, the value was not the
   whole file, or is a key for another project.

### 4. Create the Web Push key
Firebase console -> Project settings -> **Cloud Messaging** -> **Web Push
certificates** -> **Generate key pair**. Copy the long **public** key (it usually
starts with `B`). Not the private one.

### 5. Switch the app on
Send Claude the **Vercel address** and the **public Web Push key** (both are safe
to share). They go in `lib/core/push/push_config.dart`:
`pushVapidKey = '...'` and `alertServerUrl = 'https://YOUR-ADDRESS.vercel.app'`
(no slash at the end). Then the app is published again.

### 6. Turn alerts on, and test with two phones
Each person turns alerts on **per phone or browser**: **Notifications (the bell) ->
Turn on alerts**, then **Allow** in the browser's prompt. Signing out turns alerts
off for that phone, so the next person to use it does not get your alerts.

On an **iPhone**, alerts work only when the app has been added to the Home Screen
(Share -> Add to Home Screen) and opened from there. Android Chrome works in the
browser or when installed.

Test with two people, because nobody is told about their own change: one posts an
announcement, and the other's phone should show it with the app closed.

## If something goes wrong

* **If the key may have leaked:** Google Cloud console -> Service accounts ->
  `alerts-sender` -> **Keys** -> delete it, make a new one, and put that in Vercel.
* **No alerts arrive:** check the address in step 3.6, then look at the project's
  **Logs** in Vercel. Each request writes one line saying how many were sent.

## Limits of this way of doing it

* The app asks the server to send **after** it has saved. If the phone loses its
  connection or is closed in that moment, that one alert is missed. The news is
  still in the app and in the bell.
* An alert can only be asked for within 15 minutes of the thing happening, and is
  sent once. A person's role requests alert the Admin at most once an hour.
* Vercel publishes the server again whenever `main` changes on GitHub, so anyone
  who can change `main` can change the program that uses the key. Keep the GitHub
  account safe (two-step sign-in).
* Not included yet: choosing which kinds of alert you want.

## Pledge reminders (a daily job)

Members are reminded a week and three days before a pledge falls due. Vercel runs
`/api/reminders` once a day at 04:00 UTC (06:00 in Zambia), set in
`alerts-server/vercel.json`. It does nothing until you give Vercel a secret, so that
only Vercel's own scheduler can start it:

1. In Vercel open the alerts project, then **Settings -> Environment Variables**.
2. Add a variable named `CRON_SECRET` whose value is a long random text (16 or more
   letters and numbers). Choose **Production**, then **Save**.
3. Go to **Deployments**, open the latest one, and choose **Redeploy** so it picks
   the new value up.
4. To check, open the project's **Settings -> Cron Jobs**: `/api/reminders` should be
   listed. **Run** there starts it at once; the day's record (`push_sent`, named
   `pledge_reminders_<date>`) shows how many members were reminded.

The job runs once per day, and each reminder is sent once per pledge, so running it
twice does no harm.

## How it works (for whoever maintains it)

* `web/firebase-messaging-sw.js` is the background worker that shows notifications.
* A phone that turned alerts on is listed in `push_tokens/{address}` with the
  person's id. People can only add, move and remove their own entries (see
  `firestore.rules`). Phones that no longer exist are removed automatically.
* After saving, the app sends only `{type, id}` and the person's sign-in token to
  `/api/notify` (`lib/core/push/alert_sender.dart`).
* The server checks the sign-in, reads that record, and checks that this person
  may announce it and that it is recent (`alerts-server/lib/events.js`). It chooses
  the people (`recipients.js`) and the words (`messages.js`) from the database, so
  the app cannot send its own text or choose who gets it. `push_sent/{name}`
  records what has gone; the app has no access to it.
* Checks: `cd alerts-server && npm test`. To try it with the real app against the
  Firebase emulators, see the top of `alerts-server/emulator/local-server.js`.
