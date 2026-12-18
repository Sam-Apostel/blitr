// Screens pushed by a binding: `navigationDestination(item:)` and `(isPresented:)`. `back` and the back button
// pop them by setting the binding back. Identifiers may contain colons (`tap "id:open:about"`).
import SwiftUI

struct Planet: Identifiable, Hashable {
    let id: Int
    let name: String
}

struct ItemNavigationView: View {
    @State private var selected: Planet?
    @State private var showsAbout = false
    private let planets = ["Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn", "Uranus", "Neptune"]
        .enumerated().map { Planet(id: $0.offset, name: $0.element) }

    var body: some View {
        NavigationStack {
            List(planets) { planet in
                Button(planet.name) { selected = planet }
            }
            .navigationTitle("Planets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("About") { showsAbout = true }.accessibilityIdentifier("open:about")
            }
            .navigationDestination(item: $selected) { planet in
                Text("Planet \(planet.id + 1): \(planet.name)").navigationTitle(planet.name)
            }
            .navigationDestination(isPresented: $showsAbout) {
                Text("Eight planets").navigationTitle("About")
            }
        }
    }
}

#Preview { ItemNavigationView() }
