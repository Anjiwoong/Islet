import AppKit
import SwiftUI
import IsletCore

// 펼친 아일랜드의 '받은 파일' 화면. 아일랜드는 항상 검은 바탕(다크)이다.

/// 받은 파일 목록 (끌어서 다른 앱·Finder 로, 더블클릭으로 열기, 보관함에 담기) | 오른쪽 모두 끌기·모두 보관함에·폴더 열기.
struct IslandDownloadsTab: View {
    @ObservedObject var store: DownloadsStore
    /// 보관함에 담기 (담은 개수).
    let onShelve: (([URL]) -> Int)?

    var body: some View {
        if store.items.isEmpty {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color.white.opacity(0.3))
                .overlay {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 20)).opacity(0.6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("새로 받은 파일 없음").font(.system(size: 13, weight: .semibold))
                            Text("다운로드 폴더에 파일이 생기면 여기에 모입니다").font(.system(size: 11)).opacity(0.6)
                        }
                    }
                }
        } else {
            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.items) { item in
                            DownloadTile(item: item, store: store, onShelve: onShelve)
                        }
                    }
                    .padding(.vertical, 2)
                }
                sideColumn
            }
            .onAppear { store.refresh() }
        }
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            FileDragSource(urls: store.items.map(\.url)) {
                chip("\(store.items.count)개 모두 끌기", symbol: "square.stack.3d.up.fill", strong: true)
            }
            .help("끌어서 다른 앱이나 Finder 에 한꺼번에 놓기")
            if let onShelve {
                Button { _ = onShelve(store.items.map(\.url)) } label: {
                    chip("모두 보관함에", symbol: "tray.and.arrow.down.fill", strong: false)
                }
                .buttonStyle(.plain)
                .help("파일 보관함에 담기 (원본은 그대로)")
            }
            Button { store.openFolder() } label: {
                chip("폴더 열기", symbol: "folder", strong: false)
            }
            .buttonStyle(.plain)
        }
        .frame(width: 116)
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func chip(_ title: String, symbol: String, strong: Bool) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 11, weight: strong ? .semibold : .regular))
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(strong ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// 받은 파일 하나: 아이콘 + 이름. 끌어내기, 더블클릭 열기, 마우스를 올리면 보관함에 담기 버튼.
private struct DownloadTile: View {
    let item: DownloadsStore.Arrival
    let store: DownloadsStore
    let onShelve: (([URL]) -> Int)?
    @State private var hovering = false

    var body: some View {
        FileDragSource(urls: [item.url], onDoubleClick: { store.open(item) }) {
            VStack(spacing: 3) {
                Image(nsImage: ShelfIcons.icon(for: item.url))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 42, height: 42)
                Text(item.name)
                    .font(.system(size: 10))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .truncationMode(.middle)
                    .frame(width: 66, height: 26, alignment: .top)
            }
            .padding(.top, 6).padding(.horizontal, 2)
            .frame(width: 72, height: 82)
            .background(Color.white.opacity(hovering ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .frame(width: 72, height: 82)
        .overlay(alignment: .topTrailing) {
            if hovering, let onShelve {
                Button { _ = onShelve([item.url]) } label: {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(4)
                        .background(Color.white.opacity(0.25), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(3)
                .help("보관함에 담기")
            }
        }
        .onHover { hovering = $0 }
        .help(item.path)
        .contextMenu {
            Button("열기") { store.open(item) }
            Button("Finder 에서 보기") { store.reveal(item) }
            if let onShelve { Button("보관함에 담기") { _ = onShelve([item.url]) } }
            Divider()
            Button("목록에서 빼기") { store.forget(item) }
        }
    }
}
