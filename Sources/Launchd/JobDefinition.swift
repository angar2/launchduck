// 설정 파일(plist) 하나에서 읽은 작업의 설정 값(Label·일정·명령·로그 경로)
import Foundation

/// 작업 하나의 설정. 설정은 언제나 파일에서 읽고 따로 복사해 두지 않는다.
struct JobDefinition: Equatable, Sendable {
    /// 설정 파일 안 `Label`. 없으면(빈 설정 파일) 파일 이름에서 `.plist`를 뗀 것이다.
    var label: String
    var fileURL: URL
    var schedule: JobSchedule
    /// `ProgramArguments`, 없으면 `Program` 하나. 둘 다 없으면 빈 배열.
    var programArguments: [String]
    var workingDirectory: String?
    var standardOutPath: String?
    var standardErrorPath: String?
    /// 설정 파일이 다른 곳을 가리키는 심볼릭 링크인가(일정 수정을 막는 데 쓴다).
    var isSymbolicLink: Bool

    init(plist dict: [String: Any], fileURL: URL, isSymbolicLink: Bool = false) {
        let fileName = fileURL.deletingPathExtension().lastPathComponent
        if let label = dict["Label"] as? String, !label.isEmpty {
            self.label = label
        } else {
            self.label = fileName
        }
        self.fileURL = fileURL
        self.schedule = JobSchedule(plist: dict)
        if let arguments = dict["ProgramArguments"] as? [String] {
            self.programArguments = arguments
        } else if let program = dict["Program"] as? String {
            self.programArguments = [program]
        } else {
            self.programArguments = []
        }
        self.workingDirectory = dict["WorkingDirectory"] as? String
        self.standardOutPath = dict["StandardOutPath"] as? String
        self.standardErrorPath = dict["StandardErrorPath"] as? String
        self.isSymbolicLink = isSymbolicLink
    }
}
