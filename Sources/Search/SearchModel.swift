import AppKit
import SwiftUI
import IsletCore

/// 검색창이 열려 있는 동안의 상태: 검색어 → 결과 목록.
/// 앱·명령·창·계산은 바로, 파일은 시스템 색인에서 조금 뒤에 더한다.
@MainActor
final class SearchModel: ObservableObject {
    @Published var query = "" {
        didSet { if query != oldValue { refresh() } }
    }
    @Published private(set) var items: [SearchItem] = []
    @Published var selection = 0
    /// 파일 검색 중인지 (아래 줄에 작게 표시).
    @Published private(set) var searchingFiles = false

    let settings: SearchSettings
    let usage: SearchUsageStore
    let catalog: SearchCatalog
    private let fileSearch = FileSearch()
    private var fileHits: [FileSearch.Hit] = []
    private var fileDebounce: DispatchWorkItem?

    /// 결과를 고른 뒤 (항목, Finder 에서 보기인지).
    var onPerform: (SearchItem, Bool) -> Void = { _, _ in }
    var onClose: () -> Void = {}

    /// 한 화면에 보이는 최대 줄 수.
    static let visibleRows = 8
    static let maxResults = 40
    static let maxFiles = 8

    init(settings: SearchSettings, usage: SearchUsageStore, catalog: SearchCatalog) {
        self.settings = settings
        self.usage = usage
        self.catalog = catalog
        refresh()
    }

    var selectedItem: SearchItem? { items.indices.contains(selection) ? items[selection] : nil }

    func move(_ delta: Int) {
        guard !items.isEmpty else { return }
        selection = min(max(selection + delta, 0), items.count - 1)
    }

    func perform(at index: Int? = nil, reveal: Bool = false) {
        let i = index ?? selection
        guard items.indices.contains(i) else { NSSound.beep(); return }
        let item = items[i]
        if case .fill(let text) = item.action {
            query = text
            return
        }
        if reveal && item.revealURL == nil { NSSound.beep(); return }
        if settings.values.learning && item.learnable {
            usage.record(query: query, item: item.id)
        }
        onPerform(item, reveal)
    }

    func stop() {
        fileDebounce?.cancel()
        fileSearch.cancel()
    }

    /// 창 목록·앱 목록이 새로 들어왔을 때.
    func sourcesChanged() { refresh(keepSelection: true, restartFileSearch: false) }

    // MARK: - 결과 만들기

    func refresh(keepSelection: Bool = false, restartFileSearch: Bool = true) {
        let previous = selectedItem?.id
        let q = query.trimmingCharacters(in: .whitespaces)
        items = q.isEmpty ? frequentItems() : results(for: q)
        if keepSelection, let previous, let index = items.firstIndex(where: { $0.id == previous }) {
            selection = index
        } else {
            selection = 0
        }
        guard restartFileSearch else { return }
        if !q.isEmpty, settings.values.searchFiles { scheduleFileSearch(q) } else { fileSearch.cancel(); fileHits = []; searchingFiles = false }
    }

    private func results(for q: String) -> [SearchItem] {
        let values = settings.values
        let learned = values.learning ? usage.usage : nil
        var list: [SearchItem] = []

        if values.calculator {
            if let value = Calculator.evaluate(q) {
                let raw = Calculator.format(value, grouping: false)
                list.append(SearchItem(id: "calc", kind: .calculation, title: Calculator.format(value), subtitle: "\(q) =",
                                       icon: .symbol("equal", .orange), action: .copy(raw), learnable: false, score: 5000))
            } else if let conversion = MeasureConverter.convert(q) {
                let text = MeasureConverter.format(conversion.result)
                list.append(SearchItem(id: "convert", kind: .conversion, title: "\(text) \(conversion.to.symbol)",
                                       subtitle: "\(MeasureConverter.format(conversion.value)) \(conversion.from.symbol) → \(conversion.to.name) · \(conversion.from.category.rawValue)",
                                       icon: .symbol("arrow.left.arrow.right", .orange),
                                       action: .copy(text.replacingOccurrences(of: ",", with: "")), learnable: false, score: 5000))
            }
        }

        if let match = WebKeywordParser.parse(q, keywords: values.webKeywords), let url = match.keyword.url(for: match.term) {
            list.append(SearchItem(id: "web:\(match.keyword.id)", kind: .web, title: "\(match.keyword.name)에서 ‘\(match.term)’ 검색",
                                   subtitle: url.host ?? url.absoluteString, icon: .symbol("globe", .blue), action: .web(url),
                                   learnable: false, score: 4500))
        }
        for keyword in WebKeywordParser.keywordHints(q, keywords: values.webKeywords) {
            list.append(SearchItem(id: "hint:\(keyword.id)", kind: .web, title: "\(keyword.name) 검색",
                                   subtitle: "‘\(keyword.keyword) 검색어’ 꼴로 치면 바로 검색합니다", icon: .symbol("globe", .blue),
                                   action: .fill(keyword.keyword + " "), learnable: false, score: 1100))
        }

        for app in catalog.apps {
            let key = SearchCatalog.key(for: app)
            guard let score = SearchRanker.score(query: q, names: catalog.names(for: app), kind: .app, key: key, usage: learned) else { continue }
            list.append(SearchItem(id: key, kind: .app, title: app.name, subtitle: Self.displayPath(app.path), icon: .file(app.path),
                                   action: .openApp(app.url), revealURL: app.url, score: score))
        }

        if values.searchCommands {
            for command in catalog.commands {
                let key = "cmd:\(command.id)"
                guard let score = SearchRanker.score(query: q, names: [command.title] + command.keywords,
                                                     kind: command.isSystem ? .system : .command, key: key, usage: learned) else { continue }
                list.append(SearchItem(id: key, kind: command.isSystem ? .system : .command, title: command.title, subtitle: command.subtitle,
                                       icon: .symbol(command.symbol, command.isSystem ? .gray : .accentColor), action: .run(command.run), score: score))
            }
        }

        if values.searchWindows {
            for window in catalog.windows {
                guard let score = SearchRanker.score(query: q, names: [window.title], kind: .window, key: "win:\(window.id)", usage: nil) else { continue }
                list.append(SearchItem(id: "win:\(window.id)", kind: .window, title: window.title, subtitle: window.appName,
                                       icon: window.appPath.map { .file($0) } ?? .symbol("macwindow", .gray), action: .run(window.activate),
                                       learnable: false, score: score))
            }
        }

        // 앞 검색어의 파일 결과도 지금 검색어와 맞으면 새 결과가 올 때까지 보여 준다 (깜빡임 방지).
        if values.searchFiles {
            var files: [SearchItem] = []
            for hit in fileHits {
                let key = "file:\(hit.path)"
                let kind: SearchItem.Kind = hit.isFolder ? .folder : .file
                guard let score = SearchRanker.score(query: q, names: [hit.name], kind: kind, key: key, usage: learned) else { continue }
                let url = URL(fileURLWithPath: hit.path)
                files.append(SearchItem(id: key, kind: kind, title: hit.name, subtitle: Self.displayPath((hit.path as NSString).deletingLastPathComponent),
                                        icon: .file(hit.path), action: .open(url), revealURL: url, score: score))
            }
            list += SearchRanker.sorted(files).prefix(Self.maxFiles)
        }

        var ranked = Array(SearchRanker.sorted(SearchRanker.deduplicated(list)).prefix(Self.maxResults))
        if let fallback = settings.fallbackKeyword, WebKeywordParser.parse(q, keywords: values.webKeywords) == nil,
           let url = fallback.url(for: q) {
            ranked.append(SearchItem(id: "web:fallback", kind: .web, title: "\(fallback.name)에서 ‘\(q)’ 검색", subtitle: url.host ?? "",
                                     icon: .symbol("magnifyingglass", .blue), action: .web(url), learnable: false, score: -1))
        }
        return ranked
    }

    /// 검색어 없이 열었을 때: 자주 고른 항목 (아직 있는 것만).
    private func frequentItems() -> [SearchItem] {
        guard settings.values.learning else { return [] }
        var result: [SearchItem] = []
        for key in usage.usage.frequentItems(limit: 16) {
            guard result.count < 6, let item = catalog.item(forKey: key, includeCommands: settings.values.searchCommands) else { continue }
            result.append(item)
        }
        return result
    }

    // MARK: - 파일 검색

    private func scheduleFileSearch(_ q: String) {
        fileDebounce?.cancel()
        guard q.count >= 2, Calculator.evaluate(q) == nil else {
            fileSearch.cancel()
            searchingFiles = false
            return
        }
        searchingFiles = true
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.query.trimmingCharacters(in: .whitespaces) == q else { return }
                var terms = [q]
                if let variant = SearchMatcher.queryVariants(q).dropFirst().first?.text { terms.append(variant) }
                self.fileSearch.search(terms: terms) { [weak self] hits in
                    guard let self, self.query.trimmingCharacters(in: .whitespaces) == q else { return }
                    self.fileHits = hits
                    self.searchingFiles = false
                    self.refresh(keepSelection: true, restartFileSearch: false)
                }
            }
        }
        fileDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// 홈 폴더는 ~ 로 줄여 보여 준다.
    static func displayPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
