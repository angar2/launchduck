// 작업 저장소의 앱 데이터 편집: 설명·프로젝트·탭을 jobs.json에 쓰고 화면에 반영한다
import Foundation

extension JobStore {
    static let savedMessage = "저장 완료"

    /// 내 작업이 쓰는 프로젝트 이름(중복 없이 이름순). 프로젝트 입력칸의 추천 목록이다.
    var projectNames: [String] {
        folders.compactMap(\.project)
    }

    /// 설명을 바꾼다. 앞뒤 공백을 지우고, 비면 설명을 지운다.
    @discardableResult
    func setDescription(_ text: String, for label: String) async -> Bool {
        await updateAppData(.description(text), for: label)
    }

    /// 프로젝트를 바꾼다. 비우면 미분류다. 옮겨 간 폴더가 접혀 있으면 펼친다.
    @discardableResult
    func setProject(_ name: String, for label: String) async -> Bool {
        await updateAppData(.project(name), for: label)
    }

    /// 한 작업의 앱 데이터 한 칸을 `jobs.json`에 쓰고 목록을 다시 읽는다.
    /// 탭 이동도 이 함수로 `tab` 칸을 쓴다(`toast`에 `이동 완료`).
    ///
    /// 읽기 전용이면 쓰지 않고 깨짐 알림만 띄운다. 값이 그대로면 쓰지도 알리지도 않는다.
    /// `fillingProject`는 같은 쓰기에서 비어 있는 프로젝트만 채울 이름이다(`AppDataWriter.apply`).
    /// 쓰는 데 성공했으면 true.
    @discardableResult
    func updateAppData(_ field: AppDataField, for label: String, toast: String? = JobStore.savedMessage,
                       fillingProject: String? = nil) async -> Bool {
        guard !isAppDataReadOnly else {
            showToast(Self.corruptAppDataMessage)
            return false
        }
        let normalized = field.normalized
        if let job = jobs.first(where: { $0.label == label }), job.value(of: normalized) == normalized {
            return false
        }
        let writer = AppDataWriter(url: paths.jobsFile)
        do {
            let written = try await Self.write(normalized, to: label, fillingProject: fillingProject, with: writer)
            adopt(appData: written)
            if case .project(let name) = normalized {
                expandFolder(id: name.map { "project:" + $0 } ?? "unclassified")
            } else if fillingProject != nil, let name = written.jobs[label]?.project {
                // 프로젝트가 채워진 작업이 접힌 폴더로 들어가도 보이게 한다.
                expandFolder(id: "project:" + name)
            }
            if let toast { showToast(toast) }
            await reload()
            return true
        } catch {
            switch error as? AppDataWriteError {
            case .corrupt: showToast(Self.corruptAppDataMessage)
            case .failed(let reason): showToast(reason)
            case nil: showToast("jobs.json 쓰기 실패")
            }
            // 깨졌다면 다시 읽어 읽기 전용으로 돌린다.
            await reload()
            return false
        }
    }

    @concurrent
    private static func write(_ field: AppDataField, to label: String, fillingProject: String?, with writer: AppDataWriter) async throws -> AppData {
        try writer.apply(field, to: label, fillingProject: fillingProject)
    }
}

private extension Job {
    /// 지금 이 작업의 앱 데이터에서 `field`와 같은 칸의 값.
    func value(of field: AppDataField) -> AppDataField {
        switch field {
        case .description: .description(description)
        case .project: .project(project)
        case .tab: .tab(tab)
        }
    }
}
