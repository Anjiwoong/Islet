import AppKit
import IsletCore

/// 시스템 색인(Spotlight 메타데이터)으로 홈 폴더의 파일·폴더를 이름으로 찾는다.
///
/// 검색어가 바뀌면 이전 검색을 멈추고 새로 시작하며, 처음 모은 결과만 쓰고 바로 멈춘다(계속 지켜보지 않음).
/// 검색창이 닫혀 있으면 아무것도 돌지 않는다.
@MainActor
final class FileSearch {
    struct Hit: Equatable {
        let path: String
        let name: String
        let isFolder: Bool
    }

    /// 한 번에 모을 최대 개수 (점수를 매겨 일부만 보여 준다).
    static let gatherLimit = 300

    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var timeout: DispatchWorkItem?
    private var generation = 0

    /// 검색. 끝나면 메인 스레드에서 `completion` 을 한 번 부른다 (그사이 새 검색이 시작되면 부르지 않음).
    func search(terms: [String], completion: @escaping ([Hit]) -> Void) {
        cancel()
        let terms = terms.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 2 }
        guard !terms.isEmpty else { completion([]); return }
        generation += 1
        let current = generation

        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        query.predicate = Self.predicate(for: terms)
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        query.notificationBatchingInterval = 0.05
        self.query = query

        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.generation == current, let query = self.query else { return }
            query.disableUpdates()
            let hits = Self.hits(from: query)
            self.cancel()
            completion(hits)
        }
        observers.append(NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { _ in
            MainActor.assumeIsolated { finish() }
        })
        // 색인이 느리면 모인 만큼만 보여 준다.
        let timeout = DispatchWorkItem { MainActor.assumeIsolated { finish() } }
        self.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: timeout)
        if !query.start() {
            cancel()
            completion([])
        }
    }

    func cancel() {
        timeout?.cancel()
        timeout = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        query?.stop()
        query = nil
    }

    /// 이름(표시 이름)에 검색어가 들어 있는 파일·폴더. 앱은 앱 목록에서 따로 찾으므로 뺀다.
    static func predicate(for terms: [String]) -> NSPredicate {
        let names = terms.map { NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemDisplayNameKey, "*\(escape($0))*") }
        let nameMatch = names.count == 1 ? names[0] : NSCompoundPredicate(orPredicateWithSubpredicates: names)
        let notApp = NSPredicate(format: "%K != %@", NSMetadataItemContentTypeKey, "com.apple.application-bundle")
        return NSCompoundPredicate(andPredicateWithSubpredicates: [nameMatch, notApp])
    }

    /// LIKE 의 와일드카드 글자를 글자 그대로 찾도록.
    static func escape(_ term: String) -> String {
        term.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "*", with: "\\*").replacingOccurrences(of: "?", with: "\\?")
    }

    private static func hits(from query: NSMetadataQuery) -> [Hit] {
        var result: [Hit] = []
        let count = min(query.resultCount, gatherLimit)
        for index in 0..<count {
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  !isHidden(path) else { continue }
            let name = item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String ?? (path as NSString).lastPathComponent
            let type = item.value(forAttribute: NSMetadataItemContentTypeKey) as? String
            result.append(Hit(path: path, name: name, isFolder: type == "public.folder"))
        }
        return result
    }

    /// 숨김 경로·라이브러리 안쪽(캐시·설정 등)은 뺀다.
    static func isHidden(_ path: String) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home + "/Library/") { return true }
        return path.split(separator: "/").contains { $0.hasPrefix(".") }
    }
}
