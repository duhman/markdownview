import AppKit
import SwiftUI

struct ContentView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    @SceneStorage("showEditor") private var showEditor = false
    @AppStorage("readerPointSize") private var pointSize = ReaderControls.defaultSize
    @State private var columns: NavigationSplitViewVisibility = .detailOnly
    @State private var navigation = ReaderNavigation()
    @StateObject private var state = MarkdownPreviewState()
    @State private var wrongFolder = false
    @State private var tableCapacity = 8

    private var folder: URL? { fileURL?.deletingLastPathComponent() }
    private var controls: ReaderControls {
        ReaderControls(navigation: navigation, showEditor: $showEditor, size: $pointSize)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            DocumentOutline(headings: state.preview?.headings ?? [], navigation: navigation)
                .navigationSplitViewColumnWidth(min: 170, ideal: 224, max: 360)
        } detail: {
            HSplitView {
                MarkdownPreviewView(
                    preview: state.preview, navigation: navigation, pointSize: CGFloat(pointSize),
                    showEditor: $showEditor, grantFolderAccess: chooseFolder
                )
                .frame(minWidth: 300)
                .onGeometryChange(for: Int.self) { [pointSize] geometry in
                    ReadingTextView.tableCapacity(width: geometry.size.width, size: CGFloat(pointSize))
                } action: { capacity in
                    tableCapacity = capacity
                    if state.preview?.needsTableReflow(to: capacity) == true { refresh(immediately: false) }
                }

                if showEditor {
                    MarkdownEditorView(text: $document.text, navigation: navigation, pointSize: CGFloat(pointSize))
                        .frame(minWidth: 300)
                }
            }
            .frame(minWidth: showEditor ? 610 : 380, minHeight: 360)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        navigation.find()
                    } label: {
                        Label("Find", systemImage: "magnifyingglass")
                    }
                    .help("Find (⌘F)")

                    Menu {
                        TextSizeButtons(controls: controls)
                    } label: {
                        Label("Text Size", systemImage: "textformat.size")
                    }
                    .menuIndicator(.hidden)
                    .help("Text Size")
                    .accessibilityValue("\(pointSize) points")

                    Button {
                        showEditor.toggle()
                    } label: {
                        Label(
                            showEditor ? "Hide Source Editor" : "Show Source Editor",
                            systemImage: showEditor ? "square.and.pencil.circle.fill" : "square.and.pencil")
                    }
                    .accessibilityLabel(showEditor ? "Hide Source Editor" : "Show Source Editor")
                    .help(showEditor ? "Hide Source Editor (⇧⌘E)" : "Show Source Editor (⇧⌘E)")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .focusedSceneValue(\.readerControls, controls)
        .onAppear {
            if fileURL == nil && document.text.isEmpty { showEditor = true }
            refresh()
        }
        .onChange(of: document.text) {
            refresh(immediately: false)
        }
        .onChange(of: columns, initial: true) {
            navigation.tracksScrolling = columns != .detailOnly
            navigation.didScroll()
        }
        .onChange(of: state.isParsing) {
            if !state.isParsing, state.preview?.needsTableReflow(to: tableCapacity) == true { refresh() }
        }
        .onChange(of: folder) { refresh() }
        .onChange(of: pointSize) { refresh() }
        .onChange(of: showEditor) {
            if !showEditor, let reader = navigation.reader { reader.window?.makeFirstResponder(reader) }
        }
        .onDisappear { state.cancel() }
        .alert("Choose the document’s folder", isPresented: $wrongFolder) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Select the folder containing this Markdown file to load its local images.")
        }
    }

    private func refresh(immediately: Bool = true) {
        state.scheduleParse(
            text: document.text, baseURL: folder, pointSize: CGFloat(pointSize),
            tableCapacity: tableCapacity, immediately: immediately
        )
    }

    private func chooseFolder() {
        guard let folder, let window = navigation.reader?.window else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = folder
        panel.prompt = "Allow Access"
        panel.message = "Select “\(folder.lastPathComponent)” to display local images for this session."
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            let selected = url.standardizedFileURL.resolvingSymlinksInPath()
            if selected == folder.standardizedFileURL.resolvingSymlinksInPath() {
                refresh()
            } else {
                wrongFolder = true
            }
        }
    }
}

private struct DocumentOutline: View {
    let headings: [MarkdownPreview.Heading]
    @ObservedObject var navigation: ReaderNavigation
    @State private var filter = ""

    private var matches: [MarkdownPreview.Heading] {
        filter.isEmpty ? headings : headings.filter { $0.title.localizedStandardContains(filter) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if headings.count > 10 || !filter.isEmpty {
                TextField("Filter Headings", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .padding([.horizontal, .top], 12)
            }
            let selection = Binding<Int?>(
                get: { navigation.currentHeadingID },
                set: { id in
                    if let heading = headings.first(where: { $0.id == id }) {
                        navigation.jump(to: heading)
                    }
                }
            )
            ScrollViewReader { proxy in
                List(selection: selection) {
                    Section("Outline") {
                        ForEach(matches) { heading in
                            Text(verbatim: heading.title)
                                .fontWeight(heading.level == 1 ? .semibold : .regular)
                                .padding(.leading, CGFloat(heading.level - 1) * 10)
                                .lineLimit(2)
                                .help(heading.title)
                                .accessibilityLabel("Heading \(heading.level), \(heading.title)")
                                .tag(heading.id)
                        }
                    }
                }
                .listStyle(.sidebar)
                .overlay {
                    if headings.isEmpty {
                        Text("No headings").foregroundStyle(.secondary)
                    } else if matches.isEmpty {
                        Text("No matching headings").foregroundStyle(.secondary)
                    }
                }
                .onChange(of: navigation.currentHeadingID) {
                    if filter.isEmpty, let id = navigation.currentHeadingID { proxy.scrollTo(id) }
                }
            }
        }
    }
}
