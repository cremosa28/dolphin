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
    V4.3 extension installation report (read-only)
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
    Embedded framework: \(frameworkPresent ? "present" : "missing")
    Presence does not prove registration or JIT readiness.
    """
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
    callback = { message in completion(report + "\n\n" + message) }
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
        finish(id, "\(stage) failed: \(failure.localizedDescription)\nDomain: \(failure.domain)\nCode: \(failure.code)")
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
