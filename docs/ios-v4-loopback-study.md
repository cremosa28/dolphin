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
