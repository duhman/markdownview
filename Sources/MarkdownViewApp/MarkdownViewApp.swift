import SwiftUI

@main
struct MarkdownViewApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            ContentView(
                document: file.$document,
                fileURL: file.fileURL
            )
        }
        .defaultSize(width: 960, height: 780)
        .windowStyle(.titleBar)
        .commands {
            SidebarCommands()
            ReaderCommands()
        }
    }
}
