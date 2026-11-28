// 폴더·파일의 바깥 변경을 알려 주는 경로 감시기(FSEvents). 없는 경로도 나중에 생기면 알린다
import CoreServices
import Foundation

/// 경로 목록을 감시해 바뀐 경로를 알리는 것. 저장소는 이 프로토콜만 알고, 시험은 가짜로 바꿔 끼운다.
@MainActor
protocol PathWatching: AnyObject {
    /// 바뀐 경로. 넘겨 준 `URL` 그대로를 돌려준다(여러 개가 한꺼번에 바뀌면 한 번에 모아서).
    var onChange: (@MainActor ([URL]) -> Void)? { get set }
    /// 감시할 경로를 바꾼다. 같은 목록이면 그대로 두고, 빈 목록이면 멈춘다.
    func watch(_ urls: [URL])
    func stop()
}

/// FSEvents로 경로를 감시한다.
///
/// - 폴더를 주면 그 안(하위 폴더 포함)의 변경을, 파일을 주면 그 파일의 변경만 알린다(같은 폴더의 다른 파일은 알리지 않는다).
/// - 없는 폴더·파일도 줄 수 있다. 나중에 생기거나, 지워졌다 다시 생겨도 이어서 알린다(`PathWatcherTests`가 실측으로 고정한다).
/// - 짧은 시간의 변경은 `latency`초 단위로 묶여 온다.
@MainActor
final class FSEventsPathWatcher: PathWatching {
    static let defaultLatency: TimeInterval = 0.3

    var onChange: (@MainActor ([URL]) -> Void)?

    private let latency: TimeInterval
    private var targets: [Target] = []
    private var stream: FSEventStreamRef?

    private struct Target {
        let original: URL
        /// 심볼릭 링크를 푼 절대 경로. FSEvents는 이 모양으로 알린다(`/tmp`는 `/private/tmp`).
        let resolved: String
    }

    init(latency: TimeInterval = FSEventsPathWatcher.defaultLatency) {
        self.latency = latency
    }

    func watch(_ urls: [URL]) {
        let next = urls.map { Target(original: $0, resolved: Self.resolvedPath($0)) }
        guard next.map(\.resolved) != targets.map(\.resolved) else { return }
        stop()
        targets = next
        guard !next.isEmpty else { return }
        start()
    }

    func stop() {
        guard let stream else {
            targets = []
            return
        }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        targets = []
    }

    private func start() {
        let relay = Relay { [weak self] eventPaths in self?.handle(eventPaths) }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(relay).toOpaque(),
            retain: { info in
                _ = Unmanaged<Relay>.fromOpaque(info!).retain()
                return info
            },
            release: { info in Unmanaged<Relay>.fromOpaque(info!).release() },
            copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, _, _ in
            guard let info else { return }
            let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            let relay = Unmanaged<Relay>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { relay.handler(Array(paths.prefix(count))) }
        }
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes)
        guard let created = FSEventStreamCreate(
            nil, callback, &context, targets.map(\.resolved) as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags) else { return }
        // 콜백이 화면 스레드(메인 큐)에서 돌아 저장소를 바로 만질 수 있다.
        FSEventStreamSetDispatchQueue(created, DispatchQueue.main)
        FSEventStreamStart(created)
        stream = created
    }

    private func handle(_ eventPaths: [String]) {
        let changed = targets.filter { target in
            eventPaths.contains { Self.isRelated($0, to: target.resolved) }
        }
        guard !changed.isEmpty else { return }
        onChange?(changed.map(\.original))
    }

    /// 이벤트 경로가 감시 경로와 같거나, 그 안이거나, 그 위(감시 경로가 든 폴더가 만들어지거나 지워짐)인가.
    nonisolated static func isRelated(_ event: String, to target: String) -> Bool {
        event == target || event.hasPrefix(target + "/") || target.hasPrefix(event + "/")
    }

    /// 심볼릭 링크를 푼 절대 경로. 경로가 아직 없으면 있는 가장 가까운 위쪽 폴더만 풀고 나머지를 붙인다.
    nonisolated static func resolvedPath(_ url: URL) -> String {
        var existing = url.standardizedFileURL
        var rest: [String] = []
        while existing.path != "/", !FileManager.default.fileExists(atPath: existing.path) {
            rest.insert(existing.lastPathComponent, at: 0)
            existing = existing.deletingLastPathComponent()
        }
        // Foundation의 `resolvingSymlinksInPath()`는 `/tmp`·`/var`의 `/private`을 떼어 내므로 C의 `realpath`를 쓴다.
        var resolved = existing.path
        if let real = realpath(existing.path, nil) {
            resolved = String(cString: real)
            free(real)
        }
        for component in rest {
            resolved = (resolved as NSString).appendingPathComponent(component)
        }
        return resolved
    }

    /// C 콜백이 쥐는 짐. 감시기가 사라져도 콜백이 허공을 가리키지 않게 감시기를 약하게만 잡는다.
    private final class Relay: @unchecked Sendable {
        let handler: @MainActor ([String]) -> Void
        init(_ handler: @escaping @MainActor ([String]) -> Void) { self.handler = handler }
    }
}
