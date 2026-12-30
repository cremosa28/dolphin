// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import ExtensionFoundation

@main
struct SlippiJITEnabler: AppExtension {
  @AppExtensionPoint.Bind
  var extensionPoint: AppExtensionPoint {
    AppExtensionPoint.Identifier(host: "org.local.slippiios.DolphiniOS-njb", name: "SlippiJITHelper")
  }
  var configuration: SlippiJITProbeConfiguration {
    SlippiJITProbeConfiguration()
  }
}
struct SlippiJITProbeConfiguration: AppExtensionConfiguration {
  nonisolated func accept(connection: NSXPCConnection) -> Bool {
    connection.exportedInterface = NSXPCInterface(with: SlippiJITProbeProtocol.self)
    connection.exportedObject = SlippiJITProbeService()
    connection.resume()
    return true
  }
}
final class SlippiJITProbeService: NSObject, SlippiJITProbeProtocol {
  func probe(reply: @escaping (String) -> Void) {
    reply("V4.4 neutral extension: XPC round trip succeeded. No StikJIT framework, JIT activation or VPN changes.")
  }
}
