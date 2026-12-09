import AppKit
import CoreBluetooth
import SwiftUI
import IsletCore

/// 첫 실행 안내 창. 처음 실행할 때 한 번 뜨고, 설정 '일반'에서 다시 볼 수 있다.
@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    private let state: OnboardingState
    private let model: OnboardingModel
    private var observing = false

    init(state: OnboardingState? = nil, clipboardRecording: OnboardingModel.Choice = .init(),
         clipboardHotKey: OnboardingModel.HotKeyChoice = .init(), openSettings: @escaping () -> Void) {
        self.state = state ?? OnboardingState()
        model = OnboardingModel(clipboardRecording: clipboardRecording, clipboardHotKey: clipboardHotKey)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: OnboardingView.size.width, height: OnboardingView.size.height),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Islet 시작하기"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        model.onFinish = { [weak self] in self?.close() }
        model.onOpenSettings = { [weak self] in
            self?.close()
            openSettings()
        }
        window.contentView = NSHostingView(rootView: OnboardingView(model: model))
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 처음 실행이면 띄운다.
    func showIfNeeded() {
        if state.shouldShowOnLaunch { show() }
    }

    func show() {
        model.restart()
        if !observing {
            observing = true
            PermissionMonitor.shared.beginObserving()
        }
        window?.center()
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    /// 완료하든 닫든 다시 자동으로 뜨지 않는다 (설정 '일반'에서 다시 볼 수 있음).
    func windowWillClose(_ notification: Notification) {
        state.markCompleted()
        if observing {
            observing = false
            PermissionMonitor.shared.endObserving()
        }
    }
}

@MainActor
final class OnboardingModel: ObservableObject {
    /// 안내에서 켜고 끄는 설정 하나 (읽기·쓰기).
    struct Choice {
        var get: () -> Bool = { false }
        var set: (Bool) -> Void = { _ in }
    }

    /// 안내에서 바꾸는 단축키 하나 (읽기·쓰기).
    struct HotKeyChoice {
        var get: () -> KeyCombo? = { nil }
        var set: (KeyCombo?) -> Void = { _ in }
    }

    @Published var flow = OnboardingFlow(featureCount: OnboardingContent.features.count)
    /// 클립보드 기록 팝업 단축키 (여기서 바로 바꿀 수 있다).
    @Published var clipboardHotKey: KeyCombo? {
        didSet { if clipboardHotKey != oldValue { hotKeyChoice.set(clipboardHotKey) } }
    }
    private let hotKeyChoice: HotKeyChoice
    /// 클립보드 기록 (기본 꺼짐 — 여기서 직접 켠다).
    @Published var clipboardRecording: Bool {
        didSet { if clipboardRecording != oldValue { clipboardChoice.set(clipboardRecording) } }
    }
    private let clipboardChoice: Choice
    var onFinish: () -> Void = {}
    var onOpenSettings: () -> Void = {}

    init(clipboardRecording: Choice = .init(), clipboardHotKey: HotKeyChoice = .init()) {
        clipboardChoice = clipboardRecording
        hotKeyChoice = clipboardHotKey
        self.clipboardRecording = clipboardRecording.get()
        self.clipboardHotKey = clipboardHotKey.get()
    }

    func restart() {
        flow = OnboardingFlow(featureCount: OnboardingContent.features.count)
        clipboardRecording = clipboardChoice.get()
        clipboardHotKey = hotKeyChoice.get()
    }
}

/// 안내 문구.
enum OnboardingContent {
    struct Feature {
        let symbol: String
        let tint: Color
        let title: String
        let summary: String
        let points: [(symbol: String, text: String)]
    }

    static let features: [Feature] = [
        Feature(symbol: "capsule.fill", tint: Color(white: 0.12), title: "노치가 아일랜드가 됩니다",
                summary: "화면 위 노치 자리에 작은 섬이 생깁니다. 마우스를 올리면 펼쳐지고, 평소엔 노치처럼 조용히 있습니다.",
                points: [("music.note", "지금 재생 중인 음악을 보고 바로 제어"),
                         ("speaker.wave.2.fill", "볼륨·밝기·충전·입력기 변화를 노치 양옆에 잠깐 표시"),
                         ("app.badge", "다른 앱 알림을 노치 아래 카드로"),
                         ("tray.full", "파일을 노치로 끌어 와 잠깐 보관하고, 필요할 때 끌어내기")]),
        Feature(symbol: "rectangle.split.2x1", tint: .green, title: "창과 앱을 키보드로",
                summary: "자주 하는 창 정리와 앱 전환을 단축키 하나로 끝냅니다.",
                points: [("magnifyingglass", "⌥Space 검색창 — 앱·파일·열린 창·명령을 찾고 계산까지 (초성·한영 자판 오타도 알아봄)"),
                         ("rectangle.lefthalf.inset.filled", "단축키나 화면 가장자리로 끌어 창을 반·사분면에 정렬"),
                         ("square.on.square", "창 미리보기가 있는 앱 스위처 — 전환하면서 W·M·H·Q 로 창 닫기·최소화·숨기기·종료"),
                         ("square.grid.2x2", "앱마다 실행 단축키와 입력기 지정"),
                         ("trash", "앱과 남은 설정 파일까지 함께 삭제")]),
        Feature(symbol: "bolt.fill", tint: .orange, title: "손이 가는 작은 도구",
                summary: "메뉴바 아이콘을 누르면 자주 쓰는 도구가 패널로 열립니다.",
                points: [("doc.on.clipboard", "복사한 글·이미지·파일 기록 — 단축키로 찾아 서식째 또는 글만 붙여넣기 (직접 켤 때만)"),
                         ("cup.and.saucer", "정한 시간 동안 잠자기 방지"),
                         ("keyboard", "키보드를 잠시 잠그고 닦는 키보드 청소"),
                         ("lock.shield", "모든 기록은 이 Mac 에만 저장")]),
        Feature(symbol: "sparkles", tint: .blue, title: "원하면 더 켜 보세요",
                summary: "처음에는 꺼 둔 기능입니다. 설정에서 하나씩 켤 수 있습니다.",
                points: [("arrow.down.circle", "받은 파일 — 다운로드가 끝나면 노치에서 바로 끌어 쓰기 (다운로드 폴더 접근을 한 번 묻습니다)"),
                         ("speaker.wave.2", "볼륨·밝기 표시를 시스템 표시 대신 아일랜드 하나로 (손쉬운 사용 필요)"),
                         ("mic.slash", "⌃⌥⌘M 으로 마이크 끄고 켜기는 바로 쓸 수 있고, 앱이 마이크·카메라를 쓰기 시작할 때 알림은 켤 때만")]),
    ]

    struct PermissionInfo {
        let reason: String
        let uses: [String]
        let note: String?
    }

    static func info(_ permission: Permission) -> PermissionInfo {
        switch permission {
        case .accessibility:
            PermissionInfo(reason: "다른 앱의 창을 옮기고 크기를 바꾸거나, 클립보드 기록에서 고른 항목을 붙여넣으려면 필요합니다. 화면 내용을 저장하거나 밖으로 보내지 않습니다.",
                           uses: ["창 정렬", "앱 스위처", "키보드 청소", "다른 앱 알림 표시", "클립보드 붙여넣기", "볼륨·밝기 키를 아일랜드로 (선택)"], note: nil)
        case .inputMonitoring:
            PermissionInfo(reason: "키보드 청소 중 키 입력을 막고, 앱 스위처 단축키를 감지하는 데 쓰입니다. 입력한 내용은 기록하지 않습니다.",
                           uses: ["키보드 청소", "앱 스위처"], note: "허용하지 않아도 대부분의 기능은 손쉬운 사용 권한만으로 동작합니다.")
        case .screenRecording:
            PermissionInfo(reason: "앱 스위처에서 창 미리보기 이미지와 다른 앱 창 제목을 보여 주려면 필요합니다. 화면을 녹화하거나 저장하지 않습니다.",
                           uses: ["앱 스위처 창 미리보기"], note: "허용한 뒤 Islet 을 다시 시작해야 반영될 수 있습니다.")
        case .bluetooth:
            PermissionInfo(reason: "이어폰·키보드 같은 블루투스 기기가 연결되거나 끊길 때 아일랜드에 알려 주려면 필요합니다.",
                           uses: ["아일랜드 기기 연결 알림"], note: nil)
        }
    }
}

struct OnboardingView: View {
    static let size = CGSize(width: 620, height: 520)
    @ObservedObject var model: OnboardingModel
    @ObservedObject private var permissions = PermissionMonitor.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                page(model.flow.step)
                    .id(model.flow.step)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 44)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.background)
        .animation(.easeInOut(duration: 0.22), value: model.flow.index)
    }

    // MARK: 머리줄: 진행 점 + 건너뛰기

    private var header: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(model.flow.steps.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == model.flow.index ? Color.accentColor : (i < model.flow.index ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.25)))
                        .frame(width: i == model.flow.index ? 18 : 6, height: 6)
                }
            }
            Spacer()
            if !model.flow.isLast {
                Button("안내 건너뛰기") { model.flow.skipToEnd() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 38)
        .padding(.bottom, 6)
    }

    // MARK: 아래 버튼

    private var footer: some View {
        HStack {
            if !model.flow.isFirst && !model.flow.isLast {
                Button("이전") { model.flow.back() }
                    .controlSize(.large)
            }
            Spacer()
            switch model.flow.step {
            case .done:
                Button("설정 열기") { model.onOpenSettings() }
                    .controlSize(.large)
                Button("시작하기") { model.onFinish() }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case .permission(let p) where !permissions.isGranted(p):
                Button("나중에 하기") { model.flow.next() }
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            case .welcome:
                Button("둘러보기") { model.flow.next() }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            default:
                Button("다음") { model.flow.next() }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }

    // MARK: 페이지

    @ViewBuilder
    private func page(_ step: OnboardingFlow.Step) -> some View {
        switch step {
        case .welcome: welcome
        case .feature(let i): featurePage(OnboardingContent.features[i])
        case .recordingChoice: recordingChoicePage
        case .permission(let p): permissionPage(p)
        case .done: done
        }
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
            Text("Islet 에 오신 것을 환영합니다")
                .font(.system(size: 26, weight: .bold))
            Text("노치를 쓸모 있는 공간으로 바꾸고,\n창·앱·클립보드를 빠르게 다루는 메뉴바 도구 모음입니다.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("1분이면 둘러보고 필요한 권한을 켤 수 있어요.")
                .font(.callout)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
    }

    private func featurePage(_ feature: OnboardingContent.Feature) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                SettingsIcon(symbol: feature.symbol, tint: feature.tint, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(feature.title).font(.system(size: 22, weight: .bold))
                    Text(feature.summary).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(feature.points.enumerated()), id: \.offset) { i, point in
                    if i > 0 { Divider().padding(.leading, 44) }
                    HStack(spacing: 12) {
                        Image(systemName: point.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(feature.tint == Color(white: 0.12) ? Color.primary : feature.tint)
                            .frame(width: 28)
                        Text(point.text)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 기록을 남기는 기능은 기본으로 꺼 두고 여기서 직접 켠다.
    private var recordingChoicePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                SettingsIcon(symbol: "doc.on.clipboard", tint: .blue, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text("클립보드 기록을 켤까요?").font(.system(size: 22, weight: .bold))
                    Text("켜 두면 복사한 글·이미지·파일을 기록해 두고 단축키로 열어 다시 붙여넣을 수 있습니다.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $model.clipboardRecording) {
                    Text("클립보드 기록 사용").font(.headline)
                }
                .toggleStyle(.switch)
                if model.clipboardRecording {
                    Divider()
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("기록 열기 단축키")
                            Text("다른 앱이 쓰는 조합과 겹치면 그 앱의 동작이 막히므로 경고를 보여 줍니다.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        ShortcutRecorder(combo: model.clipboardHotKey, owner: "클립보드 기록") { model.clipboardHotKey = $0 }
                    }
                }
            }
            .padding(14)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                Label("기록은 이 Mac 에만, 본인만 읽을 수 있게 저장되고 7일이 지나면 지워집니다 (설정에서 바꿀 수 있음).", systemImage: "lock.shield")
                Label("비밀번호 관리자가 '기록하지 말 것'으로 표시한 복사와 비밀번호처럼 보이는 글은 건너뜁니다.", systemImage: "eye.slash")
                Label("나중에 설정 › 클립보드 기록에서 언제든 켜고 끌 수 있습니다.", systemImage: "gearshape")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func permissionPage(_ permission: Permission) -> some View {
        let info = OnboardingContent.info(permission)
        let granted = permissions.isGranted(permission)
        let position = model.flow.permissionPosition(of: permission)
        return VStack(alignment: .leading, spacing: 16) {
            if let position {
                Text("권한 \(position.index) / \(position.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                SettingsIcon(symbol: permission.symbol, tint: granted ? .green : .orange, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(permission.title).font(.system(size: 22, weight: .bold))
                    statusLabel(granted)
                }
            }
            Text(info.reason)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("이 권한을 쓰는 기능").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                FlowChips(items: info.uses)
            }
            HStack(spacing: 12) {
                if granted {
                    Label("허용되었습니다", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Button {
                        // 블루투스는 처음엔 시스템이 바로 묻는다(이미 거부했으면 시스템 설정에서). 나머지는 시스템 설정에서 켠다.
                        let askedBefore = permission != .bluetooth || CBManager.authorization != .notDetermined
                        permission.request()
                        if askedBefore { permission.openSystemSettings() }
                    } label: {
                        Label("허용하기", systemImage: "hand.tap")
                            .frame(minWidth: 120)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    Text("시스템 설정에서 Islet 을 켜면 여기 표시가 바로 바뀝니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: granted)
            if let note = info.note {
                Label(note, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusLabel(_ granted: Bool) -> some View {
        Label(granted ? "허용됨" : "아직 허용되지 않음", systemImage: granted ? "checkmark.circle.fill" : "circle.dashed")
            .font(.caption.weight(.medium))
            .foregroundStyle(granted ? .green : .orange)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background((granted ? Color.green : Color.orange).opacity(0.13), in: Capsule())
    }

    private var done: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundStyle(.green)
            Text("준비가 끝났어요").font(.system(size: 26, weight: .bold))
            HStack(spacing: 8) {
                ForEach(OnboardingFlow.permissions, id: \.self) { p in
                    let ok = permissions.isGranted(p)
                    Label(p.title, systemImage: ok ? "checkmark.circle.fill" : "minus.circle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ok ? Color.green : Color.secondary)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background((ok ? Color.green : Color.secondary).opacity(0.12), in: Capsule())
                }
            }
            VStack(spacing: 6) {
                Text("메뉴바의 캡슐 아이콘을 누르면 도구 패널이 열리고, 노치에 마우스를 올리면 아일랜드가 펼쳐집니다.")
                Text("노치·메뉴바 구성은 설정에서 바꿀 수 있어요.")
                    .fontWeight(.semibold)
                Text("허용하지 않은 권한은 나중에 설정 › 일반에서 켤 수 있습니다.")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 줄바꿈되는 작은 칩 목록.
struct FlowChips: View {
    let items: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.caption)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
            }
        }
    }
}

/// 가로로 채우다 넘치면 다음 줄로.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty && rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
