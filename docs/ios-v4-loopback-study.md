# V4 feasibility: replace external loopback VPN (2026-12-26)

V3 remains unchanged. This branch is a preflight study, not a runnable VPN implementation.

## Finding
StikDebug's documented local workflow requires a pairing file, a loopback VPN configuration, and a debugger-compatible app. The published Clash Mi profile uses a local tunnel; it is not the Slippi matchmaking service. The signed iOS application would need an embedded Network Extension target and appropriately issued provisioning profiles for the app and extension. A free Personal Team is not a suitable assumption for those capabilities. Apple also documents limitations on using packet tunnel providers as local listeners or proxy servers, so a paid membership alone does not establish feasibility.

References:
- https://github.com/StikDebug/StikDebug/blob/main/README.md
- https://github.com/StikDebug/StikDebug/blob/main/loopback.yaml
- https://developer.apple.com/documentation/networkextension/nepackettunnelprovider
- https://developer.apple.com/documentation/technotes/tn3120-expected-use-cases-for-network-extension-packet-tunnel-providers
- https://developer.apple.com/help/account/reference/supported-capabilities-ios/
- https://developer.apple.com/programs/whats-included/

## Phase 0: verify provisioning before implementing a network provider
Run from Windows PowerShell, from this checkout:
```powershell
powershell -NoProfile -File Tools/Check-iOSNetworkProvision.ps1 -SelfTest
powershell -NoProfile -File Tools/Check-iOSNetworkProvision.ps1 -Path "C:\path\to\signed.ipa"
```
The second command requires the actual signed IPA or its embedded.mobileprovision; an unsigned Codemagic artifact cannot establish the capabilities available to the user's signer. Only booleans are printed. No signature modification or bypass. The script does not check the application's executable signature or verify the trust chain. A missing grant is a stop condition for this signed candidate; a present grant is necessary but not sufficient.

## Design gates
1. Confirm account type and legitimate extension provisioning; do not purchase a membership on the promise of success.
2. Confirm StikDebug's current version and supported transport with upstream maintainers. Assess whether its expected loopback can be supported with a documented, authorized architecture. Do not copy Clash Mi or reuse unrelated network permissions.
3. If both gates pass, build a separate extension target and a user-controlled start/stop UI; no default route, no external traffic interception, no automatic VPN override. Explicit iOS consent. Keep a safe fallback to existing setup.
4. Sign app and extension through Apple-supported provisioning. On-device verify install, VPN status, successful JIT, offline gameplay, disconnect, foreground/background, and Slippi 1v1; compare ping and thermals with V3.
5. Roll back immediately on network disruption or JIT failure. Do not remove Clash Mi before a verified replacement.

No changes to emulator timing or matchmaking. No claim that V4 can eliminate the third app today.


## Phase 1 findings: external launch and built-in helper (2026-12-26)
Upstream StikJIT provides an MPL-2.0 framework and documents an in-app helper extension. Its supported-apps list explicitly includes a DolphiniOS fork with built-in JIT. This is a credible next candidate for eliminating the *separate StikDebug app*, not for eliminating the loopback VPN. The official integration guide still requires a connected LocalDevVPN or compatible loopback setup. Free-account signing of a new helper extension and preserving it through the user's sideloading tool must be validated independently. Do not select or buy a new signer on assumptions.

This checkout's existing allocator is legacy. The upstream supported-apps list also identifies DolphiniOS as legacy.js. Do not substitute universal.js or change executable-memory allocation on a working port without an independent compatibility test. V4 fixes the external URL request to match the upstream integration contract, including current PID and the fixed legacy script on TXM. The request being accepted is not proof of JIT readiness.

The new Settings > Slippi > JIT and signing diagnostics is observational: it reports the existing debugger flag, cached core status, TXM detection and only the three selected grants from this app's embedded provisioning profile. XML extraction is best-effort, not CMS signature or executable entitlement verification. A grant missing from this specific app profile does not establish a team's general eligibility to request it. An unreadable profile is reported as unknown. Observations can be compared within the same process, and sharing is user-initiated text only; no pairing data or profile identity is shown. No system configuration changes, no automatic VPN stop, and no new networking, script execution or memory allocation paths.

### Validation plan
- First validate existing V3 in the same conditions; retain it as fallback.
- Build separate V4 study with the current unsigned workflow, then install as a development-signed candidate only after preserving app data. Verify the new settings screen displays without performing network operations.
- With StikDebug and VPN connected, compare manual JIT against the corrected shortcut, using the existing working script. Boot offline first. A debugger flag alone does not establish that the allocator completed.
- Record a baseline after successful offline gameplay and exiting to Settings. Any later VPN-disconnect experiment must be offline and after JIT initialization, not during matchmaking or debugger preparation; stop on hang and restore the known-good setup. Do not infer independence from a flag or one session. Verify actual offline gameplay and fresh launch separately; fresh launch still requires supported JIT activation.
- No extension or framework is linked in this change. A future built-in helper must use an upstream version pinned and verified, preserve the existing allocator and fallback, use private local pairing storage, and be validated for signing, IPC, cold launch and real gameplay. It must not be presented as removing the VPN. The local VPN extension remains blocked until its own capabilities and documented architecture are established.

Additional references:
- https://github.com/StikDebug/StikJIT
- https://github.com/StikDebug/StikJIT/blob/main/INTEGRATION.md
- https://github.com/StikDebug/StikDebug/blob/main/SUPPORTED_APPS.md

## Phase 2: built-in helper probe
The experimental build now includes a pinned StikJIT 2.0.1 framework and a dedicated ExtensionFoundation helper, accessible from Settings > Slippi > Test built-in StikJIT helper. See Externals/StikJIT-iOS/README.md for scope and signing requirements. A successful response proves only that the helper launched and called StikJIT, not that it activated JIT. Minimum iOS 26 for this candidate. No changes to the existing emulator memory allocator, no pairing data passed and no VPN changes. Retain the V3 build and all existing support apps until the signed-device tests pass. The local VPN issue remains unresolved: investigate supported transport with upstream before attempting a replacement. No paid membership is assumed.

## V4 performance validation
V3 benchmark: 1328 online samples, eight matches, 59.82 average FPS, 43.59 ms average ping, 63 stall polls, 946 rollback loads, 0 missing savestates, 26 render gaps >50 ms, max gap 423.35 ms. Thermal state nominal throughout; user reports no heat and battery 60 to 59 percent after about 25 minutes. These were not controlled A/B conditions. Preserve V3 native rendering/AA/cache profile and existing netplay timing. V4 defaults to shader cache precompilation with two startup compiler threads (explicit stored preference respected); optional Metal presentDrawable mode must be tested offline before online, default remains same as V3. V4 records startup stall polls (frames 0-120), Metal drawable wait maxima, waits >8 ms and unavailable drawable counts. Render gap is not a physical display measurement. CSV prefix remains compatible; missing ping peak is blank, not zero. Export reports OS battery sample and separately labelled live reading. Direct latest export avoids empty sessions. Compare offline then online with same profile and opponent/network where possible; preserve V3 if pacing or startup time worsens. No modifications to rollback algorithm or stall policy, no claim of fixed network stalls. Built-in helper remains a probe; external JIT and VPN are still required until device validation.
