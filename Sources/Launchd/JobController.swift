// 작업 하나를 켜고 끄고 실행하고 다시 시작하는 launchctl 명령 순서
import Foundation

/// 조작 명령을 내리는 곳. 저장소는 이 프로토콜만 알고, 테스트는 가짜로 바꿔 끼운다.
/// 모든 메서드는 실패하면 `LaunchctlError`를 던지고, `LaunchctlError.toastText`가 알림에 띄울 글자다.
protocol JobControlling: Sendable {
    /// 켜기: `enable` → `bootstrap`.
    func turnOn(label: String, fileURL: URL) async throws
    /// 끄기: `disable` → `bootout`.
    func turnOff(label: String) async throws
    /// 지금 실행: `kickstart`.
    func runNow(label: String) async throws
    /// 다시 시작: `kickstart -k`.
    func restart(label: String) async throws
    /// 다시 올리기: `bootout` → `bootstrap`. 켜진 작업의 일정을 고친 뒤 새 일정을 적용한다(`enable`·`disable`은 건드리지 않는다).
    func reload(label: String, fileURL: URL) async throws
}

/// 실제 `launchctl`로 조작하는 구현. 현재 사용자 계정 권한의 `gui/<uid>`만 다룬다.
struct LaunchctlJobController: JobControlling {
    /// `bootout`이 이미 내려가 있어서 돌려주는 종료 코드(`No such process`). 실측: 끈 작업에 다시 `bootout`하면 3.
    static let alreadyDownExitCode: Int32 = 3
    /// `bootout` 직후 `bootstrap`이 아직 내려가는 중이라 실패할 때를 위한 재시도 횟수와 간격.
    static let defaultBootstrapAttempts = 10
    static let defaultRetryDelay: Duration = .milliseconds(300)

    var runner: any LaunchctlRunning
    var target: LaunchdTarget
    var bootstrapAttempts: Int
    var retryDelay: Duration

    init(runner: any LaunchctlRunning = LaunchctlRunner(), target: LaunchdTarget = LaunchdTarget(),
         bootstrapAttempts: Int = defaultBootstrapAttempts, retryDelay: Duration = defaultRetryDelay) {
        self.runner = runner
        self.target = target
        self.bootstrapAttempts = max(1, bootstrapAttempts)
        self.retryDelay = retryDelay
    }

    @concurrent
    func turnOn(label: String, fileURL: URL) async throws {
        let service = target.service(label)
        try run(["enable", service])
        // 이미 올라가 있으면 `bootstrap`은 꺼짐 때와 같은 오류 5로 거부되므로 건너뛴다(재시도만 헛돈다).
        if try runner.run(["print", service]).succeeded { return }
        try await bootstrapWithRetry(fileURL: fileURL)
    }

    @concurrent
    func turnOff(label: String) async throws {
        let service = target.service(label)
        try run(["disable", service])
        do {
            try run(["bootout", service])
        } catch LaunchctlError.commandFailed(_, Self.alreadyDownExitCode, _) {
            // 올라간 적 없거나 이미 내려간 작업: 꺼짐 기록은 남았으니 성공이다.
        }
    }

    @concurrent
    func runNow(label: String) async throws {
        try run(["kickstart", target.service(label)])
    }

    @concurrent
    func restart(label: String) async throws {
        try run(["kickstart", "-k", target.service(label)])
    }

    @concurrent
    func reload(label: String, fileURL: URL) async throws {
        do {
            try run(["bootout", target.service(label)])
        } catch LaunchctlError.commandFailed(_, Self.alreadyDownExitCode, _) {
            // 이미 내려가 있으면 곧바로 올린다.
        }
        try await bootstrapWithRetry(fileURL: fileURL)
    }

    /// `bootstrap`을 시도하고, 아직 내려가는 중이라 실패하면 간격을 두고 다시 시도한다.
    private func bootstrapWithRetry(fileURL: URL) async throws {
        let arguments = ["bootstrap", target.domain, fileURL.path]
        var lastError: LaunchctlError?
        for attempt in 0..<bootstrapAttempts {
            do {
                try run(arguments)
                return
            } catch let error as LaunchctlError {
                guard case .commandFailed = error else { throw error }
                lastError = error
                if attempt < bootstrapAttempts - 1 { try await Task.sleep(for: retryDelay) }
            }
        }
        if let lastError { throw lastError }
    }

    /// 한 번 실행하고 종료 코드가 0이 아니면 `commandFailed`를 던진다.
    private func run(_ arguments: [String]) throws {
        let result = try runner.run(arguments)
        guard result.succeeded else {
            let message = [result.errorOutput, result.output]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
            throw LaunchctlError.commandFailed(arguments: arguments, exitCode: result.exitCode, message: message)
        }
    }
}

extension LaunchctlError {
    /// 알림에 그대로 띄울 `launchctl`의 오류 문장. 문장이 비어 있으면 종료 코드를 알려 준다.
    var toastText: String {
        switch self {
        case .cannotRun(let detail):
            return "launchctl 실행 실패: \(detail)"
        case .commandFailed(_, let exitCode, let message):
            return message.isEmpty ? "launchctl이 종료 코드 \(exitCode)로 끝났어요" : message
        }
    }
}
