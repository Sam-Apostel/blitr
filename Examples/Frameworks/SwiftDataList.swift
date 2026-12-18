// SwiftData in memory: a query that follows inserts from the view and from a model actor, and a number field.
import SwiftData
import SwiftUI

@Model final class Book {
    var title: String
    var pages: Int
    init(title: String, pages: Int) { self.title = title; self.pages = pages }
}

@ModelActor actor Librarian {
    func add(_ title: String, pages: Int) throws {
        modelContext.insert(Book(title: title, pages: pages))
        try modelContext.save()
    }
}

struct BookList: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Book> { $0.pages > 10 }, sort: \Book.pages, order: .reverse) private var books: [Book]
    @State private var pages: Int?

    var body: some View {
        List {
            Section {
                ForEach(books) { LabeledContent($0.title, value: "\($0.pages)") }
            } footer: {
                Text("\(books.count) books")
            }
            Section {
                TextField("Pages", value: $pages, format: .number)
                Button("Add") { context.insert(Book(title: "New book", pages: pages ?? 0)) }
            }
        }
        .task {
            context.insert(Book(title: "Harbours", pages: 320))
            context.insert(Book(title: "Leaflet", pages: 4))
            try? await Librarian(modelContainer: context.container).add("Found by the actor", pages: 64)
        }
    }
}

#Preview { BookList().modelContainer(for: Book.self, inMemory: true) }
