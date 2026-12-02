import SwiftUI
import SwiftData

@main
struct EcutToolkitApp: App {
    @State private var viewModel = EcutViewModel()

    init() {
        NotificationScheduler.configureDelegate()
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            CourseEntity.self,
            CourseReminderEntity.self,
            GradeEntity.self,
            GrabTargetEntity.self
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(viewModel)
                .onAppear {
                    viewModel.attachModelContext(sharedModelContainer.mainContext)
                }
                .onOpenURL { url in
                    viewModel.attachModelContext(sharedModelContainer.mainContext)
                    viewModel.handleIncomingFileURL(url)
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
