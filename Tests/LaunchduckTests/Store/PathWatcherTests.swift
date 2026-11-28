// 경로 감시기(FSEvents)의 단위 테스트. 임시 폴더에서 실제 파일 변경을 일으켜 알림이 오는지 잰다
import Foundation
import Testing
@testable import Launchduck

/// 임시 폴더. `FileManager.temporaryDirectory`는 `/var/folders/...`라 `/private/var`로 풀리는 심볼릭 링크 경로다.
private struct TempDir {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchduck-watch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func url(_ name: String) -> URL { root.appendingPathComponent(name) }
    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

/// 감시기가 알린 경로를 모으는 도구.
@MainActor
private final class Recorder {
    private(set) var changes: [[URL]] = []
    var urls: Set<String> { Set(changes.flatMap { $0 }.map(\.path)) }

    func attach(to watcher: FSEventsPathWatcher) {
        watcher.onChange = { [self] urls in changes.append(urls) }
    }

    func clear() { changes = [] }

    /// 감시를 시작한 직후에는 시작 직전에 만든 폴더의 이벤트가 딸려 올 수 있다. 잠깐 기다렸다가 비워 그것을 걸러 낸다.
    func settle() async {
        try? await Task.sleep(for: .milliseconds(700))
        clear()
    }

    /// 조건이 참이 될 때까지 최대 `seconds`초 기다린다.
    func wait(seconds: Double = 5, until condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}

@MainActor
struct PathWatcherTests {
    private func makeWatcher(_ recorder: Recorder) -> FSEventsPathWatcher {
        let watcher = FSEventsPathWatcher(latency: 0.1)
        recorder.attach(to: watcher)
        return watcher
    }

    @Test func reportsChangesInsideAnExistingFolder() async throws {
        let box = try TempDir()
        defer { box.cleanUp() }
        let folder = box.url("agents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let recorder = Recorder()
        let watcher = makeWatcher(recorder)
        defer { watcher.stop() }
        watcher.watch([folder])

        try "a".write(to: folder.appendingPathComponent("x.plist"), atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(folder.path) })
        // 알림은 넘겨 준 경로 그대로 온다.
        #expect(recorder.changes.first == [folder])
    }

    @Test func followsAFolderThatDoesNotExistYetAndRecreatedFolders() async throws {
        let box = try TempDir()
        defer { box.cleanUp() }
        let folder = box.url("later")
        let recorder = Recorder()
        let watcher = makeWatcher(recorder)
        defer { watcher.stop() }
        watcher.watch([folder])

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "a".write(to: folder.appendingPathComponent("x.plist"), atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(folder.path) })

        // 폴더째 지웠다 다시 만들어도 이어서 알린다.
        try FileManager.default.removeItem(at: folder)
        try await Task.sleep(for: .milliseconds(400))
        recorder.clear()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "b".write(to: folder.appendingPathComponent("y.plist"), atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(folder.path) })
    }

    @Test func watchingAFileIgnoresItsSiblingsAndFollowsDeleteAndRecreate() async throws {
        let box = try TempDir()
        defer { box.cleanUp() }
        let log = box.url("logs/app.log")
        let sibling = box.url("logs/other.txt")
        // 로그가 든 폴더도 아직 없다.
        let recorder = Recorder()
        let watcher = makeWatcher(recorder)
        defer { watcher.stop() }
        watcher.watch([log])

        try FileManager.default.createDirectory(at: box.url("logs"), withIntermediateDirectories: true)
        try "line1\n".write(to: log, atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(log.path) })

        // 같은 폴더의 다른 파일은 알리지 않는다.
        try await Task.sleep(for: .milliseconds(400))
        recorder.clear()
        try "z".write(to: sibling, atomically: false, encoding: .utf8)
        try await Task.sleep(for: .milliseconds(800))
        #expect(recorder.changes.isEmpty)

        // 줄 덧붙이기.
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("line2\n".utf8))
        try handle.close()
        #expect(await recorder.wait { recorder.urls.contains(log.path) })

        // 지웠다 다시 만들기.
        try await Task.sleep(for: .milliseconds(400))
        recorder.clear()
        try FileManager.default.removeItem(at: log)
        try "new\n".write(to: log, atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(log.path) })
    }

    /// 앱 데이터 폴더가 앱을 켠 뒤에 생기는 경우: 폴더가 없는 상태로 감시를 시작하고, 폴더와 `jobs.json`이 생긴 뒤의 고침(제자리 쓰기·이름 바꾸기)도 알려야 한다.
    @Test(arguments: [1, 2]) func followsEditsOfAFileWhoseFoldersAppearLater(missingLevels: Int) async throws {
        let box = try TempDir()
        defer { box.cleanUp() }
        let agents = box.url("agents")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        let dataFolder = missingLevels == 1 ? box.url("data") : box.url("outer/data")
        let jobs = dataFolder.appendingPathComponent("jobs.json")
        let recorder = Recorder()
        let watcher = makeWatcher(recorder)
        defer { watcher.stop() }
        watcher.watch([agents, jobs])
        await recorder.settle()

        try FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        try "{}".write(to: jobs, atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(jobs.path) })

        // 제자리 쓰기.
        try await Task.sleep(for: .milliseconds(800))
        recorder.clear()
        try "{\"a\":1}".write(to: jobs, atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(jobs.path) })

        // 임시 파일에 써서 이름 바꾸기(앱이 jobs.json을 쓰는 방식).
        try await Task.sleep(for: .milliseconds(800))
        recorder.clear()
        try "{\"a\":2}".write(to: jobs, atomically: true, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(jobs.path) })
    }

    @Test func onlyTheChangedTargetIsReported() async throws {
        let box = try TempDir()
        defer { box.cleanUp() }
        let agents = box.url("agents")
        let data = box.url("data")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        let jobs = data.appendingPathComponent("jobs.json")
        let recorder = Recorder()
        let watcher = makeWatcher(recorder)
        defer { watcher.stop() }
        watcher.watch([agents, jobs])
        await recorder.settle()

        try "{}".write(to: jobs, atomically: true, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(jobs.path) })
        #expect(!recorder.urls.contains(agents.path))
    }

    @Test func replacingTheTargetsRestartsAndStopSilencesIt() async throws {
        let box = try TempDir()
        defer { box.cleanUp() }
        let first = box.url("first")
        let second = box.url("second")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        let recorder = Recorder()
        let watcher = makeWatcher(recorder)
        defer { watcher.stop() }
        watcher.watch([first])
        watcher.watch([second])
        await recorder.settle()

        try "a".write(to: first.appendingPathComponent("a.txt"), atomically: false, encoding: .utf8)
        try await Task.sleep(for: .milliseconds(800))
        #expect(recorder.changes.isEmpty)
        try "b".write(to: second.appendingPathComponent("b.txt"), atomically: false, encoding: .utf8)
        #expect(await recorder.wait { recorder.urls.contains(second.path) })

        watcher.stop()
        recorder.clear()
        try "c".write(to: second.appendingPathComponent("c.txt"), atomically: false, encoding: .utf8)
        try await Task.sleep(for: .milliseconds(800))
        #expect(recorder.changes.isEmpty)
    }

    // MARK: 경로 계산

    @Test func resolvesSymlinksOfTheNearestExistingFolder() throws {
        let box = try TempDir()
        defer { box.cleanUp() }
        let real = box.url("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: box.url("link"), withDestinationURL: real)

        let resolvedReal = FSEventsPathWatcher.resolvedPath(real)
        #expect(resolvedReal.hasPrefix("/private/var/"))
        #expect(FSEventsPathWatcher.resolvedPath(box.url("link")) == resolvedReal)
        // 없는 경로는 있는 위쪽만 풀고 나머지를 붙인다.
        #expect(FSEventsPathWatcher.resolvedPath(box.url("link/none/app.log")) == resolvedReal + "/none/app.log")
        #expect(FSEventsPathWatcher.resolvedPath(URL(fileURLWithPath: "/tmp/launchduck-none-x")) == "/private/tmp/launchduck-none-x")
    }

    @Test func eventPathRelationCoversSelfInsideAndParent() {
        #expect(FSEventsPathWatcher.isRelated("/a/b", to: "/a/b"))
        #expect(FSEventsPathWatcher.isRelated("/a/b/c.plist", to: "/a/b"))
        #expect(FSEventsPathWatcher.isRelated("/a", to: "/a/b/app.log"))
        #expect(!FSEventsPathWatcher.isRelated("/a/b/other.txt", to: "/a/b/app.log"))
        #expect(!FSEventsPathWatcher.isRelated("/a/bc", to: "/a/b"))
    }
}
