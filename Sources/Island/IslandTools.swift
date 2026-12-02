import SwiftUI
import IsletCore

// 펼친 아일랜드의 [음악 | 도구] 탭 머리줄과 도구 탭. 아일랜드는 항상 검은 바탕(다크)이다.

/// 작은 세그먼트 탭.
struct IslandTabBar: View {
    @Binding var tab: IslandTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(IslandTab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    Label(item.title, systemImage: item.symbol)
                        .font(.system(size: 11.5, weight: tab == item ? .semibold : .regular))
                        .foregroundStyle(.white.opacity(tab == item ? 1 : 0.65))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(tab == item ? Color.white.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// 잠자기 방지가 켜져 있을 때만 머리줄 오른쪽에 보이는 남은 시간.
struct KeepAwakePill: View {
    @ObservedObject var tools: QuickTools

    var body: some View {
        if tools.keepAwakeActive {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Label(tools.keepAwakeShortRemaining(at: context.date), systemImage: "cup.and.saucer.fill")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.orange)
            }
            .help("잠자기 방지 켜짐")
        }
    }
}

/// 도구 탭: 잠자기 방지 · 키보드 청소 / 입력기 · 앱 삭제 · 설정. (창 정렬은 단축키·설정에서만)
struct IslandToolsTab: View {
    @ObservedObject var tools: QuickTools

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                keepAwakeTile.frame(maxWidth: .infinity)
                keyboardCleanTile.frame(width: 140)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                inputTile
                actionTile("앱 삭제", symbol: "trash", tint: .red) { tools.openSettings(page: "uninstaller") }
                actionTile("설정", symbol: "gearshape.fill", tint: .gray) { tools.openSettings() }
            }
        }
    }

    private var keepAwakeTile: some View {
        let on = tools.keepAwakeActive
        return VStack(alignment: .leading, spacing: 7) {
            Button { tools.toggleKeepAwake() } label: {
                HStack(spacing: 8) {
                    IconCircle(symbol: on ? "cup.and.saucer.fill" : "cup.and.saucer", tint: on ? .orange : nil)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("잠자기 방지").font(.system(size: 12.5, weight: .semibold))
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(tools.keepAwakeStatus(at: context.date))
                                .font(.system(size: 11).monospacedDigit())
                                .opacity(0.6)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 4) {
                ForEach(tools.keepAwakeDurations) { duration in
                    let selected = on && tools.keepAwakeSelection == duration
                    Button { tools.activateKeepAwake(duration) } label: {
                        Text(duration.title == "무기한" ? "∞" : duration.title)
                            .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity).padding(.vertical, 3)
                            .foregroundStyle(selected ? Color.white : (on ? Color.black.opacity(0.75) : Color.white.opacity(0.8)))
                            .background(selected ? Color.orange : (on ? Color.black.opacity(0.07) : Color.white.opacity(0.1)),
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if on {
                    Button { tools.toggleKeepAwake() } label: {
                        Text("끄기").font(.system(size: 10.5)).padding(.horizontal, 7).padding(.vertical, 3)
                            .foregroundStyle(Color.black.opacity(0.75))
                            .background(Color.black.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(on ? Color.black : Color.white)
        .background(on ? Color.white.opacity(0.92) : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var keyboardCleanTile: some View {
        Button { tools.toggleKeyboardClean() } label: {
            VStack(alignment: .leading, spacing: 6) {
                IconCircle(symbol: "keyboard", tint: tools.keyboardCleanActive ? .orange : .teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text("키보드 청소").font(.system(size: 12.5, weight: .semibold))
                    Text(tools.keyboardCleanActive ? "청소 중 · 해제" : "\(tools.keyboardCleanSeconds)초 시작")
                        .font(.system(size: 11)).opacity(0.6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(10)
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var inputTile: some View {
        Button { tools.toggleInputSource() } label: {
            HStack(spacing: 8) {
                Text(tools.inputSourceLabel)
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(Color.indigo, in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text("입력기").font(.system(size: 12, weight: .semibold))
                    Text("클릭해 전환").font(.system(size: 10.5)).opacity(0.6)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tools.inputSourceName)
    }

    private func actionTile(_ title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                IconCircle(symbol: symbol, tint: tint, size: 28)
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct IconCircle: View {
    let symbol: String
    let tint: Color?
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint ?? Color.white.opacity(0.16), in: Circle())
    }
}
