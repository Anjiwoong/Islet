import ApplicationServices
import CoreGraphics
import Foundation
import IsletCore

/// 배너 창 위치 판단 (순수 로직 — 테스트 대상). 좌표는 접근성·CG 전역 좌표(주 화면 왼쪽 위 원점, y 아래로).
enum BannerPlacement {
    /// 배너 창을 숨길 때 옮기는 y. 이보다 위(작은 값)에 있는 창은 Islet 이 숨겨 둔 것으로 본다.
    static let hiddenY: CGFloat = -30_000
    static let hiddenThreshold: CGFloat = -10_000

    /// Islet 이 숨겨 둔 위치인지 (시작할 때 되돌릴 대상).
    static func isHiddenByIslet(_ origin: CGPoint) -> Bool { abs(origin.y - hiddenY) < 1 }

    /// 창이 어느 화면과도 겹치지 않으면 false (이미 화면 밖으로 옮겨진 위치).
    static func isOnScreen(origin: CGPoint, size: CGSize, screens: [CGRect]) -> Bool {
        guard origin.y > hiddenThreshold else { return false }
        let frame = CGRect(origin: origin, size: CGSize(width: max(size.width, 1), height: max(size.height, 1)))
        return screens.contains { $0.intersects(frame) }
    }

    /// 화면 밖 위치를 대신할 기본 위치: 주 화면 오른쪽 위 (배너가 뜨는 자리).
    static func defaultOrigin(size: CGSize, screens: [CGRect]) -> CGPoint {
        guard let primary = screens.first else { return .zero }
        return CGPoint(x: max(primary.minX, primary.maxX - size.width), y: primary.minY)
    }

    /// 숨기기 전 '원래 위치'로 기억할 값. 읽은 위치가 화면 안이면 그대로,
    /// 이미 화면 밖이면(지난번 비정상 종료 등) 저장해 둔 위치, 그것도 화면 밖이거나 없으면 기본 위치.
    static func originalOrigin(read: CGPoint, size: CGSize, saved: CGPoint?, screens: [CGRect]) -> CGPoint {
        if isOnScreen(origin: read, size: size, screens: screens) { return read }
        if let saved, isOnScreen(origin: saved, size: size, screens: screens) { return saved }
        return defaultOrigin(size: size, screens: screens)
    }
}

/// 숨긴 배너 창의 원래 위치를 UserDefaults 에 둔다. Islet 이 강제 종료·충돌해도 다음 시작 때 되돌릴 수 있게.
struct HiddenBannerOriginStore: @unchecked Sendable {
    static let key = "island.hiddenBannerOrigin"
    let defaults: UserDefaults

    func load() -> CGPoint? {
        guard let values = defaults.array(forKey: Self.key) as? [Double], values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    func save(_ origin: CGPoint) {
        defaults.set([Double(origin.x), Double(origin.y)], forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }
}

/// 알림 센터 배너 창을 화면 밖으로 옮기고 되돌리기. NotificationMirror 의 접근성 큐에서만 부른다.
final class BannerHider: @unchecked Sendable {
    private let store: HiddenBannerOriginStore
    /// 화면 밖으로 옮긴 창 → 원래 위치.
    private var moved: [(window: AXUIElement, origin: CGPoint)] = []
    /// 화면 목록 (테스트에서 바꿀 수 있게).
    var screens: () -> [CGRect] = BannerHider.activeDisplayBounds

    init(store: HiddenBannerOriginStore) {
        self.store = store
    }

    func moveAway(_ window: AXUIElement) {
        guard !moved.contains(where: { CFEqual($0.window, window) }) else { return }
        guard let read = Self.point(window, kAXPositionAttribute) else { return }
        let size = Self.size(window) ?? .zero
        let origin = BannerPlacement.originalOrigin(read: read, size: size, saved: store.load(), screens: screens())
        var away = CGPoint(x: origin.x, y: BannerPlacement.hiddenY)
        // 옮기기 전에 원래 위치를 저장해 둔다 (옮긴 직후 죽어도 다음 시작 때 되돌린다).
        store.save(origin)
        guard let target = AXValueCreate(.cgPoint, &away),
              AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, target) == .success else {
            if moved.isEmpty { store.clear() }
            return
        }
        moved.append((window, origin))
    }

    func restore() {
        for (window, origin) in moved { Self.setPosition(window, origin) }
        moved.removeAll()
        store.clear()
    }

    /// 시작할 때 한 번: 화면 밖에 남은 알림 센터 창(지난번 비정상 종료)을 저장된 위치나 기본 위치로 되돌린다.
    func recover(app: AXUIElement) {
        let saved = store.load()
        let screens = screens()
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
           let windows = value as? [AXUIElement] {
            for window in windows {
                // Islet 이 옮겨 두는 바로 그 자리(y = -30000)에 있는 창만 되돌린다 (다른 이유로 화면 밖에 둔 시스템 창은 건드리지 않음).
                guard let position = Self.point(window, kAXPositionAttribute), BannerPlacement.isHiddenByIslet(position) else { continue }
                let size = Self.size(window) ?? .zero
                let target = BannerPlacement.originalOrigin(read: position, size: size, saved: saved, screens: screens)
                Self.setPosition(window, target)
                IsletLog.notifications.info("화면 밖에 남은 알림 배너 창을 제자리로 되돌림")
            }
        }
        if moved.isEmpty { store.clear() }
    }

    // MARK: 도우미

    static func activeDisplayBounds() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        let main = CGMainDisplayID()
        let active = Array(ids.prefix(Int(count)))
        // 주 화면을 맨 앞에.
        let list = active.filter { $0 == main } + active.filter { $0 != main }
        return list.map(CGDisplayBounds)
    }

    private static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func size(_ element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }

    private static func setPosition(_ window: AXUIElement, _ origin: CGPoint) {
        var point = origin
        if let value = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
    }
}
