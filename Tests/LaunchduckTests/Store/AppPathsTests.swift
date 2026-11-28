// 실행 인자로 앱 데이터 폴더·설정 파일 폴더를 바꾸는 경로 해석의 단위 테스트
import Foundation
import Testing
@testable import Launchduck

struct AppPathsTests {
    private let home = "/Users/tester"

    @Test func defaultsToRealLocations() {
        let paths = AppPaths(arguments: ["/Applications/Launchduck.app/Contents/MacOS/Launchduck"], home: home)
        #expect(paths.appDataDirectory.path == "/Users/tester/Library/Application Support/Launchduck")
        #expect(paths.launchAgentsDirectory.path == "/Users/tester/Library/LaunchAgents")
        #expect(paths.jobsFile.path == "/Users/tester/Library/Application Support/Launchduck/jobs.json")
        #expect(paths.backupsDirectory.path == "/Users/tester/Library/Application Support/Launchduck/backups")
    }

    @Test func readsSeparateValueArguments() {
        let paths = AppPaths(arguments: ["app", "--app-data-dir", "/tmp/ld-data", "--launch-agents-dir", "/tmp/ld-agents"], home: home)
        #expect(paths.appDataDirectory.path == "/tmp/ld-data")
        #expect(paths.jobsFile.path == "/tmp/ld-data/jobs.json")
        #expect(paths.launchAgentsDirectory.path == "/tmp/ld-agents")
    }

    @Test func readsEqualsFormTildeAndRelativePaths() {
        let paths = AppPaths(
            arguments: ["app", "--app-data-dir=~/scratch/data", "--launch-agents-dir=agents/../agents2"],
            home: home, currentDirectory: "/work")
        #expect(paths.appDataDirectory.path.hasSuffix("/scratch/data"))
        #expect(!paths.appDataDirectory.path.contains("~"))
        #expect(paths.launchAgentsDirectory.path == "/work/agents2")
    }

    @Test func ignoresUnrelatedOrEmptyArguments() {
        let paths = AppPaths(arguments: ["app", "-NSDocumentRevisionsDebugMode", "YES", "--app-data-dir"], home: home)
        #expect(paths.appDataDirectory.path == "/Users/tester/Library/Application Support/Launchduck")
        let empty = AppPaths(arguments: ["app", "--app-data-dir="], home: home)
        #expect(empty.appDataDirectory.path == "/Users/tester/Library/Application Support/Launchduck")
    }

    @Test func lastOccurrenceWins() {
        let paths = AppPaths(arguments: ["app", "--app-data-dir", "/a", "--app-data-dir=/b"], home: home)
        #expect(paths.appDataDirectory.path == "/b")
    }
}
