// 앱이 읽는 폴더 위치(앱 데이터 폴더·설정 파일 폴더)와 시험용 실행 인자 해석
import Foundation

/// 앱이 닿는 파일 위치 묶음. 기본값은 실제 위치이고, 시험 때는 실행 인자로 바꾼다.
///
/// - `--app-data-dir <폴더>`: 앱 데이터 폴더(`jobs.json`·`backups/`). 기본 `~/Library/Application Support/Launchduck`
/// - `--launch-agents-dir <폴더>`: 설정 파일 폴더. 기본 `~/Library/LaunchAgents`
///
/// `--이름=값` 모양도 받는다. 예: `open Launchduck.app --args --app-data-dir /tmp/launchduck-test`
struct AppPaths: Equatable, Sendable {
    static let appDataArgument = "--app-data-dir"
    static let launchAgentsArgument = "--launch-agents-dir"

    var appDataDirectory: URL
    var launchAgentsDirectory: URL

    /// `jobs.json`
    var jobsFile: URL { appDataDirectory.appendingPathComponent("jobs.json") }
    /// 일정을 처음 고치기 전에 원본 설정 파일을 복사해 두는 폴더.
    var backupsDirectory: URL { appDataDirectory.appendingPathComponent("backups", isDirectory: true) }

    init(appDataDirectory: URL, launchAgentsDirectory: URL) {
        self.appDataDirectory = appDataDirectory
        self.launchAgentsDirectory = launchAgentsDirectory
    }

    /// 실행 인자에서 위치를 읽는다. 인자가 없으면 실제 위치다.
    init(arguments: [String], home: String = NSHomeDirectory(),
         currentDirectory: String = FileManager.default.currentDirectoryPath) {
        func resolve(_ raw: String) -> URL {
            let expanded = (raw as NSString).expandingTildeInPath
            let absolute = expanded.hasPrefix("/") ? expanded : (currentDirectory as NSString).appendingPathComponent(expanded)
            return URL(fileURLWithPath: absolute, isDirectory: true).standardizedFileURL
        }
        let homeURL = URL(fileURLWithPath: home, isDirectory: true)
        self.appDataDirectory = Self.value(of: Self.appDataArgument, in: arguments).map(resolve)
            ?? homeURL.appendingPathComponent("Library/Application Support/Launchduck", isDirectory: true)
        self.launchAgentsDirectory = Self.value(of: Self.launchAgentsArgument, in: arguments).map(resolve)
            ?? homeURL.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    /// `--이름 값` 또는 `--이름=값`의 값. 여러 번 나오면 마지막 것. 값이 비면 없는 것으로 본다.
    private static func value(of name: String, in arguments: [String]) -> String? {
        var found: String?
        var index = arguments.startIndex
        while index < arguments.endIndex {
            let argument = arguments[index]
            if argument == name {
                let next = arguments.index(after: index)
                if next < arguments.endIndex {
                    found = arguments[next]
                    index = next
                }
            } else if argument.hasPrefix(name + "=") {
                found = String(argument.dropFirst(name.count + 1))
            }
            index = arguments.index(after: index)
        }
        guard let found, !found.isEmpty else { return nil }
        return found
    }
}
