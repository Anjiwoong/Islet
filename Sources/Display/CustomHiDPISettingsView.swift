import SwiftUI

struct CustomHiDPISettingsView: View {
    @ObservedObject var custom: CustomHiDPIController
    let displays: [DisplayInfo]
    let ordinaryPending: Bool
    @State private var selected: UInt32 = 0
    @State private var width = 1920
    @State private var height = 1080
    @State private var rate = 144
    private var external: [DisplayInfo] { displays.filter { !$0.isBuiltin && $0.name != "Islet HiDPI" } }
    private var target: DisplayInfo? { external.first { $0.id == selected } ?? external.first }
    private var request: HiDPIRequest { HiDPIRequest(width: width, height: height, refreshRate: Double(rate)) }

    var body: some View {
        Section("커스텀 HiDPI · 실험적") {
            if custom.activeDisplay == nil {
                if external.isEmpty {
                    Text("확장 모드의 외장 화면을 연결하세요. 내장 화면은 보호됩니다.")
                } else {
                    Picker("외장 화면", selection: $selected) {
                        Text("첫 외장 화면").tag(UInt32(0))
                        ForEach(external) { Text($0.name).tag($0.id) }
                    }
                    HStack {
                        TextField("논리 가로", value: $width, format: .number.grouping(.never))
                        Text("×")
                        TextField("논리 세로", value: $height, format: .number.grouping(.never))
                        Picker("요청 Hz", selection: $rate) {
                            ForEach([60, 100, 120, 144], id: \.self) { Text("\($0)Hz").tag($0) }
                        }
                    }
                    Text(request.isValid ? "렌더 \(width * 2) × \(height * 2)" : "가로 640–3840 / 세로 480–2160 범위로 입력하세요.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("다음 실행 시 같은 외장 화면에 다시 시험 적용", isOn: $custom.reapplyOnLaunch)
                    if let target {
                        Text(request.directMode(in: target.modes) != nil
                             ? "직접 2× 모드가 있습니다. 요청 이하의 최고 주사율로 적용합니다."
                             : "직접 2× 모드가 없습니다. 가상 화면 생성과 외장 축소 미러링을 시도합니다.")
                            .font(.caption)
                        Button("생성 및 적용 · 15초 시험") { custom.apply(request, to: target) }
                            .disabled(!request.isValid || ordinaryPending ||
                                      (request.directMode(in: target.modes) == nil && custom.availability != nil))
                    }
                }
                if let reason = custom.availability { Text(reason).font(.caption).foregroundStyle(.orange) }
            } else {
                if custom.isWorking { ProgressView("준비 중…") }
                if custom.pending != nil {
                    Button("유지 · 앱 실행 중") { custom.keep() }
                }
                Button(custom.isWorking ? "취소" : "원래대로") { custom.restore() }
            }
            if let status = custom.status {
                Text(status).font(.caption).textSelection(.enabled)
            }
            Text("비공개 API는 OS에 따라 작동하지 않을 수 있습니다. 144Hz 요청은 보장이 아니며 소스·물리 화면 보고 Hz와 실제 전달 fps는 다릅니다. 종료·잠자기·분리 시 복원합니다. 다시 시험 적용도 15초 확인이 필요하며 응답이 없으면 저장 요청을 지웁니다. 시스템 설정이나 관리자 파일은 수정하지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
