// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import ExtensionFoundation
import StikJIT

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
    let txm = StikJIT.isTXMPresent.map { $0 ? "present" : "not present" } ?? "unknown"
    reply("V4.6: XPC round trip succeeded; StikJIT framework responded from its own process. TXM: \(txm). This test does not activate JIT or change the VPN.")
  }
}
