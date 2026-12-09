import SwiftUI
import IsletCore

struct SearchSettingsView: View {
    @ObservedObject var settings: SearchSettings
    @ObservedObject var usage: SearchUsageStore
    let feature: SearchFeature
    @State private var confirmClear = false
    @State private var systemStatus = ""
    @State private var conflicts: [String] = []
    @State private var overlaps = false

    var body: some View {
        Form {
            Section {
                Toggle("검색창 쓰기", isOn: $settings.values.enabled)
                LabeledContent("검색창 열기") {
                    ShortcutRecorder(combo: settings.values.hotKey, owner: SearchFeature.ownerName) { settings.values.hotKey = $0 }
                }
                .disabled(!settings.values.enabled)
                if let error = settings.registrationError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                LabeledContent("조작") {
                    Text("↑↓ 고르기 · ↩ 열기 · ⌘↩ Finder 에서 보기 · ⌘1–9 바로 고르기 · esc 닫기")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("입력하는 즉시 앱·파일·폴더·열린 창·명령을 찾습니다. 초성(ㅋㅋㅇ → 카카오톡)과 한영 자판을 잘못 둔 채 친 글자(zkzkdhxhr → 카카오톡, ㅊㅗㄱㅐㅡㄷ → chrome)도 알아보고, 앱은 한국어·영어 이름 둘 다로 찾습니다. 검색창은 입력 소스를 바꾸지 않습니다.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                if let takeover = settings.values.takeover {
                    let moved = takeover.movedHotKey ?? SystemSearchShortcut.commandSpace
                    LabeledContent(moved.displayString) {
                        Text("Islet 검색창 — 시스템 검색 단축키는 꺼 둠").foregroundStyle(.green)
                    }
                    if settings.values.hotKey != moved {
                        Text("검색창 단축키를 \(moved.displayString) 가 아닌 것으로 바꿨습니다. \(moved.displayString) 를 다시 시스템 검색에 쓰려면 '원래대로' 를 누르세요.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    HStack {
                        Spacer()
                        Button("원래대로") {
                            feature.restoreSystemSearch()
                            refreshStatus()
                        }
                    }
                } else {
                    LabeledContent("지금 시스템 검색 단축키") { Text(systemStatus).foregroundStyle(.secondary) }
                    if overlaps, let combo = settings.values.hotKey {
                        Label("검색창 단축키 \(combo.displayString) 를 시스템 검색도 쓰고 있어 시스템 검색이 먼저 열립니다. 아래 버튼을 누르면 시스템 검색의 \(combo.displayString) 를 끄고 검색창이 받습니다.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    HStack {
                        Spacer()
                        Button("시스템 검색 대신 쓰기") {
                            feature.useInsteadOfSystemSearch()
                            refreshStatus()
                        }
                    }
                }
                if !conflicts.isEmpty {
                    Label("시스템 검색 키는 '\(conflicts.joined(separator: "', '"))' 에도 쓰이고 있어 그쪽이 먼저 동작합니다. 바꾸려면 시스템 설정 › 키보드 › 키보드 단축키에서 바꾸세요.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text("시스템 검색 대신 쓰기")
            } footer: {
                Text("누르면 무엇이 바뀌는지 먼저 보여 준 뒤, 지금 시스템 검색에 걸린 키(⌘Space, ⌥Space 등)를 시스템 검색에서 끄고 검색창이 그대로 받습니다. 입력 소스 전환 같은 다른 단축키는 건드리지 않고, 다시 로그인하지 않아도 바로 적용됩니다. '원래대로' 를 누르면 시스템 검색 단축키를 원래 키·켜짐 상태로, 검색창은 이전 단축키로 되돌립니다. Islet 을 지우기 전에는 먼저 되돌려 두세요.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("찾을 것") {
                Toggle(isOn: $settings.values.searchFiles) {
                    Text("파일·폴더")
                    Text("시스템 색인으로 홈 폴더 안을 이름으로 찾습니다 (라이브러리·숨김 폴더 제외).").font(.caption).foregroundStyle(.secondary)
                }
                Toggle(isOn: $settings.values.searchWindows) {
                    Text("열린 창")
                    Text("창 제목으로 찾아 그 창으로 이동합니다 (다른 Space·최소화된 창 포함).").font(.caption).foregroundStyle(.secondary)
                }
                if settings.values.searchWindows {
                    PermissionNotice(.accessibility, reason: "창 제목을 읽고 그 창으로 이동하려면 필요합니다. 없으면 열린 창은 찾지 않습니다.")
                }
                Toggle(isOn: $settings.values.searchCommands) {
                    Text("Islet·시스템 명령")
                    Text("창 정렬·잠자기 방지·마이크·해상도·클립보드 기록 등 Islet 기능과 화면 잠금·잠자기·휴지통 비우기·다크 모드·Wi‑Fi").font(.caption).foregroundStyle(.secondary)
                }
                Toggle(isOn: $settings.values.calculator) {
                    Text("계산·단위 변환")
                    Text("12*(3+4), 200+10%, 10km to mi, 30평, 72°F — ↩ 로 결과 복사").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle(isOn: $settings.values.learning) {
                    Text("자주 고른 결과를 위로")
                    Text("고른 결과를 이 Mac 에만 기억해 같은 검색어에서 먼저 보여 줍니다. 검색어 없이 열면 자주 쓰는 항목이 보입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text(usage.usage.isEmpty ? "기록 없음" : "기억한 항목 \(usage.usage.byItem.count)개")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("기록 지우기…") { confirmClear = true }
                        .disabled(usage.usage.isEmpty)
                }
            } header: {
                Text("자주 쓰는 순")
            }
            .confirmationDialog("검색 기록을 모두 지울까요?", isPresented: $confirmClear) {
                Button("지우기", role: .destructive) { usage.clear() }
            } message: {
                Text("자주 고른 결과의 순서가 처음 상태로 돌아갑니다.")
            }

            WebKeywordSection(settings: settings)
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshStatus)
        .onChange(of: settings.values.hotKey) { refreshStatus() }
    }

    private func refreshStatus() {
        systemStatus = feature.systemSearchStatus
        conflicts = feature.systemSearchKeyConflicts
        overlaps = feature.systemSearchTakesHotKey
    }
}

/// 웹 검색 키워드 편집: "g 날씨" → 구글에서 '날씨'.
private struct WebKeywordSection: View {
    @ObservedObject var settings: SearchSettings

    var body: some View {
        Section {
            ForEach($settings.values.webKeywords) { $keyword in
                HStack(spacing: 8) {
                    TextField("키워드", text: $keyword.keyword)
                        .frame(width: 56)
                    TextField("이름", text: $keyword.name)
                        .frame(width: 90)
                    TextField("주소 ({query} 자리에 검색어)", text: $keyword.url)
                    if !keyword.isValid {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .help("키워드는 띄어쓰기 없이, 주소는 http(s) 로 시작하고 {query} 를 넣으세요")
                    }
                    Button {
                        settings.values.webKeywords.removeAll { $0.id == keyword.id }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("삭제")
                }
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
            }
            HStack {
                Button("키워드 추가", systemImage: "plus") {
                    settings.values.webKeywords.append(WebKeyword(keyword: "", name: "", url: "https://"))
                }
                Button("기본값으로") { settings.values.webKeywords = WebKeyword.defaults; settings.values.fallbackKeyword = nil }
                Spacer()
                Picker("결과가 없을 때", selection: Binding(get: { settings.fallbackKeyword?.id }, set: { settings.values.fallbackKeyword = $0 })) {
                    ForEach(settings.values.webKeywords) { Text($0.name.isEmpty ? $0.keyword : $0.name).tag(Optional($0.id)) }
                }
                .fixedSize()
            }
        } header: {
            Text("웹 검색 키워드")
        } footer: {
            Text("검색창에 ‘키워드 검색어’ 를 치고 ↩ 하면 그 사이트에서 검색합니다 (예: g 날씨, yt 노래, n 맛집). 한글 자판 상태로 친 키워드(ㅎ 날씨)도 알아봅니다. 맨 아래 줄에는 항상 '결과가 없을 때' 고른 곳의 웹 검색이 있습니다.")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
