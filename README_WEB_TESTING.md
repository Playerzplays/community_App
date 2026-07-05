# Web test build — setup instructions

## What changed from your original app
Three native-only plugins can't run in a browser at all, so their screens were removed/stubbed:
- `agora_rtc_engine` (live video) + `flutter_svga` (gift animations) → the "Join/Start Live" screen now shows a "not available in web preview" message instead of crashing. Everything else (home feed, live session list/badges, chat-less browsing) still works.
- `flutter_vap_plus` (VAP gift animations) and its service — removed (`vap_player.dart`, `gift_vap_service.dart`).
- `webview_flutter` / `webview_flutter_android` — removed (wasn't actually used anywhere in the code).
- `permission_handler` — removed (was only used by the Agora screen).

Also fixed for web compatibility:
- Replaced `dart:io`/`Platform.isIOS` checks (which don't exist on web) with `kIsWeb` in `main.dart`, `login_screen.dart`, `main_screen.dart`.
- Profile photo upload now reads the picked image as bytes instead of wrapping it in a `dart:io File` (which web can't do).
- Removed the `assets/images/logo.png` reference from `pubspec.yaml` — that file wasn't included in your export, so it would've broken the build. Add it back once you have the art.

**Heads up:** these edits are specific to this web-preview copy. If you already have a separate repo for the real Android/iOS app, don't blindly copy these `kIsWeb` changes back — the original `Platform.isIOS` logic was intentional there (e.g. skipping FCM only on iOS, not skipping it on web since there is no web version of that build).

## Why I couldn't build it for you directly
Building a Flutter web app requires the Flutter SDK, which needs to download engine binaries from Google's servers — my sandbox can't reach those. So instead, I set up a GitHub Actions workflow that builds it automatically using GitHub's own servers (which do have full internet access) every time you push. You just need to push this folder to GitHub — no Flutter install needed on your end either.

## Steps to get your 30 testers a link

1. **Create a new GitHub repo** (public, or private if your GitHub plan supports Pages on private repos).
2. **Push this entire folder** to that repo:
   ```
   git init
   git add .
   git commit -m "Web test build"
   git branch -M main
   git remote add origin https://github.com/<your-username>/<repo-name>.git
   git push -u origin main
   ```
3. In the repo, go to **Settings → Pages**, and under "Build and deployment", set **Source** to **GitHub Actions**.
4. Push (or re-run the workflow from the **Actions** tab) — it'll build and deploy automatically. First run takes a few minutes.
5. Your app will be live at:
   ```
   https://<your-username>.github.io/<repo-name>/
   ```
   Send that link to your 30 testers — they just open it in a mobile browser. Tell them to use **"Add to Home Screen"** (Safari/Chrome share menu) if you want it to feel more like an installed app.

## Known limitations of the web build
- **Live streaming (video)** doesn't work — shows a placeholder message (see above).
- **Push notifications** (Firebase Messaging) are skipped entirely on web — they'd need separate service-worker + VAPID key setup.
- **Backend calls (`kBaseUrl` in `config.dart`)** will only work if your backend's CORS settings allow requests from your `github.io` origin. If you see network errors in the browser console, that's almost certainly CORS — you (or whoever manages the Laravel backend) would need to allow your `https://<username>.github.io` origin.
- Camera/photo picking works via the browser's file picker (no native camera permission dialog).
