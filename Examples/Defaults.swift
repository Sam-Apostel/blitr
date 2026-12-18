// UserDefaults and @AppStorage share one store, which starts empty for every render and is never the host's:
// a count kept in the defaults is 1 each time. A task started with `Task { }` runs past its delays, like `.task`.
import SwiftUI

enum Appearance: String { case system, dark }

struct DefaultsView: View {
    @AppStorage("launches") private var launches = 0
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("homepage") private var homepage: URL?
    @AppStorage("shared", store: UserDefaults(suiteName: "group.example.shared")) private var shared = "nothing"
    @State private var progress = 0

    var body: some View {
        let defaults = UserDefaults.standard
        List {
            LabeledContent("Launches", value: "\(launches)")
            LabeledContent("Appearance", value: "\(appearance.rawValue), \(defaults.string(forKey: "appearance") ?? "unset")")
            LabeledContent("Homepage", value: homepage?.host() ?? "none")
            LabeledContent("App group", value: "\(shared), \(defaults.string(forKey: "shared") ?? "unset")")
            LabeledContent("Registered", value: "\(defaults.integer(forKey: "limit")), \(defaults.bool(forKey: "enabled"))")
            LabeledContent("Progress", value: "\(progress) %")
        }
        .onAppear {
            defaults.register(defaults: ["limit": 12, "enabled": true])
            defaults.set(defaults.integer(forKey: "launches") + 1, forKey: "launches")
            appearance = .dark
            homepage = URL(string: "https://www.example.com/start")
            UserDefaults(suiteName: "group.example.shared")?.set("from the widget", forKey: "shared")
            Task {
                for step in 1...4 {
                    try? await Task.sleep(for: .milliseconds(100))
                    progress = step * 25
                }
            }
        }
    }
}

#Preview { DefaultsView() }
