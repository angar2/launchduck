// 상세 화면의 정보 줄: 상태 알약, 프로젝트 칩, 일정 글자(누르면 일정 수정 창), 설명 줄(설명·프로젝트 편집은 DetailMetaEditors)
import SwiftUI

struct DetailInfoView: View {
    let job: Job
    /// 설명·프로젝트 편집과 일정 수정은 `JobStore+...swift` 확장을 부른다.
    let store: JobStore

    @State private var isEditingSchedule = false

    private var isMine: Bool { job.tab == .mine }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                StatusPill(status: job.status)
                if isMine {
                    EditableProjectChip(job: job, store: store)
                        .id(job.label)
                }
                ScheduleLabel(
                    text: job.schedule.text,
                    isEditable: store.canEditSchedule(job),
                    isBlocked: store.isScheduleEditBlocked(job),
                    action: { isEditingSchedule = true })
            }
            descriptionRow
        }
        .sheet(isPresented: $isEditingSchedule) {
            ScheduleEditSheet(job: job, store: store)
        }
    }

    @ViewBuilder
    private var descriptionRow: some View {
        if isMine {
            EditableDescriptionLine(job: job, store: store)
                .id(job.label)
        } else if let origin = job.originAppName {
            Text(origin)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }
}

/// 상태 알약: 점과 상태 글자를 상태 색 바탕에 담는다.
private struct StatusPill: View {
    let status: JobStatus

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(status: status)
            Text(status.text)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(textColor)
                .lineLimit(1)
        }
        // 줄 높이(10.5pt x 1.45)에 맞춘다.
        .frame(minHeight: 15)
        .padding(.vertical, 3)
        .padding(.horizontal, 9)
        .background(Capsule().fill(backgroundColor))
        .fixedSize()
    }

    private var textColor: Color {
        switch status {
        case .running: .green
        case .waiting: .blue
        case .failed: .red
        case .off, .completed: .secondary
        }
    }

    private var backgroundColor: Color {
        switch status {
        case .running: Color.green.opacity(0.18)
        case .waiting: Color.blue.opacity(0.16)
        case .failed: Color.red.opacity(0.16)
        case .off, .completed: Color.gray.opacity(0.14)
        }
    }
}

/// 일정 글자. 고칠 수 있으면 점선 밑줄 단추 모양이고, 아니면 글자만 보인다.
/// 점선은 글자 아래로 조금 띄워 그린다(SwiftUI 밑줄은 띄울 수 없다).
private struct ScheduleLabel: View {
    let text: String
    let isEditable: Bool
    /// 실행 중이거나 명령이 나가 있는 동안은 단추를 막는다.
    let isBlocked: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        if isEditable {
            Button(action: action) {
                label
                    .overlay(alignment: .bottom) {
                        DottedLine()
                            .stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [1, 1.5]))
                            .frame(height: 1)
                            .offset(y: 2.5)
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isHovered ? Color.gray.opacity(0.14) : .clear))
            }
            .buttonStyle(.plain)
            .disabled(isBlocked)
            .opacity(isBlocked ? 0.5 : 1)
            .onHover { isHovered = $0 && !isBlocked }
            .padding(.leading, -3)
        } else {
            label
        }
    }

    private var label: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(minHeight: 17)
    }

    private struct DottedLine: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}
