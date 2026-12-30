// Copyright 2022 DolphiniOS Project
// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import UIKit

class SettingsRootViewController : UITableViewController {
  @IBOutlet weak var versionLabel: UILabel!
  @IBOutlet weak var coreVersionLabel: UILabel!
  
  override func viewDidLoad() {
    let versionManager = VersionManager.shared()
    
    versionLabel.text = versionManager.appVersion.userFacing
    coreVersionLabel.text = versionManager.coreVersion
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "Slippi", style: .plain, target: self, action: #selector(showSlippiMenu))

  }
  
  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    
    if (indexPath.section == 0 && indexPath.row == 3) {
      UIApplication.shared.open(URL(string: "https://oatmealdome.me/dolphinios/")!)
    }
  }
  
  @objc private func showSlippiMenu() {
    let defaults = UserDefaults.standard
    let economy = (defaults.object(forKey: "SlippiEconomyProfile") as? Bool) ?? true
    let menu = UIAlertController(title: "Slippi iOS V4.6 (diagnostics)", message: economy ?
      "Energy profile: Native resolution, no MSAA, shader cache. Changes apply when starting a game." :
      "Custom graphics profile. Changes apply when starting a game.", preferredStyle: .actionSheet)
    menu.addAction(UIAlertAction(title: economy ? "Use custom graphics" : "Use energy profile", style: .default) { _ in
      defaults.set(!economy, forKey: "SlippiEconomyProfile")
      let notice = UIAlertController(title: "Profile saved", message: "Restart the game to apply.", preferredStyle: .alert)
      notice.addAction(UIAlertAction(title: "OK", style: .default))
      self.present(notice, animated: true)
    })
    let precompile = (defaults.object(forKey: "SlippiPrecompileShaders") as? Bool) ?? true
    menu.addAction(UIAlertAction(title: precompile ? "Disable shader precompile" : "Precompile shaders on boot", style: .default) { _ in
      defaults.set(!precompile, forKey: "SlippiPrecompileShaders")
    })
    let pacing = defaults.bool(forKey: "SlippiMetalPacing")
    menu.addAction(UIAlertAction(title: pacing ? "Disable experimental Metal pacing" : "Try experimental Metal pacing", style: .default) { _ in
      defaults.set(!pacing, forKey: "SlippiMetalPacing")
      let notice = UIAlertController(title: "Restart game to apply", message: "Test offline first. This option may affect latency; turn it off if performance worsens. Energy profile only.", preferredStyle: .alert)
      notice.addAction(UIAlertAction(title: "OK", style: .default))
      self.present(notice, animated: true)
    })
    menu.addAction(UIAlertAction(title: "Export latest diagnostics", style: .default) { _ in self.showDiagnosticsHistory(latestOnly: true) })
    menu.addAction(UIAlertAction(title: "Test StikJIT framework (read-only)", style: .default) { _ in
      SlippiJITHelperProbe.shared.run { message in
        self.showHelperReport(title: "StikJIT framework test", message: message)
      }
    })
    menu.addAction(UIAlertAction(title: "Extension installation report", style: .default) { _ in
      self.showHelperReport(title: "Extension installation report", message: SlippiJITHelperProbe.installationReport())
    })
    menu.addAction(UIAlertAction(title: "JIT and signing diagnostics", style: .default) { _ in self.showJITObservation() })
    menu.addAction(UIAlertAction(title: "Diagnostics history", style: .default) { _ in self.showDiagnosticsHistory() })
    menu.addAction(UIAlertAction(title: "Enable JIT with StikDebug (experimental)", style: .default) { _ in
      guard let url = self.stikDebugURL() else { return }
      let confirm = UIAlertController(title: "Experimental JIT shortcut", message: "Keep the loopback VPN connected. The request uses the current process and the legacy DolphiniOS script on TXM. Opening StikDebug does not confirm JIT activation. You can still use the manual workflow.", preferredStyle: .alert)
      confirm.addAction(UIAlertAction(title: "Cancel", style: .cancel))
      confirm.addAction(UIAlertAction(title: "Open StikDebug", style: .default) { _ in
        UIApplication.shared.open(url, options: [:]) { success in
          if !success {
            let alert = UIAlertController(title: "StikDebug unavailable", message: "Open StikDebug manually and use your existing JIT setup.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self.present(alert, animated: true)
          }
        }
      })
      self.present(confirm, animated: true)
    })
    menu.addAction(UIAlertAction(title: "Copy JIT shortcut URL (current process)", style: .default) { _ in
      UIPasteboard.general.string = self.stikDebugURL()?.absoluteString
    })
    menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
    present(menu, animated: true)
  }

  private func showHelperReport(title: String, message: String) {
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "Share text", style: .default) { _ in
      let share = UIActivityViewController(activityItems: [message], applicationActivities: nil)
      share.popoverPresentationController?.barButtonItem = self.navigationItem.rightBarButtonItem
      self.present(share, animated: true)
    })
    alert.addAction(UIAlertAction(title: "Close", style: .cancel))
    present(alert, animated: true)
  }

  // This is an observation only: the existing legacy allocator and JIT gate are unchanged.
  private func stikDebugURL() -> URL? {
    guard let appID = Bundle.main.bundleIdentifier else { return nil }
    var link = URLComponents()
    link.scheme = "stikdebug"
    link.host = "enable-jit"
    link.queryItems = [
      URLQueryItem(name: "bundle-id", value: appID),
      URLQueryItem(name: "pid", value: String(ProcessInfo.processInfo.processIdentifier))
    ]
    if JitManager.shared().deviceHasTxm {
      // This fork still uses the upstream DolphiniOS legacy protocol.
      link.queryItems?.append(URLQueryItem(name: "script-name", value: "legacy.js"))
    }
    return link.url
  }

  private static let observationProcessID = UUID().uuidString
  private static var jitBaseline: String?

  private func currentJITObservation() -> String {
    let manager = JitManager.shared()
    let flag = manager.debuggerStatusObservation()
    let cached = manager.acquiredJit ? "yes" : "no"
    let txm = manager.deviceHasTxm ? "yes" : "no"
    return "V4.6 JIT observation, \(ISO8601DateFormatter().string(from: Date()))\nProcess: \(Self.observationProcessID)\nDebugger flag: \(flag)\nCore last reported JIT acquired: \(cached)\nTXM: \(txm)"
  }

  private func profileObservation() -> String {
    // Embedded developer profiles may contain a CMS-wrapped XML property list.
    // Read only the three capability flags; never display or export the raw profile.
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
          let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size > 0, size <= 4 * 1024 * 1024,
          let data = try? Data(contentsOf: url),
          let start = data.range(of: Data("<?xml".utf8)),
          let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
          let plist = try? PropertyListSerialization.propertyList(
            from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil),
          let root = plist as? [String: Any],
          let ent = root["Entitlements"] as? [String: Any] else {
      return "Embedded profile: unavailable or unrecognized"
    }
    let network = ent["com.apple.developer.networking.networkextension"] as? [String] ?? []
    let debug = (ent["get-task-allow"] as? Bool) == true
    let tunnel = network.contains("packet-tunnel-provider")
    let groups = !(ent["com.apple.security.application-groups"] as? [String] ?? []).isEmpty
    return "Profile grants (not verified executable entitlements):\nDebugging: \(debug ? "yes" : "no")\nPacket tunnel: \(tunnel ? "yes" : "no")\nApp groups: \(groups ? "yes" : "no")"
  }

  private func showJITObservation() {
    let current = currentJITObservation()
    let baseline = SettingsRootViewController.jitBaseline.map { "\n\nSaved observation in this process:\n\($0)" } ?? "\n\nNo observation saved in this process."
    let message = "\(current)\n\n\(profileObservation())\(baseline)\n\nA debugger flag does not prove executable-memory readiness or VPN independence. Save an observation before manual JIT setup, then return after a normal offline game and share the new report. Keep the existing VPN connected. A changed process identifier invalidates the comparison."
    let alert = UIAlertController(title: "JIT and signing diagnostics", message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "Save current observation", style: .default) { _ in
      SettingsRootViewController.jitBaseline = current
    })
    alert.addAction(UIAlertAction(title: "Share text", style: .default) { _ in
      let share = UIActivityViewController(activityItems: [message], applicationActivities: nil)
      share.popoverPresentationController?.barButtonItem = self.navigationItem.rightBarButtonItem
      self.present(share, animated: true)
    })
    alert.addAction(UIAlertAction(title: "Close", style: .cancel))
    present(alert, animated: true)
  }


  private func showDiagnosticsHistory(latestOnly: Bool = false) {
    DolphinCoreService.flushSlippiDiagnostics()
    let dir = URL(fileURLWithPath: UserFolderUtil.getUserFolder()).appendingPathComponent("Diagnostics")
    let files = (try? FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
      options: [.skipsHiddenFiles])) ?? []
    // Ignore header-only sessions created before any emulation took place.
    let csv = files.filter { url in
      guard url.pathExtension == "csv", let handle = try? FileHandle(forReadingFrom: url) else { return false }
      defer { try? handle.close() }
      guard let prefix = try? handle.read(upToCount: 4096) else { return false }
      return prefix.filter { $0 == 10 }.count >= 2
    }.sorted {
      let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      return a > b
    }
    guard !csv.isEmpty else {
      let alert = UIAlertController(title: "Diagnostics", message: "No diagnostic file available yet.", preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: "OK", style: .default))
      present(alert, animated: true)
      return
    }
    if latestOnly, let first = csv.first {
      exportDiagnostics(first)
      return
    }
    let menu = UIAlertController(title: "Diagnostics history", message: "Choose a session to export.", preferredStyle: .actionSheet)
    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .short
    for (index, file) in csv.prefix(8).enumerated() {
      let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      let label = (index == 0 ? "Latest - " : "") + formatter.string(from: date)
      menu.addAction(UIAlertAction(title: label, style: .default) { _ in self.exportDiagnostics(file) })
    }
    menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
    present(menu, animated: true)
  }

  private func exportDiagnostics(_ latest: URL) {
    DolphinCoreService.flushSlippiDiagnostics()
    // Support both V2 and V3 CSV formats.
    var items: [Any] = [latest]
    if let csvText = try? String(contentsOf: latest, encoding: .utf8) {
      let rows = csvText.split(whereSeparator: \.isNewline).dropFirst().map {
        $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
      }.filter { $0.count >= 13 }
      let online = rows.filter { $0[6] == "1" }
      let selected = online.isEmpty ? rows : online
      let fps = selected.compactMap { Double($0[2]) }.filter { $0.isFinite }
      let ping = online.compactMap { Double($0[7]) }.filter { $0.isFinite }
      let thermal = selected.compactMap { Int($0[5]) }.max() ?? 0
      let stalls = selected.compactMap { Int($0[10]) }.reduce(0, +)
      let rollbacks = selected.compactMap { Int($0[11]) }.reduce(0, +)
      let missing = selected.compactMap { Int($0[12]) }.reduce(0, +)
      func stats(_ values: [Double]) -> String {
        guard let low = values.min(), let high = values.max() else { return "n/a" }
        return String(format: "min %.2f / avg %.2f / max %.2f", low, values.reduce(0, +) / Double(values.count), high)
      }
      let extended = selected.filter { $0.count >= 20 }
      let maxFrameGap = extended.compactMap { Double($0[13]) }.max()
      let slow = extended.compactMap { Int($0[14]) }.reduce(0, +)
      let verySlow = extended.compactMap { Int($0[15]) }.reduce(0, +)
      let peakPing = extended.compactMap { Double($0[16]) }.filter { $0 > 0 }.max()
      let v4 = selected.filter { $0.count >= 26 }
      let startup = v4.compactMap { Int($0[20]) }.reduce(0, +)
      let drawableMax = v4.compactMap { Double($0[21]) }.max()
      let waits = v4.compactMap { Int($0[22]) }.reduce(0, +)
      let unavailable = v4.compactMap { Int($0[23]) }.reduce(0, +)
      let currentBattery = UIDevice.current.batteryLevel
      let liveBattery = currentBattery >= 0 ? String(format: "%.1f%%", currentBattery * 100) : "unknown"
      let drawableText = drawableMax.map { String(format: "%.2f ms", $0) } ?? "n/a"
      let v4Text = v4.isEmpty ? "V4 timing counters: not recorded" : "V4 timing counters (\(v4.count) samples): startup stalls \(startup), drawable wait max \(drawableText), waits over 8 ms \(waits), unavailable drawables \(unavailable)"
      let battery = rows.filter { $0.count >= 20 }.compactMap { Double($0[17]) }
      let batterySummary = battery.first.flatMap { first in battery.last.map { last in String(format: "%.1f%% -> %.1f%%", first, last) } } ?? "n/a"
      var matchSummary = ""
      let groups = Dictionary(grouping: online, by: { Int($0[9]) ?? 0 })
      for number in groups.keys.sorted() {
        guard let match = groups[number] else { continue }
        let matchFPS = match.compactMap { Double($0[2]) }
        let matchPing = match.compactMap { Double($0[7]) }
        let matchStalls = match.compactMap { Int($0[10]) }.reduce(0, +)
        let matchRollbacks = match.compactMap { Int($0[11]) }.reduce(0, +)
        matchSummary += "\nMatch \(number): \(match.count) samples, FPS \(stats(matchFPS)), ping \(stats(matchPing)), stalls \(matchStalls), rollbacks \(matchRollbacks)"
      }
      let maxGapString = maxFrameGap.map { String(format: "%.2f ms", $0) } ?? "n/a"
      let peakPingString = peakPing.map { String(format: "%.2f ms", $0) } ?? "n/a"
      let summary = """
      Slippi iOS diagnostics (one-second samples)
      Scope: \(online.isEmpty ? "offline" : "online")
      Samples: \(selected.count)
      FPS: \(stats(fps))
      Ping ms: \(stats(ping))
      Thermal max: \(thermal) (0 nominal, 1 fair, 2 serious, 3 critical)
      Stall polls: \(stalls)
      Rollback loads: \(rollbacks)
      Missing savestates: \(missing)
      Maximum render gap: \(maxGapString)
      Render gaps over 25/50 ms: \(slow) / \(verySlow) (V3 samples: \(extended.count))
      Peak ping: \(peakPingString)
      Battery (sampled, OS-reported): \(batterySummary)
      Battery at export (not necessarily end of match): \(liveBattery), state \(UIDevice.current.batteryState.rawValue)
      \(v4Text)
      \(matchSummary)
      """
      let summaryURL = latest.deletingPathExtension().appendingPathExtension("txt")
      if (try? summary.write(to: summaryURL, atomically: true, encoding: .utf8)) != nil {
        items.append(summaryURL)
      }
    }
    let share = UIActivityViewController(activityItems: items, applicationActivities: nil)
    share.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
    present(share, animated: true)
  }

  @IBAction func unwindToSettings( _ seg: UIStoryboardSegue) {}
}
