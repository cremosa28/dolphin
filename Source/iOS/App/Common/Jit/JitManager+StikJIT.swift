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
  private var process: AppExtensionProcess?
  private var connection: NSXPCConnection?
  private var token: UUID?
  private var callback: ((String) -> Void)?

  func run(completion: @escaping (String) -> Void) {
    guard token == nil else { completion("A helper check is already running."); return }
    guard let hostID = Bundle.main.bundleIdentifier else { completion("Host identity unavailable."); return }
    let id = UUID()
    token = id
    callback = completion
    Task {
      do {
        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .slippiJITHelper)
        guard token == id else { return }
        guard let identity = monitor.identities.first(where: { $0.bundleIdentifier == hostID + ".JITEnabler" }) else {
          finish(id, "The bundled helper was not discovered. Check extension installation and signing.")
          return
        }
        let configuration = AppExtensionProcess.Configuration(appExtensionIdentity: identity) {
          Task { @MainActor in SlippiJITHelperProbe.shared.finish(id, "The helper process was interrupted.") }
        }
        let launched = try await AppExtensionProcess(configuration: configuration)
        guard token == id else { launched.invalidate(); return }
        process = launched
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
        finish(id, "Could not start the helper: \(error.localizedDescription)")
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
