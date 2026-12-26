# StikJIT integration experiment

Uses the official StikJIT repository at commit b3e01a30ded4cd0b27cf1b6bd42f123bbdf49c3a (2.0.1, MPL-2.0). Codemagic builds the XCFramework from this pinned checkout; the upstream repository itself includes prebuilt idevice FFI archives. The framework is not copied from the pull request. Source and license: https://github.com/StikDebug/StikJIT/tree/b3e01a30ded4cd0b27cf1b6bd42f123bbdf49c3a

The helper deliberately uses Apple's ExtensionFoundation app-owned extension point with default embedded-only scope. It does not import the upstream pull request's private NSExtension launcher, NSXPCDecoder validation override, arbitrary PID interface, or allocator modifications. This first test only verifies that a development-signed embedded extension can launch and call the real StikJIT framework across standard XPC. No pairing file is imported, no debugger is attached, no VPN is changed. The host can still use the existing manual flow.

The public extension point API requires iOS 26+; this experimental workflow targets iOS 26+ and Xcode 27.1+. Packaging verifies the embedded ExtensionKit helper and its framework. Sideloadly's re-signing and registration of this extension are not verified; installation may fail or omit the helper. If so, preserve or reinstall V3, not an insecure launcher.

The next gate is a real signed-device helper response. Once that succeeds, integrate explicit pairing-file import, checks of the host's granted debugging entitlement, and vetted StikJIT activation against the host process only with the legacy protocol. Do not equate the probe with successful JIT.

Clash Mi remains required for upstream StikJIT's default local transport. A normal developer membership may permit VPN extension capabilities but does not make the unsupported local tunnel use case reliable, nor eliminate JIT restrictions. Investigate documented same-device services and authorized alternatives separately; do not disable iOS checks or intercept unrelated traffic.

The experiment explicitly binds to the documented host identifier for the Codemagic non-jailbroken workflow (org.local.slippiios.DolphiniOS-njb). If the signing tool changes it or strips ExtensionKit metadata, discovery may fail; validate the final signed bundle. Other build configurations are not supported by this study.
