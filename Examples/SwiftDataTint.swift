// SwiftData with a bare `@Query` (no sort or filter), a TabView tinted with `.tint(.accentColor)`, a reminder
// scheduled with a location trigger, and times that follow `--locale`.
import CoreLocation
import SwiftData
import SwiftUI
import UserNotifications

@Model final class Visit {
    var place: String
    var arrival: Date
    init(place: String, arrival: Date) { self.place = place; self.arrival = arrival }
}

struct SwiftDataTintView: View {
    @Query private var visits: [Visit]
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView {
            List(visits) { visit in
                LabeledContent(visit.place) { Text(visit.arrival, style: .time) }
            }
            .tabItem { Label("Visits", systemImage: "mappin") }
            Text("Settings").tabItem { Label("Settings", systemImage: "gear") }
        }
        .tint(.accentColor)
        .task {
            guard visits.isEmpty else { return }
            let start = Calendar.current.startOfDay(for: .now)
            for (hour, place) in [(9, "Office"), (13, "Park"), (19, "Home")] {
                context.insert(Visit(place: place, arrival: start.addingTimeInterval(Double(hour) * 3600)))
            }
            let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: 50.85, longitude: 4.35), radius: 100, identifier: "home")
            region.notifyOnEntry = true
            let content = UNMutableNotificationContent()
            content.title = "Welcome home"
            let trigger = UNLocationNotificationTrigger(region: region, repeats: false)
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "home", content: content, trigger: trigger))
        }
    }
}

#Preview { SwiftDataTintView().modelContainer(for: Visit.self, inMemory: true) }
