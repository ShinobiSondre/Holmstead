# Launching Hexlands on Google Play

Everything in the app is ready; these are the steps only you can do (accounts, payments, keys). Roughly in order. Steps 1 and 2 first, as the first Play upload needs them.

---

## 1. Make the release key (Mac, 5 minutes)

This key signs every Hexlands build from now on. Google holds the key that signs what players download ("Play App Signing"); this one is your *upload* key. Keep a backup of the file and password somewhere safe (a password manager); if it's ever lost, Google can reset an upload key, but direct-download updates would need a reinstall.

```bash
cd ~
keytool -genkeypair -v -keystore hexlands-upload.jks -storetype JKS \
  -alias upload -keyalg RSA -keysize 4096 -validity 10000 \
  -dname "CN=Sondre Kristoffer Reinholdtsen, O=Hexlands, C=NO"
# It asks for a password twice: make a long one and save it in your password manager.

base64 -i hexlands-upload.jks | gh secret set UPLOAD_KEYSTORE_BASE64 -R ShinobiSondre/Hexlands
gh secret set UPLOAD_KEYSTORE_PASSWORD -R ShinobiSondre/Hexlands   # paste the password
```

From the next build on, the APK *and* a Play Store bundle (`.aab`) are signed with it. The bundle is attached to each build in the GitHub **Actions** tab (artifact `hexlands-play-<build>`).

> The app's ID changed to `no.sondre.hexlands` and the key changed, so the next APK installs as a **new app** next to the old one. Uninstall the old Hexlands once (names/photos may need entering again).

## 2. Google Play developer account

1. Sign up at <https://play.google.com/console> (one-time fee, ID verification). Choose **personal** account unless you set up a company (enkeltpersonforetak is fine as personal).
2. **Set up a payments profile** (Settings → Payments profile) to sell Hexlands Plus. Google pays out monthly and handles VAT on sales in Norway/EU.
3. Create the app: name *Hexlands* (see the name note at the bottom), default language, **Game**, **Free**.

## 3. First upload (internal testing)

1. Play Console → Testing → **Internal testing** → Create release. Accept **Play App Signing**.
2. Upload `hexlands-play-<build>.aab` from the Actions tab.
3. Testers: add your family's Google account emails. Share the opt-in link; they install from the Play Store. No scan prompts, and updates come through Play.
4. Every later build: upload the new `.aab` the same way (or ask me to automate uploads with a service account; see 6b).

## 4. Hexlands Plus (the in-app purchase)

1. Play Console → Monetize → Products → **In-app products** → Create product.
   - Product ID: **`hexlands_plus`** (exactly this)
   - Name: *Hexlands Plus*. Description: *Board themes, 18 more player colors, the map maker and the shared map library.*
   - Price: e.g. **49 kr** (Google converts for other countries). Activate it.
2. Settings → **License testing**: add your own Google account. Test purchases are then free and marked as tests.
3. Open the Plus page in the app (home screen, top: **Get Plus**) to buy or restore.

## 5. Store listing and policies

Texts are ready in [STORE_LISTING.md](STORE_LISTING.md). You'll also need:

- **Screenshots** (at least 2 phone screenshots; take them in a game). Icon 512×512 and a feature graphic 1024×500 (I can make these if you want).
- **Privacy policy URL**: `https://github.com/ShinobiSondre/hexlands-maps/blob/main/PRIVACY.md` (after step 6a). Put your support email in it first.
- **Data safety form**: no data collected by the developer, except: *App activity → Other user-generated content* (shared maps, optional, public) and *Financial info → Purchase history* (purchase token, to verify Plus when sharing maps). Data is encrypted in transit; users can ask for deletion.
- **Content rating** questionnaire: a board game, no violence beyond cartoon "robbers/barbarians", user-generated content: **yes** (shared map names), with reporting (there's a Report button in the library).
- **Target audience**: 13+ is simplest (avoids the Families policy).
- **Ads**: No ads.

Then promote internal testing → **Closed testing**. New personal accounts must run a closed test with **at least 12 testers for 14 days** before they can publish to Production. Ask friends; after 14 days, apply for production access.

## 6. The map library (shared maps)

### 6a. The public maps repo
1. Create a **public** repo `ShinobiSondre/hexlands-maps` on GitHub.
2. Copy the files from `map-service/repo-template/` into it (`index.json`, `maps/`, `README.md`, `PRIVACY.md`) and push. Add your support email to `PRIVACY.md`.
3. Create a label **report** under Issues → Labels.
4. Make a fine-grained token: GitHub → Settings → Developer settings → Fine-grained tokens → only `hexlands-maps`, permissions **Contents: Read and write**, **Issues: Read and write**.

### 6b. A Google service account (lets the service check purchases)
1. Google Cloud Console → create a project → enable the **Google Play Android Developer API**.
2. IAM → Service accounts → create one → Keys → **Add key → JSON** (download it).
3. Play Console → Users and permissions → **Invite** the service account's email, with access to Hexlands and the permission **View financial data**. (It can take up to a day to start working.)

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
   It prints an address like `https://hexlands-maps.<you>.workers.dev`.
3. GitHub → Hexlands repo → Settings → Secrets and variables → Actions → **Variables** → New: `MAP_API` = that address (no trailing slash).

The next build can share maps. Downloads already work as soon as the repo exists.

**Moderation:** reports arrive as issues in `hexlands-maps` (turn on notifications for that repo). Remove a map by deleting `maps/<id>.json` and its line in `index.json`.

## 7. Before you charge money

- **The name.** There is already a game called *HexLands* on Steam and itch.io. Two games with the same name invites confusion and a takedown request. Consider a different store name (the app can keep everything else). I can rename it everywhere in one go.
- **A quick IP check.** All Catan names and terms are gone from the app. A short consultation with an IP lawyer before launch is still worth it.
- **Sole proprietorship.** Earnings go on your Norwegian tax return; register an enkeltpersonforetak in Brønnøysundregistrene if it grows.
- **iOS**: Plus and the code are ready for the App Store too, but it needs an Apple developer account (yearly fee), App Store Connect product `hexlands_plus`, and a Mac build. Map sharing from iPhone needs one more piece in the map service (App Store receipts).
