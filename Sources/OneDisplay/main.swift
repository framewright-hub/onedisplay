import AppKit
import Foundation

/// One-time migration of settings from the app's earlier bundle identifier.
private func migrateOldDefaults() {
    let d = UserDefaults.standard
    guard !d.bool(forKey: "migratedFromEkran"), let old = d.persistentDomain(forName: "cloud.framewright.ekran") else { return }
    for (k, v) in old where d.object(forKey: k) == nil { d.set(v, forKey: k) }
    d.set(true, forKey: "migratedFromEkran")
}
migrateOldDefaults()

let cliArgs = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-psn") && !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
var showWindowOnLaunch = cliArgs == ["window"]
if !cliArgs.isEmpty && !showWindowOnLaunch {
    LanguageStore.forceEnglish = true
    exit(CLI.run(cliArgs))
}
let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
