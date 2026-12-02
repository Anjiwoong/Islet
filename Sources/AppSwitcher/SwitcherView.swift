import AppKit
import SwiftUI

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var items: [SwitcherItem] = []
    @Published var selection = SwitcherSelection(count: 0, columns: 1)
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var showThumbnails = true
    var onPick: ((Int) -> Void)?

    var selectedItem: SwitcherItem? {
        items.indices.contains(selection.index) ? items[selection.index] : nil
    }
}

enum SwitcherMetrics {
    static let padding: CGFloat = 16
    static let spacing: CGFloat = 10

    static func tileSize(thumbnails: Bool) -> CGSize {
        thumbnails ? CGSize(width: 220, height: 180) : CGSize(width: 120, height: 120)
    }
}

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        let tile = SwitcherMetrics.tileSize(thumbnails: model.showThumbnails)
        let columns = Array(repeating: GridItem(.fixed(tile.width), spacing: SwitcherMetrics.spacing), count: model.selection.columns)
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: columns, spacing: SwitcherMetrics.spacing) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        SwitcherTile(item: item,
                                     thumbnail: item.candidate.windowID.flatMap { model.thumbnails[$0] },
                                     showThumbnail: model.showThumbnails,
                                     isSelected: index == model.selection.index,
                                     size: tile)
                            .id(item.id)
                            .onTapGesture { model.onPick?(index) }
                    }
                }
                .padding(SwitcherMetrics.padding)
            }
            .onChange(of: model.selection.index) { _, _ in
                if let id = model.selectedItem?.id { proxy.scrollTo(id) }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.15)))
    }
}

private struct SwitcherTile: View {
    let item: SwitcherItem
    let thumbnail: NSImage?
    let showThumbnail: Bool
    let isSelected: Bool
    let size: CGSize

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                // 칸 크기는 고정. 썸네일이 없으면 아이콘 자리표시, 생기면 그 위로 페이드인.
                ZStack {
                    Image(nsImage: item.icon)
                        .resizable()
                        .frame(width: showThumbnail ? 72 : 64, height: showThumbnail ? 72 : 64)
                        .opacity(showThumbnail && thumbnail != nil ? 0 : 1)
                    if showThumbnail, let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showThumbnail, thumbnail != nil {
                    Image(nsImage: item.icon).resizable().frame(width: 32, height: 32).offset(x: 6, y: 6)
                        .transition(.opacity)
                }
                if let badge {
                    Image(systemName: badge)
                        .font(.caption.bold())
                        .padding(4)
                        .background(.thinMaterial, in: Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .frame(maxHeight: .infinity)

            Text(item.title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .lineLimit(showThumbnail ? 2 : 1)
                .multilineTextAlignment(.center)
                .frame(height: showThumbnail ? 28 : 14)
        }
        .padding(8)
        .frame(width: size.width, height: size.height)
        .background(isSelected ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(Rectangle())
        .help("\(item.appName) — \(item.title)")
    }

    private var badge: String? {
        switch item.candidate.kind {
        case .minimized: "minus"
        case .otherSpace: "square.on.square"
        case .appOnly: "app.dashed"
        case .visible: nil
        }
    }
}
