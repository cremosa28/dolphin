// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
@objc(SlippiJITProbeProtocol)
protocol SlippiJITProbeProtocol {
  func probe(reply: @escaping (String) -> Void)
}
