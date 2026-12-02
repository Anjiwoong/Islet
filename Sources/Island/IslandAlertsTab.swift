import SwiftUI
import IsletCore

/// 알림 탭: 받은 다른 앱 알림을 앱별로 묶어 보여 준다.
/// 항목을 누르면 그 앱(배너가 아직 있으면 그 대화)을 열고, ×·왼쪽으로 밀기로 하나씩, 앱 머리줄의 ×로 앱별, 오른쪽 '모두 지우기'로 전부 지운다.
struct IslandAlertsTab: View {
    @ObservedObject var inbox: NotificationInbox

    var body: some View {
        if inbox.items.isEmpty {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color.white.opacity(0.3))
                .overlay {
                    HStack(spacing: 10) {
                        Image(systemName: "bell.slash").font(.system(size: 20)).opacity(0.6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("받은 알림 없음").font(.system(size: 13, weight: .semibold))
                            Text("다른 앱 알림이 오면 여기에 앱별로 모입니다").font(.system(size: 11)).opacity(0.6)
                        }
                    }
                }
        } else {
            HStack(spacing: 10) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(inbox.groups) { group in
                            AlertGroupView(group: group, inbox: inbox)
                        }
                    }
                }
                sideColumn
            }
            .onAppear { inbox.markAllRead() }
            .onChange(of: inbox.items.first?.id) { _, _ in inbox.markAllRead() }
        }
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("\(inbox.items.count)개 · \(inbox.groups.count)개 앱", systemImage: "bell.fill")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .padding(.horizontal, 9).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Button { inbox.clear() } label: {
                Label("모두 지우기", systemImage: "xmark.circle")
                    .font(.system(size: 11))
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("목록을 비웁니다 (아직 떠 있는 배너는 알림 센터에서도 닫힘)")
        }
        .frame(width: 112)
        .frame(maxHeight: .infinity, alignment: .center)
    }
}

/// 앱 하나의 묶음: 머리줄(아이콘 · 앱 이름 · 개수 · ×) + 알림들.
private struct AlertGroupView: View {
    let group: NotificationInbox.Group
    let inbox: NotificationInbox

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                AppIconView(bundleIdentifier: group.appBundleIdentifier, size: 14)
                Text(group.appName).font(.system(size: 11, weight: .semibold)).opacity(0.8).lineLimit(1)
                Text("\(group.items.count)").font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.white.opacity(0.14), in: Capsule())
                Spacer(minLength: 4)
                Button { withAnimation(.easeInOut(duration: 0.18)) { _ = inbox.removeGroup(group.id) } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .frame(width: 16, height: 16)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .help("\(group.appName) 알림 모두 지우기")
            }
            ForEach(group.items) { item in
                AlertRow(item: item, inbox: inbox)
            }
        }
    }
}

/// 알림 한 줄: 보낸 이 · 본문 · 시간. 마우스를 올리면 ×, 왼쪽으로 밀면 지우기.
private struct AlertRow: View {
    let item: NotificationInbox.Item
    let inbox: NotificationInbox
    @State private var hovering = false
    @State private var offset: CGFloat = 0
    static let swipeThreshold: CGFloat = 70

    var body: some View {
        ZStack(alignment: .trailing) {
            // 밀 때 뒤에 보이는 지우기 표시
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.red.opacity(min(1, -offset / Self.swipeThreshold) * 0.8))
                .overlay(alignment: .trailing) {
                    Image(systemName: "trash.fill").font(.system(size: 11)).padding(.trailing, 10).opacity(offset < -10 ? 1 : 0)
                }
            row
                .offset(x: offset)
                .gesture(DragGesture(minimumDistance: 8)
                    .onChanged { v in offset = min(0, v.translation.width) }
                    .onEnded { v in
                        if v.translation.width < -Self.swipeThreshold {
                            withAnimation(.easeOut(duration: 0.15)) { offset = -400 }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { _ = inbox.remove(item.id) }
                        } else {
                            withAnimation(.spring(response: 0.25)) { offset = 0 }
                        }
                    })
        }
        .onHover { hovering = $0 }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Button { inbox.open(item) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        if !item.isRead { Circle().fill(Color.red).frame(width: 5, height: 5) }
                        Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Self.timeText(item.date)).font(.system(size: 10).monospacedDigit()).opacity(0.5)
                    }
                    if !item.message.isEmpty {
                        Text(item.message).font(.system(size: 11)).opacity(0.7).lineLimit(1).truncationMode(.tail)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("눌러서 \(item.appName) 열기")
            if hovering {
                Button { withAnimation(.easeInOut(duration: 0.15)) { _ = inbox.remove(item.id) } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .frame(width: 16, height: 16)
                        .background(Color.white.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .help("지우기")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// 오늘이면 "오후 3:24", 아니면 "12/1 오후 3:24".
    static func timeText(_ date: Date, now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "a h:mm" : "M/d a h:mm"
        return f.string(from: date)
    }
}

/// 번들 ID 의 앱 아이콘 (모르면 기본 아이콘).
struct AppIconView: View {
    let bundleIdentifier: String?
    var size: CGFloat = 26

    var body: some View {
        Group {
            if let bid = bundleIdentifier, let icon = IslandAppIcons.icon(for: bid) {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                Image(systemName: "app.badge").resizable().scaledToFit().padding(size * 0.12)
            }
        }
        .frame(width: size, height: size)
    }
}
