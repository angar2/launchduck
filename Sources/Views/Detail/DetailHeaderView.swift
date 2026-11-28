// 상세 화면의 머리 줄: 큰 Label과 오른쪽 실행 단추·켜기 끄기 스위치(조작은 JobStore+Control.swift를 부른다)
import SwiftUI

struct DetailHeaderView: View {
    let job: Job
    let store: JobStore

    @State private var isConfirmingRestart = false
    /// 스위치를 누른 뒤 명령이 끝날 때까지 보여 줄 값. 손잡이가 바로 옆으로 미끄러지게 한다.
    /// 명령이 끝나면 비워서 다시 읽은 실제 상태를 보여 준다(실패하면 원래 자리로 돌아간다).
    @State private var requestedOn: Bool?

    private var isMine: Bool { store.canControl(job) }
    private var isOn: Bool { job.status != .off }
    private var isPending: Bool { store.isControlPending(job.label) }
    private var isRunning: Bool {
        if case .running = job.status { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(job.label)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(job.label)
            HStack(spacing: 7) {
                if isMine {
                    RunButton(kind: runKind, isDisabled: !isOn || runKind == .busy || isPending, action: runTapped)
                }
                // 명령이 나가 있는 동안은 누른 값을, 끝나면 다시 읽은 실제 상태를 보여 준다.
                Toggle("켜기 끄기", isOn: Binding(
                    get: { requestedOn ?? isOn },
                    set: { enabled in
                        withAnimation(.snappy(duration: 0.2)) { requestedOn = enabled }
                        Task {
                            await store.setEnabled(enabled, label: job.label)
                            withAnimation(.snappy(duration: 0.2)) { requestedOn = nil }
                        }
                    }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(.green)
                    .disabled(!isMine)
                    .allowsHitTesting(!isPending)
            }
        }
        .frame(minHeight: 26)
        // 다른 작업으로 바꾸면 누른 값이 그 작업에 남지 않게 한다.
        .onChange(of: job.label) { requestedOn = nil }
        .alert("다시 시작할까요?", isPresented: $isConfirmingRestart) {
            Button("취소", role: .cancel) {}
            Button("시작") { Task { await store.restart(label: job.label) } }
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(job.label)
        }
    }

    private func runTapped() {
        switch runKind {
        case .play:
            Task { await store.runNow(label: job.label) }
        case .restart:
            // 확인 창은 실행 중인 상시 유지 작업에서만 뜬다. 실행 중이 아니면 바로 시작한다.
            if isRunning {
                isConfirmingRestart = true
            } else {
                Task { await store.restart(label: job.label) }
            }
        case .busy:
            break
        }
    }

    private var runKind: RunButton.Kind {
        if job.schedule.kind == .keepAlive { return .restart }
        if case .running = job.status { return .busy }
        return .play
    }
}

/// 실행 단추. 한 번 도는 작업은 재생, 도는 중이면 도는 표시(막힘), 상시 유지 작업은 다시 시작 모양이다.
/// 마우스를 올리면 파랑 바탕에 흰 아이콘이 된다.
private struct RunButton: View {
    enum Kind: Equatable {
        case play, busy, restart

        var accessibilityName: String {
            switch self {
            case .play: "지금 실행"
            case .busy: "실행 중"
            case .restart: "다시 시작"
            }
        }
    }

    let kind: Kind
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var isHighlighted: Bool { isHovered && !isDisabled }

    var body: some View {
        Button(action: action) {
            icon
                .foregroundStyle(isHighlighted ? Color.white : Color.primary)
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background {
            // 유리는 아이콘 뒤 바탕 층에만 둔다(아이콘은 유리 위에 그대로 그려진다).
            Circle()
                .fill(.clear)
                .glassEffect(isHighlighted ? .regular.tint(.blue) : .regular, in: .circle)
        }
        .disabled(isDisabled)
        // 도는 표시는 흐리게 하면 보이지 않아 진하게 둔다.
        .opacity(isDisabled && kind != .busy ? 0.45 : 1)
        .onHover { isHovered = $0 }
        .help(kind.accessibilityName)
        .accessibilityLabel(kind.accessibilityName)
    }

    @ViewBuilder
    private var icon: some View {
        switch kind {
        case .play:
            Image(systemName: "play.fill").font(.system(size: 10))
        case .restart:
            Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .bold))
        case .busy:
            Spinner()
        }
    }
}

/// 도는 표시: 끊긴 고리가 계속 돈다. 시스템 `ProgressView`의 작은 크기는 너무 옅다.
private struct Spinner: View {
    @State private var isSpinning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.65)
            .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .frame(width: 11, height: 11)
            .rotationEffect(.degrees(isSpinning ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: isSpinning)
            .onAppear { isSpinning = true }
    }
}
