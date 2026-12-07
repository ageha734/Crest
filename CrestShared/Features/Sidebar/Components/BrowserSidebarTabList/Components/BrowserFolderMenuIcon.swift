import SwiftUI

/// Native menus flatten styled SF Symbols into template images and leave out
/// drawn shapes altogether. Supply one original-color image so the
/// destination matches its folder in the sidebar.
struct BrowserFolderMenuIcon: View {
    // MARK: - Types

    /// What the icon draws.
    private enum Drawing {
        /// A symbol in the folder's color.
        case symbol(String)
        /// The folder as the sidebar draws it, with its own symbol.
        case folder(symbol: String)
    }

    // MARK: - Variables

    private let drawing: Drawing
    private let color: BrandColor

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    // MARK: - Initializers

    /// The symbol `systemName` in `color`.
    init(systemName: String, color: BrandColor) {
        drawing = .symbol(systemName)
        self.color = color
    }

    /// A folder drawn as the sidebar draws it, with `folderSymbol` in `color`.
    init(folderSymbol: String, color: BrandColor) {
        drawing = .folder(symbol: folderSymbol)
        self.color = color
    }

    // MARK: - Actions - Drawing

    var body: some View {
        let sized =
            content
            .font(.system(size: 14))
            .frame(width: 18, height: 18)
            .environment(\.colorScheme, colorScheme)
        if let image = artwork(for: sized) {
            image.renderingMode(.original)
        } else {
            sized
        }
    }

    @ViewBuilder private var content: some View {
        switch drawing {
        case .symbol(let systemName):
            Image(systemName: systemName).foregroundStyle(color.color)
        case .folder(let symbol):
            BrowserFolderArtwork(symbol: symbol, color: color)
        }
    }

    private func artwork(for content: some View) -> Image? {
        let renderer = ImageRenderer(content: content)
        renderer.scale = displayScale
        guard let image = renderer.cgImage else { return nil }
        return Image(decorative: image, scale: displayScale)
    }
}

#if DEBUG
    #Preview("Component") {
        HStack {
            BrowserFolderMenuIcon(systemName: "folder.fill", color: .ocean)
            BrowserFolderMenuIcon(folderSymbol: "folder", color: .ocean)
            BrowserFolderMenuIcon(folderSymbol: "star.fill", color: .ocean)
        }
        .padding()
    }
#endif
