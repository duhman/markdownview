# MarkdownView

Open a local Markdown file on your Mac and start reading. MarkdownView puts the rendered document in a centered, selectable column. Open the outline to jump between sections, or show the source editor beside the preview to make a change.

The app uses SwiftUI, AppKit, and Foundation. It has no third-party dependencies and works offline.

## Build and open

Use macOS 15 or newer with a macOS SDK and Swift 6.1 or newer.

```bash
git clone https://github.com/duhman/markdownview.git
cd markdownview
./build_app.sh release
open -a "$PWD/MarkdownView.app" README.md
```

To install in Applications, run `./build_app.sh release --install`. The script builds for the current Mac, signs the sandboxed bundle ad hoc, and verifies the signature before installation. This local build is not notarized for distribution.

In Finder, use **Open With → MarkdownView** on a `.md`, `.markdown`, or `.mdown` file. The installer leaves your default app preference alone.

## Read and edit

| Action | Shortcut |
| --- | --- |
| Open a file | ⌘O |
| Create a document with the editor focused | ⌘N |
| Show or hide the outline | ⌃⌘S |
| Find in the active pane | ⌘F |
| Next or previous match | ⌘G or ⇧⌘G |
| Increase or decrease text size | ⌘+ or ⌘− |
| Reset to 17 points | ⌘0 |
| Show or hide the source editor | ⇧⌘E |
| Save | ⌘S |

The outline follows the current section. For documents with more than ten headings, type in **Filter Headings** to narrow the list. You can also follow [links to headings](#build-and-open) inside a document. The reader exposes headings to the accessibility rotor.

Text size is shared across windows. The preview stays in place while you type and refreshes after a short pause. Hiding the source pane preserves the insertion point and undo history.

## Markdown support

The preview formats headings, paragraphs, links, lists, task markers, quotes, code, emphasis, strikethrough, and pipe tables. Task markers are read-only in the preview. Edit the source to change them. If a table is too wide for the pane, each row becomes a list of labeled values. Exceptionally large tables show the original source to bound layout work.

MarkdownView reads and saves UTF-8. It preserves an existing byte order mark and rejects invalid UTF-8 to avoid silently replacing text. The preview mode depends on the size of the source text.

| UTF-8 size | Preview |
| --- | --- |
| Through 1,000,000 bytes | Full formatting, heading outline, and local images |
| 1,000,001 through 4,000,000 bytes | Inline formatting with the original line breaks and visible block syntax |
| Over 4,000,000 bytes | Original Markdown in a monospaced font |

Find, text selection, and source editing work in all three modes. Preview formatting never changes the saved source.

## Images and links

Opening a document grants access to that file. If its local images need additional access, click **Choose Folder** and select the folder containing the Markdown file. The grant is for the current session. A link to a neighboring Markdown document may also ask you to select the file.

Relative images must resolve inside the document’s folder. The reader downsamples up to 12 raster images per preview and scales them to fit the pane. Supported formats include PNG, JPEG, GIF, HEIC, HEIF, WebP, TIFF, and BMP. Missing and unsupported images keep their text labels.

Remote images appear as links and are never downloaded by the preview. Web and email links open in the system handler when you follow them.

## Development

```bash
swift test
swift test -c release
xcrun swift-format lint --strict --recursive Sources Tests
swift build -c release
./build_app.sh release
codesign --verify --strict MarkdownView.app
```

The tests cover file round trips, rendering, local image access, accessibility, reading position, and cancellation of obsolete preview work. To check sandbox prompts and Finder integration, open the signed app bundle.

[MIT license](LICENSE)
