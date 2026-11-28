// /bin/launchctl을 실행해 종료 코드·출력·오류 글자를 돌려주는 실행기(테스트에서는 가짜로 바꿔 끼운다)
import Foundation

/// `launchctl` 한 번 실행의 결과.
struct LaunchctlResult: Equatable, Sendable {
    var exitCode: Int32
    var output: String
    var errorOutput: String

    var succeeded: Bool { exitCode == 0 }
}

enum LaunchctlError: Error, Equatable {
    /// 실행 파일을 띄우지 못했다.
    case cannotRun(String)
    /// `launchctl`이 0이 아닌 종료 코드로 끝났다. 쓰기 명령이 오류 문장을 그대로 보여 줄 때도 쓴다.
    case commandFailed(arguments: [String], exitCode: Int32, message: String)
}

/// `launchctl`을 실행하는 곳. 읽기와 쓰기 명령이 같은 실행기를 쓴다.
protocol LaunchctlRunning: Sendable {
    func run(_ arguments: [String]) throws -> LaunchctlResult
}

/// 실제 `/bin/launchctl`을 현재 사용자 계정 권한으로 실행한다(관리자 권한 없음).
struct LaunchctlRunner: LaunchctlRunning {
    var executablePath = "/bin/launchctl"

    func run(_ arguments: [String]) throws -> LaunchctlResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            throw LaunchctlError.cannotRun("\(error)")
        }
        // 한쪽 파이프가 가득 차 멈추지 않도록 오류 출력은 따로 읽는다.
        let errReader = PipeReader(errPipe.fileHandleForReading)
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errReader.finish()
        process.waitUntilExit()
        return LaunchctlResult(
            exitCode: process.terminationStatus,
            output: String(decoding: outData, as: UTF8.self),
            errorOutput: String(decoding: errData, as: UTF8.self))
    }
}

/// 파이프 하나를 다른 스레드에서 끝까지 읽어 두는 작은 도우미.
private final class PipeReader: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let group = DispatchGroup()

    init(_ handle: FileHandle) {
        group.enter()
        DispatchQueue.global().async { [self] in
            let read = handle.readDataToEndOfFile()
            lock.lock()
            data = read
            lock.unlock()
            group.leave()
        }
    }

    func finish() -> Data {
        group.wait()
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

/// 사용자 영역 도메인(`gui/<uid>`)과 서비스 타깃(`gui/<uid>/<Label>`)을 만드는 곳.
struct LaunchdTarget: Equatable, Sendable {
    var uid: UInt32

    init(uid: UInt32 = getuid()) {
        self.uid = uid
    }

    var domain: String { "gui/\(uid)" }

    func service(_ label: String) -> String { "\(domain)/\(label)" }
}
