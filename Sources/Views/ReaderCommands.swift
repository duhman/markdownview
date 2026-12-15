import SwiftUI

struct ReaderControls: FocusedValueKey {
    typealias Value = ReaderControls

    static let defaultSize = 17
    static let sizes = 12...32

    let navigation: ReaderNavigation
    @Binding var showEditor: Bool
    @Binding var size: Int
}

extension FocusedValues {
    var readerControls: ReaderControls? {
        get { self[ReaderControls.self] }
        set { self[ReaderControls.self] = newValue }
    }
}

struct ReaderCommands: Commands {
    @FocusedValue(\.readerControls) private var controls

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button(controls?.showEditor == true ? "Hide Source Editor" : "Show Source Editor") {
                controls?.showEditor.toggle()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(controls == nil)
            Divider()
            TextSizeButtons(controls: controls)
        }

        CommandGroup(after: .textEditing) {
            Button("Find…") { controls?.navigation.find() }
                .keyboardShortcut("f")
                .disabled(controls == nil)
            Button("Find Next") { controls?.navigation.find(.nextMatch) }
                .keyboardShortcut("g")
                .disabled(controls == nil)
            Button("Find Previous") { controls?.navigation.find(.previousMatch) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(controls == nil)
        }
    }
}

struct TextSizeButtons: View {
    let controls: ReaderControls?

    var body: some View {
        Button("Larger Text") { controls?.size += 1 }
            .keyboardShortcut("+")
            .disabled((controls?.size ?? .max) >= ReaderControls.sizes.upperBound)
        Button("Smaller Text") { controls?.size -= 1 }
            .keyboardShortcut("-")
            .disabled((controls?.size ?? .min) <= ReaderControls.sizes.lowerBound)
        Button("Actual Size") { controls?.size = ReaderControls.defaultSize }
            .keyboardShortcut("0")
            .disabled(controls == nil || controls?.size == ReaderControls.defaultSize)
    }
}
