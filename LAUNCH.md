# Launching Holmstead on Google Play

Everything in the app is ready; these are the steps only you can do (accounts, payments, keys). Roughly in order. Steps 1 and 2 first, as the first Play upload needs them.

---

## 1. Make the release key (Mac, 5 minutes)

This key signs every Holmstead build from now on. Google holds the key that signs what players download ("Play App Signing"); this one is your *upload* key. Keep a backup of the file and password somewhere safe (a password manager); if it's ever lost, Google can reset an upload key, but direct-download updates would need a reinstall.

```bash
cd ~
keytool -genkeypair -v -keystore holmstead-upload.jks -storetype JKS \
  -alias upload -keyalg RSA -keysize 4096 -validity 10000 \
  -dname "CN=Sondre Kristoffer Reinholdtsen, O=Holmstead, C=NO"
# It asks for a password twice: make a long one and save it in your password manager.

base64 -i holmstead-upload.jks | gh secret set UPLOAD_KEYSTORE_BASE64 -R ShinobiSondre/Hexlands
gh secret set UPLOAD_KEYSTORE_PASSWORD -R ShinobiSondre/Hexlands   # paste the password
```

From the next build on, the APK *and* a Play Store bundle (`.aab`) are signed with it. The bundle is attached to each build in the GitHub **Actions** tab (artifact `holmstead-play-<build>`).

> The app's ID changed to `no.sondre.holmstead` and the key changed, so the next APK installs as a **new app** next to the old one. Uninstall the old Holmstead once (names/photos may need entering again).

## 2. Google Play developer account

1. Sign up at <https://play.google.com/console> (one-time fee, ID verification). Choose **personal** account unless you set up a company (enkeltpersonforetak is fine as personal).
2. **Set up a payments profile** (Settings → Payments profile) to sell Holmstead Plus. Google pays out monthly and handles VAT on sales in Norway/EU.
3. Create the app: name *Holmstead*, default language, **Game**, **Free**.

## 3. First upload (internal testing)

1. Play Console → Testing → **Internal testing** → Create release. Accept **Play App Signing**.
2. Upload `holmstead-play-<build>.aab` from the Actions tab.
3. Testers: add your family's Google account emails. Share the opt-in link; they install from the Play Store. No scan prompts, and updates come through Play.
4. Every later build: upload the new `.aab` the same way (or ask me to automate uploads with a service account; see 6b).

## 4. Holmstead Plus (the in-app purchase)

1. Play Console → Monetize → Products → **In-app products** → Create product.
   - Product ID: **`holmstead_plus`** (exactly this)
   - Name: *Holmstead Plus*. Description: *Board themes, 18 more player colors, the map maker and the shared map library.*
   - Price: e.g. **49 kr** (Google converts for other countries). Activate it.
2. Settings → **License testing**: add your own Google account. Test purchases are then free and marked as tests.
3. Open the Plus page in the app (home screen, top: **Get Plus**) to buy or restore.

## 5. Store listing and policies

Texts are ready in [STORE_LISTING.md](STORE_LISTING.md). You'll also need:

- **Screenshots** (at least 2 phone screenshots; take them in a game). Icon 512×512 and a feature graphic 1024×500 (I can make these if you want).
- **Privacy policy URL**: `https://github.com/ShinobiSondre/holmstead-maps/blob/main/PRIVACY.md` (after step 6a). Put your support email in it first.
- **Data safety form**: no data collected by the developer, except: *App activity → Other user-generated content* (shared maps, optional, public) and *Financial info → Purchase history* (purchase token, to verify Plus when sharing maps). Data is encrypted in transit; users can ask for deletion.
- **Content rating** questionnaire: a board game, no violence beyond cartoon "robbers/barbarians", user-generated content: **yes** (shared map names), with reporting (there's a Report button in the library).
- **Target audience**: 13+ is simplest (avoids the Families policy).
- **Ads**: No ads.

Then promote internal testing → **Closed testing**. New personal accounts must run a closed test with **at least 12 testers for 14 days** before they can publish to Production. Ask friends; after 14 days, apply for production access.

## 6. The Holmstead server (online play + map library)

One free Cloudflare Worker does both. **Online play only needs 6c steps 1–3** (no GitHub token or Google account): do that first to play over the internet. Steps 6a, 6b and the two secrets are for the map library.

### Online play in short
```bash
cd Holmstead/map-service     # in the code repo on the Mac
npx wrangler login           # free Cloudflare account
npx wrangler deploy          # prints https://holmstead.<you>.workers.dev
```
Then GitHub → Holmstead repo → Settings → Secrets and variables → Actions → **Variables** → `MAP_API` = that address. The next build has **Host online / Join with code** working. (The free plan covers about 100,000 requests a day; a game uses a few hundred.)


### 6a. The public maps repo
1. Create a **public** repo `ShinobiSondre/holmstead-maps` on GitHub.
2. Copy the files from `map-service/repo-template/` into it (`index.json`, `maps/`, `README.md`, `PRIVACY.md`) and push. Add your support email to `PRIVACY.md`.
3. Create a label **report** under Issues → Labels.
4. Make a fine-grained token: GitHub → Settings → Developer settings → Fine-grained tokens → only `holmstead-maps`, permissions **Contents: Read and write**, **Issues: Read and write**.

### 6b. A Google service account (lets the service check purchases)
1. Google Cloud Console → create a project → enable the **Google Play Android Developer API**.
2. IAM → Service accounts → create one → Keys → **Add key → JSON** (download it).
3. Play Console → Users and permissions → **Invite** the service account's email, with access to Holmstead and the permission **View financial data**. (It can take up to a day to start working.)

### 6c. The Cloudflare Worker
1. Make a free account at <https://dash.cloudflare.com>.
2. On the Mac:
   ```bash
   cd Hexlands/map-service
   npx wrangler login
   npx wrangler secret put GITHUB_TOKEN            # paste the token from 6a
   npx wrangler secret put GOOGLE_SERVICE_ACCOUNT  # paste the whole JSON file from 6b
   npx wrangler deploy
   ```
   It prints an address like `https://holmstead-maps.<you>.workers.dev`.
3. GitHub → Hexlands repo (the code) → Settings → Secrets and variables → Actions → **Variables** → New: `MAP_API` = that address (no trailing slash).

The next build can share maps. Downloads already work as soon as the repo exists.

**Moderation:** reports arrive as issues in `holmstead-maps` (turn on notifications for that repo). Remove a map by deleting `maps/<id>.json` and its line in `index.json`.

## 7. Before you charge money

- **The name.** Holmstead turned up no other game in web and store searches. Before launch, search it at TMview (tmdn.org/tmview) and Patentstyret, and consider registering it as a trademark once it earns money.
- **A quick IP check.** All Catan names and terms are gone from the app. A short consultation with an IP lawyer before launch is still worth it.
- **Sole proprietorship.** Earnings go on your Norwegian tax return; register an enkeltpersonforetak in Brønnøysundregistrene if it grows.
- **iOS**: Plus and the code are ready for the App Store too, but it needs an Apple developer account (yearly fee), App Store Connect product `holmstead_plus`, and a Mac build. Map sharing from iPhone needs one more piece in the map service (App Store receipts).


## 7. Friends and invite notifications

Friends and invites work as soon as the latest server is deployed (`npx wrangler deploy` in `map-service`). Invites then show up while the app is open. For **notifications when the app is closed**, set up Firebase Cloud Messaging (free):

1. <https://console.firebase.google.com> → **Add project** (you can pick your existing Google Cloud project). Analytics: off.
2. **Add app → Android**. Package name: `no.sondre.holmstead`. Register, then **download `google-services.json`** and send it to Claude (it's not secret; it only says which Firebase project the app uses). Claude adds it to the app.
3. Project settings → **Service accounts** → **Generate new private key** (a JSON file). Keep this one secret. On the Mac:
   ```bash
   cd ~/Downloads/Holmstead-main/map-service     # or wherever the code is
   npx wrangler secret put FCM_SERVICE_ACCOUNT < ~/Downloads/<the-key-file>.json
   npx wrangler deploy
   ```
4. The next build asks for permission to show notifications; invites then arrive even when Holmstead is closed.
