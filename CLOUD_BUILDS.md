# Building Hexlands from the browser

## Every day

1. Open the repository on GitHub, press **Code -> Codespaces -> Open** (the first
   time: **Create codespace on main**). It takes a few minutes the first time.
2. Edit the code. To try it, run the task **Preview in the browser (hot reload)**
   (Terminal -> Run Task). The game opens in a browser tab; press `r` in the
   terminal to reload after a change. Bluetooth does not work in the browser,
   so test with "pass one phone around".
3. When it works, commit and push to `main` (the Source Control panel, or
   `git commit -am "what changed" && git push`).
4. GitHub builds the app: the **Actions** tab shows it running (about 10
   minutes). It runs the tests first; if one fails, there is no new APK.
5. On the phone, open the repository's **Releases** (or the Latest release on
   the main page) and download `hexlands-build-N.apk`. Open it to install.

## Once: keep updates installing over the old app

Android only updates an app when the new APK is signed with the same key.
Your Mac builds use the key in `~/.android/debug.keystore`. Store that key in
GitHub so the cloud uses it too:

- With the GitHub CLI on the Mac:
  `base64 -i ~/.android/debug.keystore | gh secret set DEBUG_KEYSTORE_BASE64`
- Or by hand: run `base64 -i ~/.android/debug.keystore | pbcopy` on the Mac, then
  on GitHub open **Settings -> Secrets and variables -> Actions -> New
  repository secret**, name it `DEBUG_KEYSTORE_BASE64` and paste.

Without it the cloud APK has a different key: uninstall the old Hexlands
first, which also removes saved games on that phone.
