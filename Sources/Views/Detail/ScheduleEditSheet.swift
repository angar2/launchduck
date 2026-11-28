// 일정 수정 창(시트): 종류, 시각·요일 또는 간격, 취소·저장
import SwiftUI

struct ScheduleEditSheet: View {
    let job: Job
    let store: JobStore

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ScheduleDraft
    @State private var isSaving = false
    @FocusState private var focus: Field?

    private enum Field { case hour, minute, count }

    init(job: Job, store: JobStore) {
        self.job = job
        self.store = store
        _draft = State(initialValue: ScheduleDraft(schedule: job.schedule))
    }

    var body: some View {
        // 간격은 제목 아래 3, 부제 아래 10, 칸 사이 9, 단추 위 12로 둔다.
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                Text("일정 수정")
                    .font(.system(size: 14, weight: .bold))
                Text(job.label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.bottom, 1)
            fieldRow("종류") {
                Picker("종류", selection: $draft.kind) {
                    ForEach(ScheduleDraft.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            switch draft.kind {
            case .fixedTime: fixedTimeFields
            case .interval: intervalFields
            }
            HStack(spacing: 8) {
                Spacer()
                Button("취소") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("저장", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 3)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 13)
        .frame(width: 388)
        // 강조색(요일 단추·저장 단추)은 파랑으로 고정한다(시스템 강조색을 따르지 않는다).
        .tint(.blue)
        .disabled(isSaving)
        .onAppear { focus = firstField }
        .onChange(of: draft.kind) { focus = firstField }
    }

    private var firstField: Field { draft.kind == .fixedTime ? .hour : .count }

    // MARK: 종류별 칸

    private var fixedTimeFields: some View {
        HStack(alignment: .top, spacing: 16) {
            fieldRow("시각") {
                HStack(spacing: 4) {
                    numberField($draft.hourText, field: .hour, width: 42, maxLength: 2)
                    Text(":").foregroundStyle(.secondary)
                    numberField($draft.minuteText, field: .minute, width: 42, maxLength: 2)
                }
            }
            fieldRow("요일") {
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { weekday in
                        WeekdayButton(name: ScheduleDraft.weekdayNames[weekday], isOn: draft.weekdays.contains(weekday)) {
                            draft.toggle(weekday: weekday)
                        }
                    }
                }
            }
        }
    }

    private var intervalFields: some View {
        fieldRow("간격") {
            HStack(spacing: 8) {
                numberField($draft.countText, field: .count, width: 80, maxLength: 6)
                Picker("단위", selection: $draft.unit) {
                    ForEach(ScheduleDraft.Unit.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Text("마다").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 부품

    private func fieldRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
                .frame(minHeight: 30)
        }
    }

    /// 숫자만 받는 짧은 입력칸(옅은 회색 둥근 상자). Enter는 저장이다.
    private func numberField(_ text: Binding<String>, field: Field, width: CGFloat, maxLength: Int) -> some View {
        TextField("", text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .multilineTextAlignment(.center)
            .padding(.vertical, 5)
            .padding(.horizontal, 9)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.gray.opacity(0.14)))
            .focused($focus, equals: field)
            .onChange(of: text.wrappedValue) { _, newValue in
                let digits = String(newValue.filter(\.isASCII).filter(\.isNumber).prefix(maxLength))
                if digits != newValue { text.wrappedValue = digits }
            }
            .onSubmit(save)
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            let closed = await store.saveSchedule(draft, label: job.label)
            isSaving = false
            if closed { dismiss() }
        }
    }
}

/// 요일 원형 단추. 누르면 켜고 끈다.
private struct WeekdayButton: View {
    let name: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOn ? Color.white : Color.secondary)
                .frame(width: 25, height: 25)
                .background(Circle().fill(isOn ? Color.blue : Color.gray.opacity(0.18)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name)요일")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
