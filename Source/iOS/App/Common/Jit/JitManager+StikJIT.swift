// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import ExtensionFoundation

extension AppExtensionPoint {
  @Definition
  static var slippiJITHelper: AppExtensionPoint {
    Name("SlippiJITHelper")
    UserInterface(false)
  }
}

@MainActor
final class SlippiJITHelperProbe {
  static let shared = SlippiJITHelperProbe()
  // Must match the static @AppExtensionPoint.Bind declaration in the helper target.
  static let bindingHostID = "org.local.slippiios.DolphiniOS-njb"

  static func installationReport() -> String {
    let host = Bundle.main.bundleIdentifier ?? "unavailable"
    let extensions = Bundle.main.bundleURL.appendingPathComponent("Extensions", isDirectory: true)
    let helperURL = extensions.appendingPathComponent("JITEnabler.appex", isDirectory: true)
    let helper = Bundle(url: helperURL)
    let helperID = helper?.bundleIdentifier ?? "unavailable"
    // Inspect both the host bundle and its Extensions directory. Report the actual file name.
    let definitionURLs = [Bundle.main.bundleURL, extensions].flatMap { directory in
      (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    }.filter { ["appext", "appexpt"].contains($0.pathExtension.lowercased()) }
    let definitionNames = definitionURLs.map { $0.lastPathComponent }.sorted()
    let definitionDescription = definitionNames.isEmpty ? "not found" : definitionNames.joined(separator: ", ")
    let helperPresent = FileManager.default.fileExists(atPath: helperURL.path)
    let framework = helperURL.appendingPathComponent("Frameworks/StikJIT.framework/StikJIT")
    let frameworkPresent = FileManager.default.fileExists(atPath: framework.path)
    let point = host + ".SlippiJITHelper"
    let attributes = helper?.infoDictionary?["EXAppExtensionAttributes"] as? [String: Any]
    let binding = attributes?["EXExtensionPointIdentifier"] as? String
    let matchingDefinitions = definitionURLs.filter { url in
      guard let data = try? Data(contentsOf: url),
            let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
            let definition = plist[point] as? [String: Any] else { return false }
      return (definition["EXExtensionPointName"] as? String) == "SlippiJITHelper"
    }
    return """
    V4.6 extension installation report (read-only, StikJIT helper)
    Installed host: \(host)
    Helper binding declared at build: \(bindingHostID)
    Installed host matches expected binding: \(host == bindingHostID ? "yes" : "no")
    Extension point inventory: \(definitionDescription)
    Embedded helper: \(helperPresent ? "present" : "missing")
    Installed helper: \(helperID)
    Helper ID matches installed host: \(helperID == host + ".JITEnabler" ? "yes" : "no")
    Helper binding: \(binding ?? "unavailable")
    Helper binding matches installed host: \(binding == point ? "yes" : "no")
    Host definition matches installed host: \(matchingDefinitions.count == 1 ? "yes" : "no")
    Embedded StikJIT framework: \(frameworkPresent ? "present (expected)" : "absent (unexpected)")
    Host signature: \(signatureObservation(Bundle.main))
    Helper signature: \(signatureObservation(helper))
    This build tests discovery, XPC and read-only framework availability; it does not activate JIT or change the VPN.
    Presence does not prove registration or JIT readiness.
    """
  }
  private static func signatureObservation(_ bundle: Bundle?) -> String {
    guard let bundle, let executable = bundle.executableURL,
          let handle = try? FileHandle(forReadingFrom: executable) else {
      return "executable unavailable"
    }
    defer { try? handle.close() }
    let profileURL = bundle.bundleURL.appendingPathComponent("embedded.mobileprovision")
    let profile = FileManager.default.fileExists(atPath: profileURL.path)
    let bundleID = bundle.bundleIdentifier
    let hostID = Bundle.main.bundleIdentifier
    // Compare identities without exporting raw profile, certificates or device identifiers.
    func classify(_ identifier: String?) -> String {
      guard let identifier, !identifier.isEmpty else { return "unavailable" }
      if let bundleID, identifier.hasSuffix("." + bundleID) { return "own bundle" }
      if let hostID, identifier.hasSuffix("." + hostID) { return "main app" }
      if identifier.hasSuffix(".*") { return "wildcard (not evaluated)" }
      return "other"
    }
    func profileEntitlements() -> [String: Any]? {
      guard let size = try? profileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size > 0, size <= 4 * 1024 * 1024,
            let data = try? Data(contentsOf: profileURL),
            let start = data.range(of: Data("<?xml".utf8)),
            let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
            let parsed = (try? PropertyListSerialization.propertyList(
              from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil)) as? [String: Any],
            let ent = parsed["Entitlements"] as? [String: Any] else { return nil }
      return ent
    }
    let profileEnt = profileEntitlements()
    let profileID = profileEnt?["application-identifier"] as? String
    func capabilities(_ ent: [String: Any]?) -> String {
      guard let ent else { return "unavailable" }
      let network = ent["com.apple.developer.networking.networkextension"] as? [String] ?? []
      let groups = ent["com.apple.security.application-groups"] as? [String] ?? []
      let debug = (ent["get-task-allow"] as? Bool) == true
      return "debug \(debug ? "yes" : "no"), packet tunnel \(network.contains("packet-tunnel-provider") ? "yes" : "no"), app groups \(!groups.isEmpty ? "yes" : "no")"
    }
    func read(_ offset: UInt64, _ count: Int) -> Data? {
      guard count > 0, count <= 16 * 1024 * 1024 else { return nil }
      do {
        try handle.seek(toOffset: offset)
        guard let data = try handle.read(upToCount: count), data.count == count else { return nil }
        return data
      } catch { return nil }
    }
    func u32(_ data: Data, _ offset: Int, big: Bool = false) -> UInt32? {
      guard offset >= 0, offset <= data.count - 4 else { return nil }
      let bytes = (0..<4).map { UInt32(data[data.startIndex + offset + $0]) }
      return big
        ? (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3]
        : bytes[0] | (bytes[1] << 8) | (bytes[2] << 16) | (bytes[3] << 24)
    }
    let profileText = "profile present: \(profile ? "yes" : "no"); profile identity: \(classify(profileID)); profile capability claims: \(capabilities(profileEnt))"
    let unavailable = "XML signed entitlements unavailable; \(profileText)"
    // The archive is validated as arm64. On a different Mach-O format, report
    // unavailable, rather than guessing or attempting to change its signature.
    guard let header = read(0, 32), u32(header, 0) == 0xfeedfacf,
          let n = u32(header, 16), n <= 8192,
          let length = u32(header, 20), length <= 4 * 1024 * 1024,
          let commands = read(32, Int(length)) else { return unavailable }
    var cursor = 0
    var signature: Data?
    for _ in 0..<Int(n) {
      guard let cmd = u32(commands, cursor), let size = u32(commands, cursor + 4),
            size >= 8, Int(size) <= commands.count - cursor else { return unavailable }
      if cmd == 0x1d, size >= 16,
         let offset = u32(commands, cursor + 8), let count = u32(commands, cursor + 12) {
        signature = read(UInt64(offset), Int(count))
        break
      }
      cursor += Int(size)
    }
    guard let blob = signature, u32(blob, 0, big: true) == 0xfade0cc0,
          let total = u32(blob, 4, big: true), Int(total) <= blob.count, total >= 12,
          let slots = u32(blob, 8, big: true), slots <= 4096,
          12 + Int(slots) * 8 <= Int(total) else { return unavailable }
    var sawDER = false
    for i in 0..<Int(slots) {
      let entry = 12 + i * 8
      guard let slot = u32(blob, entry, big: true),
            let offset = u32(blob, entry + 4, big: true) else { continue }
      if slot == 7 { sawDER = true }
      guard slot == 5, Int(offset) <= Int(total) - 8,
            u32(blob, Int(offset), big: true) == 0xfade7171,
            let len = u32(blob, Int(offset) + 4, big: true), len >= 8,
            Int(len) <= Int(total) - Int(offset) else { continue }
      let data = blob.subdata(in: (Int(offset) + 8)..<(Int(offset) + Int(len)))
      guard let ent = (try? PropertyListSerialization.propertyList(
        from: data, options: [], format: nil)) as? [String: Any] else { continue }
      let identifier = ent["application-identifier"] as? String
      let matches = identifier.flatMap { appID in
        bundleID.map { appID.hasSuffix("." + $0) }
      }
      let matchText = matches.map { $0 ? "yes" : "no" } ?? "unavailable"
      let debug = (ent["get-task-allow"] as? Bool) == true
      let team = !(ent["com.apple.developer.team-identifier"] as? String ?? "").isEmpty
      let profileMatch = identifier.flatMap { signedID in profileID.map { signedID == $0 } }
      let profileMatchText = profileMatch.map { $0 ? "yes" : "no" } ?? "unavailable"
      return "XML slot read; application identifier suffix matches bundle: \(matchText); signature identity: \(classify(identifier)); XML signature equals profile identity: \(profileMatchText); debug: \(debug ? "yes" : "no"); team ID present: \(team ? "yes" : "no"); XML signature capability claims: \(capabilities(ent)); \(profileText). Not cryptographic verification."
    }
    return unavailable + (sawDER ? "; DER slot present (not decoded)" : "")
  }

  private var process: AppExtensionProcess?
  private var connection: NSXPCConnection?
  private var token: UUID?
  private var callback: ((String) -> Void)?

  func run(completion: @escaping (String) -> Void) {
    guard token == nil else { completion("A helper check is already running."); return }
    guard let hostID = Bundle.main.bundleIdentifier else { completion("Host identity unavailable."); return }
    let embeddedURL = Bundle.main.bundleURL.appendingPathComponent("Extensions/JITEnabler.appex", isDirectory: true)
    let embeddedID = Bundle(url: embeddedURL)?.bundleIdentifier
    let id = UUID()
    token = id
    let report = Self.installationReport()
    let before = JitManager.shared().debuggerStatusObservation()
    callback = { message in
      let after = JitManager.shared().debuggerStatusObservation()
      completion(report + "\n\n" + message + "\nHost debugger flag before/after helper: \(before) / \(after). No activation requested.")
    }
    Task {
      var stage = "ExtensionKit monitor registration"
      do {
        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .slippiJITHelper)
        guard token == id else { return }
        // Use the actual installed helper identity, not a guessed unsigned suffix.
        // Still require a child of this host and an identity approved by ExtensionKit.
        guard let embeddedID, embeddedID.hasPrefix(hostID + "."),
              let identity = monitor.identities.first(where: { $0.bundleIdentifier == embeddedID }) else {
          finish(id, "Monitor registered; expected helper not discovered (\(monitor.identities.count) available). Check extension installation and signing.")
          return
        }
        stage = "Starting registered helper process"
        let configuration = AppExtensionProcess.Configuration(appExtensionIdentity: identity) {
          Task { @MainActor in SlippiJITHelperProbe.shared.finish(id, "The helper process was interrupted.") }
        }
        let launched = try await AppExtensionProcess(configuration: configuration)
        guard token == id else { launched.invalidate(); return }
        process = launched
        stage = "Opening helper XPC connection"
        let channel = try launched.makeXPCConnection()
        connection = channel
        channel.remoteObjectInterface = NSXPCInterface(with: SlippiJITProbeProtocol.self)
        channel.interruptionHandler = {
          Task { @MainActor in SlippiJITHelperProbe.shared.finish(id, "XPC connection interrupted.") }
        }
        channel.invalidationHandler = {
          Task { @MainActor in SlippiJITHelperProbe.shared.finish(id, "XPC connection invalidated.") }
        }
        channel.resume()
        guard let runner = channel.remoteObjectProxyWithErrorHandler({ _ in
          Task { @MainActor in SlippiJITHelperProbe.shared.finish(id, "XPC request failed.") }
        }) as? SlippiJITProbeProtocol else {
          finish(id, "Unable to initialize the helper interface.")
          return
        }
        runner.probe { message in
          Task { @MainActor in SlippiJITHelperProbe.shared.finish(id, message) }
        }
      } catch {
        let failure = error as NSError
        let underlying = failure.userInfo[NSUnderlyingErrorKey] as? NSError
        let extra = underlying.map { "\nUnderlying domain: \($0.domain)\nUnderlying code: \($0.code)" } ?? "\nNo underlying NSError exposed."
        finish(id, "\(stage) failed: \(failure.localizedDescription)\nDomain: \(failure.domain)\nCode: \(failure.code)" + extra)
      }
    }
    Task {
      try? await Task.sleep(nanoseconds: 20_000_000_000)
      finish(id, "Timed out waiting for the helper. Normal manual JIT is still available.")
    }
  }

  private func finish(_ id: UUID, _ message: String) {
    guard token == id else { return }
    let completion = callback
    token = nil
    callback = nil
    connection?.invalidate()
    connection = nil
    process?.invalidate()
    process = nil
    completion?(message)
  }
}
