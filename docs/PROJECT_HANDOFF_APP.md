# FiWi Flutter Companion App — Project Handoff

**Last consolidated:** 2026-12-14  
**Repository:** `nicheTV/fiwi-wifi-app`  
**Branch:** `main`  
**Primary source:** `lib/main.dart`  
**Purpose:** Preserve app direction, implemented behavior, design decisions, daemon contract, and pending work across chat handoffs.

> This document separates current source behavior from approved design direction and future work. Do not assume a proposed feature is already implemented.

## 1. Product role and experience

FiWi is a cellular-backed Wi-Fi gateway product. The phone app is a companion interface for the GL.iNet gateway; it is **not** the phone's VPN client and does not run the SSH/tun2socks engine.

Product phrase: **“Customers use FiWi. You manage FiWi.”**

The customer experience should feel simple, polished and plug-and-play. Technical configuration and diagnostics belong in the protected owner-only Dev Area.

The user wants continuity with the existing app structure and working functionality. Do not disrupt the existing loader, encrypted `.folder` compatibility, or current dashboard without a specific reason.

## 2. Repository and current implementation

- Repository: `nicheTV/fiwi-wifi-app`.
- Main Flutter file: `lib/main.dart`.
- README currently contains only a short project description.
- Current source was inspected at commit `715fbfdd32f4b843a83f6affdf259ac6f0657bca` during this handoff.
- Earlier app commits recorded in project history include `b4dae16` (encrypted-folder loader repair) and `aa3826a` (simplified customer dashboard); later connection-method schema work was also committed. The current inspected main.dart includes that schema.
- GitHub Actions app build was still running at one earlier checkpoint; do not report success without checking the latest workflow run.

The app currently uses Flutter packages including cryptography, file_picker, http, path_provider, share_plus and shared_preferences.

## 3. Customer dashboard — product requirements

Customer-facing content:
- Present the network/product as **FiWi Cellular**.
- Show a clear connection state and cellular signal visualization.
- Keep the ordinary experience automatic and uncluttered.
- User has now explicitly requested actual dBm and richer graphical LTE signal indicators when real readings are available.
- Hide SIM identity, actual carrier identity, server names/numbers/addresses, SSH/CDN/proxy/payload/tunnel terminology, and technical internals.
- No customer Start/Stop controls.
- No customer manual node rotation/switch-node controls.
- No raw technical logs or internal server configuration.
- Do not present fake radio signal values as real measurements.

The app currently polls `GET http://192.168.8.1:8080/api/status` every three seconds while in the foreground, and stops polling when backgrounded. It fetches again on resume.

Current UI uses a dark background with emerald/teal accent (`#00E5A8`), cards and signal bars. It displays the FiWi connection state and a FiWi Cellular card.

Current app source has default fallbacks:
- `signal_bars` default 3
- `signal_dbm` default -88
- `network_type` default LTE
- `carrier` default Fiwi Signal

**Important UI/data issue:** these defaults can make unavailable telemetry appear like a healthy real signal. Change the data model/UI in a coordinated future update so missing/unsupported radio metrics are explicitly unavailable, rather than inventing 3 bars or -88 dBm. This is particularly important with the current TCL RNDIS modem.

## 4. New visual design decisions (approved direction)

### 4.1 Actual AR750 Creta GLB model

The user supplied the actual AR750 Creta GLB. The approved treatment is:
- Use the supplied GLB as a real interactive 3D model, replacing the temporary CustomPainter approximation.
- Place it prominently in the upper-right of the Home header; do not put it in a tile, card, border, gradient panel, or decorative container.
- Show **AR750 Creta** directly below the model.
- Do not add FiWi branding to the router casing.
- Do not add a GL.iNet brand label or GL.iNet product name in the app UI. Remove baked-in wordmark texture where feasible without damaging the model.
- Use a gentle continuous idle rotation. Manual touch/drag must take priority; idle rotation resumes after release.
- Keep the model responsive and sized for the phone dashboard.
- Preserve the existing connection engine, dashboard status content, navigation, Cellular page, protected Dev Area, encrypted-folder workflow, and splash screen.

This is an approved design requirement. The exact GLB renderer, asset path, and implementation status are recorded in the latest dated handoff section below.
  
### 4.2 Animated splash screen

Current splash screen:
- `AnimatedSplashScreen` uses a 1600 ms AnimationController for fade and scale.
- Timer transitions to dashboard after 2400 ms.
- Center icon is `wifi_tethering_rounded`, with FiWi Wi-Fi branding and “For Us Many Ones”.
- Dark background with emerald radial gradient.

User wants the splash to remain visible slightly longer and include a more distinctive full-screen ripple animation:
- Start with a central pulse, like a pebble dropping into water.
- Concentric Wi-Fi/ripple rings expand outward from the center.
- Ripple effect should travel across the whole screen, not remain confined to a small icon.
- Premium, smooth motion with subtle light/depth.
- Logo/branding remains clear and central.
- Target roughly 2–3 seconds of animation, with transition timing coordinated to app initialization. Do not add a long artificial delay if startup is already ready.
- Respect reduced-motion/accessibility preferences where practical.

This is a design decision for future implementation; current splash does not yet include the full-screen expanding ripple.

### 4.3 Overall visual language

- Existing app uses deep near-black/navy surfaces and emerald/teal accent.
- Keep the UI premium, modern and legible.
- Signal bars should have a polished graphical appearance.
- Use subtle motion rather than distracting constant animation.
- Keep ordinary customer dashboard uncluttered.

## 5. Activity Log and technical Dev Area logs

User explicitly wants logs to enrich the customer experience, but separated by audience:

### Customer Activity Log
Move friendly information/activity history out of the Dev Area and into the ordinary customer app experience.

Examples of suitable customer events:
- FiWi device connected.
- Connection established.
- Connection restored.
- Connection checking.
- Configuration updated.
- Service temporarily unavailable.

These should be sanitized and understandable. Never expose proxy/server addresses, SSH details, credentials, payloads, CDN names, internal tunnel names, raw error strings or other implementation details.

### Dev Area technical log
Keep the technical debug log in the protected Dev Area, with the detail needed for troubleshooting.

### Clear Logs
Add a clearly visible **Clear Logs** action in the appropriate log views. User asked for an explicit button.

The user has accepted the daemon's existing log memory behavior: it stores at most 100 entries and drops the oldest when full. No 24-hour retention update is wanted or necessary for this bounded in-memory daemon log.

Current source state:
- Dashboard receives raw daemon `logs` from `/api/status` into `_rawLogs`.
- `_rawLogs` is passed to `DevBuilderScreen(initialLogs: _rawLogs)`.
- There is not yet a confirmed customer Activity Log implementation in the inspected source.
- The daemon API currently has no clear-logs endpoint.
- If Clear Logs is to clear the daemon's underlying history, coordinate a minimal daemon endpoint and app action. Do not implement a separate unbounded persistent log store.
- Do not add 24-hour retention or other log lifecycle machinery.

## 6. Protected Dev Area

- Owner-only area within the same app.
- Entry is hidden behind five taps on the FiWi dashboard heading.
- Access protected by Dev PIN.
- PIN can be compiled into APK using GitHub Actions secret `DEV_PIN`; otherwise first-run setup stores a PIN using SharedPreferences.
- Dev Area is for owner troubleshooting, technical logs, configuration folder building/editing and delivery.
- Keep it separate from the simple customer UI.
- Preserve existing profile editor and local encrypted folder import/export/share workflow.
- User wants inspect/confirm before editing (“chat mode”) and wants minimal changes that do not disrupt current layout or site/app structure.

Security note: a locally stored PIN or compile-time PIN is a practical UI gate, not a hardened authentication boundary. Do not represent it as strong device security. Avoid overengineering; retain practical security expectations.

## 7. Encrypted .folder format and profile schema

The Flutter app encrypts/decrypts the same AES-GCM folder format as the Go daemon. This compatibility is critical.

Folder structure:
- `folder_name`
- `expires_at`
- `auto_start`
- `profiles` array

Profile fields:
- `name`
- `proxy_host`
- `proxy_port`
- `connection_method`
- legacy `use_tls`
- `sni`
- `payload`
- `ssh_host`
- `ssh_port`
- `ssh_user`
- `ssh_pass`

Connection method dropdown currently supports:
- `http_upgrade`: “HTTP Payload → 101 Upgrade → SSH”
- `tls_http_upgrade`: “TLS/SNI → HTTP Upgrade → SSH”
- `tls_direct`: “TLS/SNI → Direct SSH”

Backward compatibility:
- If `connection_method` is absent, infer from legacy `use_tls`.
- `use_tls=true` maps to `tls_http_upgrade`; otherwise `http_upgrade`.
- `tls_direct` does not require an HTTP payload.
- HTTP methods require a payload.
- TLS SNI field is editable for TLS methods.
- Current production/intended profile method remains `http_upgrade`, with ISP/CDN proxy first, configured payload, HTTP 101 upgrade, then SSH. No SNI for current profile set.

Keep the existing AES-GCM package format and shared app/daemon compatibility. Do not change the key/format without a coordinated migration. Never put plaintext config credentials in public repositories.

The app supports local `.folder` file selection/import and push to router `POST /api/upload`. Preserve offline/local file import/export/share as a fallback; do not remove it when adding future hosted distribution.

## 8. Router API contract

Default router:
- Host: `192.168.8.1`
- Port: `8080`
- URL helper: `http://192.168.8.1:8080`

Current calls:
- `GET /api/status`: polls daemon state, logs and signal fields.
- `POST /api/upload`: sends encrypted `.folder` text to gateway.
- `GET /api/control?action=...`: current source has a helper for start/stop/rotate, but customer dashboard must not expose these technical controls. Dev Area may use owner-only controls where required.

Current status response includes daemon state plus:
- `signal_bars`
- `signal_dbm`
- `network_type`
- `carrier`

Future signal response should distinguish:
- real QMI radio readings,
- actual LinkZone management-API readings (if discovered),
- connectivity-only quality indicator,
- unavailable radio measurement.

Do not use a connectivity score as if it were cellular RSRP/dBm.

## 9. Remote configuration update direction — planned, not implemented

Agreed broad direction:
- One shared configuration collection for all clients; no device assignments.
- Encrypted `.folder` package hosted in the GitHub repository.
- App checks for an available package, downloads it, stages it, validates/decrypts it, and presents one clear customer action: **Apply FiWi Update**.
- Phone then transfers the encrypted package to gateway; gateway replaces active folder and reconnects.
- User's own app receives the same shared update.
- No personal GitHub token embedded in APK.
- Public repository can serve encrypted packages over HTTPS; private-repo authentication is a separate concern.
- Preserve local/offline `.folder` import/export/share fallback.
- No multiple encryption layers, per-device assignments, elaborate PKI, or unnecessarily complex updater.
- Do not implement remote updater until connection schema, package workflow and deployment are settled.

Gateway repository currently has `configs/README.md` and `configs/manifest.json`, but no production package was published at last recorded checkpoint (version 0 / not published / null package file).

## 10. Current app implementation notes and known issues

From inspected `lib/main.dart`:
- `MaterialApp` theme is dark with teal seed color.
- Splash uses fade/scale and 2400 ms transition timer.
- Dashboard polls status every 3 seconds while foregrounded.
- Router offline state is shown when HTTP request fails.
- Secret five-tap gesture opens Dev PIN flow.
- Folder picker reads selected file, decrypts it locally to validate, then posts encrypted content to router.
- Customer dashboard has a FiWi Cellular card and simple 4-bar widget.
- Raw logs are retained in `_rawLogs` and passed to Dev Area.
- Current signal fallback values must be corrected when source-aware signal reporting is implemented.
- Current customer dashboard source should be inspected further before moving widgets or changing layout; preserve existing behavior and IDs/structure as appropriate.

## 11. Current gateway context relevant to app

The AR750 runs Go daemon `nicheTV/fiwi-wifi-device`:
- OpenWrt 24.10.5, GL-AR750 Creta, MIPS 24Kc soft-float.
- Current upstream: TCL LINKZONE MW45AF-2ALDUS1-1 via USB RNDIS, interface `usb0`, gateway `192.168.1.1`.
- LinkZone local HTTP UI is reachable at `http://192.168.1.1/`.
- Its JavaScript exposes SDK calls including `SDK.Network.GetNetworkInfo()`, `SDK.System.GetSystemStatus()`, `SDK.SIM.GetSimStatus()`, and `SDK.Connection.GetConnectionState()`.
- Need inspect its SDK implementation for actual LTE metrics; no signal API confirmed yet.
- Current daemon QMI signal command expects `/dev/cdc-wdm0`, which the TCL RNDIS presentation does not expose.
- Preserve QMI path for future direct USB QMI modem hardware.
- The gateway's in-memory logs are capped at 100; user accepted that and declined 24-hour retention changes.

## 12. Next work — in priority order

1. Finish LinkZone SDK discovery on router side; identify local API calls and whether numerical LTE metrics are exposed. Do not issue modem configuration changes.
2. Agree on a source-aware signal contract between daemon and app; remove fabricated default dBm/bars.
3. Implement customer Activity Log using sanitized event mapping; retain technical log in Dev Area.
4. Add Clear Logs action with a minimal gateway endpoint if it must clear daemon history; retain existing 100-entry cap and no 24-hour retention.
5. Implement premium splash ripple animation across the whole screen.
6. Add lightweight interactive 3D GL-AR750 model with FiWi logo at top-right; support finger drag rotation.
7. Continue remote configuration updater only after package/deployment workflow is settled.
8. Verify Android build after changes; never claim CI/build success without checking.

## 13. Handoff rules

- Preserve current app structure and encrypted folder compatibility.
- Do not move technical diagnostics into the customer view.
- Do not expose customer-facing server/proxy/SSH/payload details.
- No customer Start/Stop or manual rotation.
- Do not fake dBm or radio signal readings.
- Keep changes incremental and inspect-first.
- The app is the gateway companion, not the VPN engine.
- The two repositories must remain compatible on `.folder` schema and API contract.


---

## 14. Latest UI handoff — GLB router model (2026-12-14)

**User-approved design update; source implementation is committed on the working branch, with the binary model asset still pending.**

The user supplied the actual router model as `eabac0bd-22b8-4d7c-9216-3ab355a323bf.glb` in the 2026-12-14 chat. The file is present in that chat's runtime at `/mnt/data/eabac0bd-22b8-4d7c-9216-3ab355a323bf.glb`; do not assume this runtime path persists into a future chat. GLB header was verified: glTF 2.0, declared binary length 2,045,588 bytes. The earlier inspection summary reported 7,599 vertices, 10,886 triangles, one mesh, one material, and a 1024×1024 texture. Reinspect the uploaded file before relying on geometry/orientation details.

### Approved appearance and placement
- Replace the temporary custom-painted router widget with the user's supplied GLB model.
- Do **not** show a surrounding tile/card/container, border, gradient panel, or decorative frame around the model.
- Remove all GL.iNet name/wordmark branding from the displayed model/UI treatment where feasible; do not add a GL.iNet label.
- Place the model in the **upper-right corner** of the Home dashboard, integrated into the existing layout rather than inside a separate tile.
- Make it clearly visible and **not too small**; give it a prominent but balanced footprint.
- Place the exact label **“AR750 Creta”** directly below the model.
- Do not add a FiWi logo to the router casing unless the user later asks for it.
- Preserve the existing Home dashboard, navigation, connection status, cellular page, Dev Area, and splash behavior unless a specific approved change requires otherwise.

### Approved interaction
- Start a gentle, continuous **automatic idle spin** when the dashboard/model appears; user believes the supplied model may already have auto-spin, but the prior inspection summary said the GLB contained no embedded animations. Verify the GLB animation channels before deciding. If there is no embedded rotation animation, implement idle rotation in Flutter.
- On touch/drag, pause or yield to manual interaction so the user can rotate the model.
- After the user releases the drag, smoothly resume automatic idle rotation.
- Keep the model responsive and smooth; avoid excessively fast rotation.
- User has approved this direction and replied “Ok”; proceed with integration without asking again about these already-approved design details.

### Technical implementation notes
- Current app source at the last inspection still uses `lib/router_3d_model.dart`, a CustomPainter approximation inside a 224 px decorated container. It is not the supplied GLB and has no auto-spin. Replace this widget rather than layering the GLB on top.
- Last inspected `pubspec.yaml` had no 3D rendering dependency. Inspect available Flutter-compatible GLB rendering packages and select a maintained, Android-compatible option before editing dependencies. Keep dependencies/assets lean.
- Add the GLB under a clear app asset path (for example `assets/models/ar750_creta.glb`) and register it in `pubspec.yaml`.
- Verify model orientation and scale from the actual mesh bounds; earlier reported dimensions were model-space values and not physical measurements. Do not label those as centimetres/millimetres.
- Keep all router daemon, tunnel, API, encrypted-folder, and OpenWrt configuration untouched. This is a Flutter presentation-only change.
- Inspect current dashboard layout before editing. Do not remove or move unrelated dashboard components.
- Build and verify a new Android release APK through the existing GitHub Actions workflow. Do not claim build success until the workflow and artifact are checked.

### Current checkpoint / next action
The GLB file has been re-uploaded in the current chat and is accessible to tools. The optimized copy is available at `/mnt/data/ar750_creta.glb`. Source changes are committed on `feature/ar750-creta-glb`; add the optimized file at `assets/models/ar750_creta.glb`, then merge to `main`, run GitHub Actions, and test the APK on Android. The previous successful APK was built from commit `8a9b65d629ad10bf7f32570d5603bedc57bf94cf` (workflow run `49151046294`); this is the baseline, not the current GLB implementation.


## 15. GLB integration implementation checkpoint (2026-12-14)

### Confirmed source inspection
- The re-uploaded GLB is valid glTF 2.0.
- The supplied scene contains no embedded animation channels. Idle rotation is therefore handled by the model viewer, not by an animation embedded in the GLB.
- The source mesh has 7,599 vertices and 10,886 triangles.
- A mobile-optimized copy was prepared from the supplied model (231,548 bytes). The mesh remains intact; the texture atlas was reduced to 256×256 for the small dashboard display and the prominent underside manufacturer wordmark was retouched. The optimized file is available in the active chat runtime as `/mnt/data/ar750_creta.glb`. It has not yet been committed to the repository.
- Do not claim that the optimized model has been added to the repository until the binary asset is present at `assets/models/ar750_creta.glb`.

### Approved implementation approach
- Use `model_viewer_plus: ^1.10.0`, a Flutter GLB/GLTF viewer using the model-viewer interaction model.
- `Router3DModel` is a transparent, unframed viewer with camera drag controls, no zoom/pan, an 8-degree-per-second idle spin, and a 900 ms idle delay after interaction.
- The exact label `AR750 Creta` sits immediately below the model.
- The Home header is a responsive row: FiWi heading on the left, prominent model on the right.
- The viewer package requires Dart 3.10+ and Android minSdk 24; the app workflow is updated to set minSdk 24 after generating the Android wrapper.

### Current branch status
- Working branch: `feature/ar750-creta-glb`.
- Source edits are committed on that branch; latest branch head before this handoff refresh was `8730dab87c1b1f6d406d0e1235bb6bc15e6a934f`. Do not fast-forward or merge to `main` until the actual model file is present at `assets/models/ar750_creta.glb`.
- Build verification and APK artifact are pending. The app must be built and the model checked on an Android device before marking this feature complete.


---

## 16. GLB integration merged to main (2026-12-15)

This section supersedes the pending-asset / unmerged-branch status recorded in sections 14 and 15.

- The optimized model is committed at `assets/models/ar750_creta.glb` on `main`.
- GitHub reports the file's decoded binary size as 231,548 bytes; its GLB header is glTF v2 and declares the same 231,548-byte length.
- Git blob SHA: `c8d1091afcfe08cefed0e78a4f65fe19ac9704bc`.
- The integration was merged through PR #1: https://github.com/nicheTV/fiwi-wifi-app/pull/1
- Merge commit: `1b187871bc7f916f3ff40ba55e151ff44fe5fccc`.
- The merged source includes `model_viewer_plus: ^1.10.0`, `lib/router_3d_model.dart`, the Home header placement, transparent viewer, camera drag controls, 8-degree-per-second idle spin, 900 ms idle delay, and the label `AR750 Creta`.
- Android build workflow run #28 is running: https://github.com/nicheTV/fiwi-wifi-app/actions/runs/49428502505
- Build, APK artifact retrieval, and physical Android testing remain pending. Do not mark the feature fully verified until those checks are complete.


---

## 17. Next execution plan — finish GLB UI, then verify folder workflows (2026-12-15)

This section records the user's explicit task order and supersedes any earlier priority list that would start import/updater work before the current 3D model UI is finished.

### Current build status — do not call the app build green

- GLB integration is merged to main through PR #1, merge commit 1b187871bc7f916f3ff40ba55e151ff44fe5fccc.
- APK workflow run #28 failed: https://github.com/nicheTV/fiwi-wifi-app/actions/runs/49428502505
- APK workflow run #29 also failed: https://github.com/nicheTV/fiwi-wifi-app/actions/runs/49428580072
- Both failed runs were inspected: #28 and #29 fail at Gradle task :webview_flutter_android:lintVitalAnalyzeRelease. Android Lint crashes while analyzing AndroidWebkitLibrary.g.kt with an internal NoSuchMethodError involving java.util.List.removeLast() and JavaDocParser.parseDataItem. This is an Android Lint/toolchain compatibility failure, not a Flutter/Dart compile error and not the earlier suspected Maven Central HTTP 429 issue. Diagnose the generated Android Gradle Plugin / lint / Kotlin toolchain versions before changing app source.
- The previous successful APK is only a baseline and does not verify the merged GLB version.
- The GLB is committed at assets/models/ar750_creta.glb; the 3D viewer source is lib/router_3d_model.dart.

### Immediate phase — finish and verify the 3D model UI

1. Inspect the current Home header layout and the actual rendered model sizing/position.
2. Finish any remaining user-requested visual adjustments to the model/header. Preserve the approved no-card/no-tile treatment, prominent upper-right placement, and exact label “AR750 Creta”.
3. Confirm drag interaction and gentle idle rotation behave as intended. The current widget uses model_viewer_plus, cameraControls: true, autoRotate: true, autoRotateDelay: 900, and rotationPerSecond: '8deg'; inspect the effect of touchAction: TouchAction.none if manual drag does not work on device.
4. Diagnose the latest failed workflow from its job logs. If it is only a transient Maven Central 429, use a controlled retry; do not make unrelated dependency/source changes.
5. Produce a successful APK artifact and test the GLB layout/interactions on the user's Android device. Do not mark the 3D work complete based on a merged PR alone.

### Next phase — start immediately after 3D UI is finished

The user explicitly wants the next work to be the app's local configuration import/export and encrypted folder integration tests, before expanding the hosted updater.

**Existing implementation to verify, not assume complete:**
- AES-GCM .folder encrypt/decrypt compatibility in FolderCrypto.
- Local encrypted .folder selection/import and transfer to router POST /api/upload.
- Profile JSON import/export and single/batch validation work previously committed (including commit 6fb063e in the app history); inspect the current main source before relying on that feature or claiming it is present.
- The current inspected main.dart includes the ServerProfile, DecryptedFolderData, and FolderCrypto model/crypto code. Practical end-to-end testing remains outstanding.

**Test sequence:**
1. Import one valid JSON profile.
2. Import multiple valid profiles as one batch.
3. Confirm malformed/invalid profile data is rejected without partially applying the batch.
4. Export profiles and re-import them; verify fields survive round-trip, including connection_method, legacy use_tls, SNI and payload rules.
5. Import an encrypted .folder; decrypt locally and verify folder name, expiry, auto-start and all profiles.
6. Export/re-import a .folder and verify AES-GCM compatibility with the Go daemon.
7. Upload the package to a test router and confirm daemon status/profile count/active profile.
8. Test connection using an imported profile and confirm profile rotation behavior.
9. Test corrupt package rejection and replacement of an existing package without losing the known-good configuration.
10. Verify the app presents the daemon's EXPIRED state and does not imply the package is active.

Keep tests controlled; do not replace a live router's working active.folder until a backup/rollback path and test target are confirmed.

### After local import/export verification — shared folder update workflow

- Inspect the existing gateway configs/README.md and configs/manifest.json before extending them.
- Complete the shared hosted package flow: check for update, download encrypted package, validate/decrypt, stage, show one explicit “Apply FiWi Update” action, then upload to router.
- Preserve local/offline import/export as fallback.
- No personal GitHub token embedded in the APK.
- Test staging, failed download, invalid package, apply, daemon reload, and rollback behavior.
- Keep package term/expiry semantics aligned with the daemon: 3- or 6-month package expiry is carried in the package; replacing a corrupt config must not reset or extend the original expiry. A new subscription issues a new package.
- Verify app UI reflects daemon EXPIRED and other package states based on the actual API response. Do not treat UI-only expiry as enforcement; the daemon is authoritative.

### Handoff rule

Do not start the folder integration phase until the GLB UI adjustments are finished, the APK build is green, and the 3D view has been checked on Android. Once those are complete, go directly into the import/export test sequence above rather than returning to unrelated feature work.


### Build failure investigation update (2026-12-15)

Both GLB-era release builds (#28 and #29) fail in the same Android lint task:
- Task: :webview_flutter_android:lintVitalAnalyzeRelease
- Failure: “Unexpected failure during lint analysis” while analyzing AndroidWebkitLibrary.g.kt.
- Root exception includes NoSuchMethodError involving java.util.List.removeLast() and JavaDocParser.parseDataItem.
- This points to an Android Lint / Kotlin analysis toolchain incompatibility in the webview_flutter_android dependency path (used by the GLB model-viewer integration), not a Dart source compilation failure.
- The previous Maven Central HTTP 429 diagnosis was not the cause of these two specific failed runs. Do not repeat that diagnosis for runs #28/#29.
- Next diagnostic step: inspect build-apk.yml and the generated Android Gradle Plugin, Gradle wrapper, JDK and lint versions; resolve the lint/toolchain mismatch with the smallest reproducible build configuration change. Avoid changing app source or disabling all lint checks without evidence.


- First controlled toolchain adjustment: build workflow commit b89d3e99851c6d83780f3432402636bb3cd2de9d changes the CI JDK from 17 to 21. This targets the observed List.removeLast() runtime mismatch; it is a diagnostic fix, not yet confirmed until a new APK workflow completes successfully.


### Installed-device result — GLB model fails to display (2026-12-15)

- User confirms APK workflow #32 is green and the APK is installed.
- On device, the expected router model is replaced by the Android broken-image/error graphic and the text “image”.
- Tapping/encountering the embedded viewer shows: `Web page not available`, URL `http://127.0.0.1:35885/`, `net::ERR_CACHE_MISS`.
- The GLB is present in the repository at `assets/models/ar750_creta.glb` (231,548 bytes), and `pubspec.yaml` declares `assets/models/`. The viewer source path matches that asset path.
- CI workflow generates Android project files, enables `android:usesCleartextTraffic="true"`, and sets minSdk 24. The local HTTP viewer requirement is therefore intentionally configured in the build workflow; verify the final installed APK manifest if symptoms suggest otherwise.
- Current code uses `model_viewer_plus: ^1.10.0`, which renders Google's model-viewer web component inside Android WebView and serves bundled assets through a local HTTP proxy. A localhost URL is expected; the reported cache-miss is not proof of a corrupt GLB.
- Package documentation warns that older Android System WebView / browser implementations may not support model-viewer features and can show a blank/broken viewer. The user's Android 10-era Galaxy S8 makes WebView/Chrome version a priority diagnostic, but this is not yet confirmed as the cause.
- Current widget sets `cameraControls: true` together with `touchAction: TouchAction.none`. Revisit this after rendering works: `touchAction.none` may suppress touch gestures and conflict with the desired drag-to-rotate behavior.
- Do not change the GLB or replace the viewer implementation until the first diagnostics are completed.

**Next diagnostics:**
1. Ask user to check/update both Google Chrome and Android System WebView from Play Store, then force-stop/reopen FiWi and retest.
2. Record Android version and Android System WebView version on the test phone.
3. If still failing, collect Android WebView/Logcat errors and verify the installed APK actually contains `assets/flutter_assets/assets/models/ar750_creta.glb`.
4. Verify the generated release manifest contains `usesCleartextTraffic="true"` and minSdk 24.
5. Test a known-good public GLB in a temporary diagnostic build only if necessary to separate WebView/render support from the bundled asset/proxy path. Do not leave an external model URL in production.
6. Once the model renders, adjust `touchAction` to restore drag interaction while preserving auto-rotation and the approved header layout.

---

## 18. Status update (2026-12-22)

- Release APK workflow (`4fcb907`) added `android.permission.INTERNET` and verified it via `aapt` in CI.
- On branch `integration/reconcile-pr-and-ui-fixes` (built on PR #2 `feature/config-folder-contract`):
  - Folder/profile schema validation, safe port parsing, `auto_start` toggle in Dev Studio, and shared Go/Flutter AES-GCM fixture test (`test/folder_crypto_test.dart`).
  - Removed `touchAction: TouchAction.none` from `Router3DModel` so manual drag-to-rotate gestures work on device.
  - Added explicit **Subscription expired** state in the Home dashboard status card (`_status == 'EXPIRED'`) instead of falling through to `"FiWi is preparing"`.
  - Added **Clear** button on the customer `Recent activity` card (clears local `SharedPreferences` log) and **Clear Logs** button in the Dev Area `Diagnostics Logs` tab (calls `POST /api/logs/clear` on the router + clears local view).
  - Added concentric full-screen expanding ripple rings (`_SplashRipplePainter`) to `AnimatedSplashScreen`, respecting `MediaQuery.maybeOf(context)?.disableAnimations`.
- **Already present on `main`:** sanitized customer `Recent activity` log (`customer_activity_log`) and nullable signal telemetry (no hardcoded `3 / -88 / LTE` fallback).
- **Still pending physical hardware:** verifying the AR750 Creta 3D model renders and drags on Android, end-to-end router upload/rotation/expiry tests, and hosted package updater after the first production `.folder` is published in `fiwi-wifi-device/configs/`.

