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
      title: "Diagnostics", style: .plain, target: self, action: #selector(exportDiagnostics))

  }
  
  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    
    if (indexPath.section == 0 && indexPath.row == 3) {
      UIApplication.shared.open(URL(string: "https://oatmealdome.me/dolphinios/")!)
    }
  }
  
  @objc private func exportDiagnostics() {
    let dir = URL(fileURLWithPath: UserFolderUtil.getUserFolder()).appendingPathComponent("Diagnostics")
    let files = (try? FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
      options: [.skipsHiddenFiles])) ?? []
    let csv = files.filter { $0.pathExtension == "csv" }.sorted {
      let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      return a > b
    }
    guard let latest = csv.first else {
      let alert = UIAlertController(title: "Diagnostics", message: "No diagnostic file available yet.", preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: "OK", style: .default))
      present(alert, animated: true)
      return
    }
    // Generate a human-readable summary from one-second samples. Prefer online samples.
    var items: [Any] = [latest]
    if let csvText = try? String(contentsOf: latest, encoding: .utf8) {
      let rows = csvText.split(whereSeparator: \.isNewline).dropFirst().map {
        $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
      }.filter { $0.count == 13 }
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
