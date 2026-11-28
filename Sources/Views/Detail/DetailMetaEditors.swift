// 상세 정보 줄의 제자리 편집 뷰: 설명 줄과 프로젝트 칩
import SwiftUI

/// 입력칸 바탕: 옅은 회색 둥근 상자.
private extension View {
    func inlineFieldBackground(radius: CGFloat) -> some View {
        padding(.vertical, 3)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.gray.opacity(0.14)))
    }
}

/// 설명 한 줄. 누르면 여러 줄 입력칸이 된다. 비어 있으면 점선 칸 안에 흐린 `+ 설명`이 보인다.
/// 편집 중에는 이 뷰의 `isEditing`만 쓰므로 목록·상태가 갱신돼도 입력이 끊기지 않는다.
struct EditableDescriptionLine: View {
    let job: Job
    let store: JobStore

    @State private var isEditing = false
    @State private var isHovered = false

    var body: some View {
        if isEditing {
            InlineTextField(initialText: job.description ?? "", isMultiline: true, onFinish: finish)
                .inlineFieldBackground(radius: 9)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            display
                .contentShape(Rectangle())
                .onTapGesture(perform: beginEditing)
                .accessibilityLabel("설명")
                .accessibilityAddTraits(.isButton)
        }
    }

    @ViewBuilder
    private var display: some View {
        if let text = job.description, !text.isEmpty {
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .frame(minHeight: 17)
                .padding(.vertical, 1)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isHovered ? Color.gray.opacity(0.14) : .clear))
                .onHover { isHovered = $0 }
                .padding(.leading, -6)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            // 칸은 글자에 맞춘 폭이고, 마우스를 올리면 설명 줄처럼 옅은 바탕이 깔린다.
            Text("+ 설명")
                .font(.system(size: 11.5))
                .foregroundStyle(isHovered ? .secondary : .tertiary)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    shape.fill(isHovered ? Color.gray.opacity(0.14) : .clear)
                    shape.strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
                .onHover { isHovered = $0 }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func beginEditing() {
        if store.isAppDataReadOnly {
            store.showToast(JobStore.corruptAppDataMessage)
        } else {
            isEditing = true
        }
    }

    private func finish(_ text: String?) {
        isEditing = false
        guard let text else { return }
        let label = job.label
        Task { await store.setDescription(text, for: label) }
    }
}

/// 프로젝트 칩: 폴더 아이콘과 프로젝트 이름(없으면 `미분류`). 누르면 한 줄 입력칸이 된다.
struct EditableProjectChip: View {
    let job: Job
    let store: JobStore

    @State private var isEditing = false
    @State private var isHovered = false

    var body: some View {
        if isEditing {
            InlineTextField(
                initialText: job.project ?? "",
                maxLength: AppDataField.maxProjectLength,
                suggestions: store.projectNames,
                onFinish: finish)
                .inlineFieldBackground(radius: 9)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Button(action: beginEditing) {
                HStack(spacing: 5) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 9))
                        .opacity(0.75)
                    Text(job.project ?? JobListLayout.unclassifiedTitle)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(isHovered ? Color.primary : Color.secondary)
                .padding(.vertical, 3)
                .padding(.leading, 7)
                .padding(.trailing, 8)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.gray.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .fixedSize()
        }
    }

    private func beginEditing() {
        if store.isAppDataReadOnly {
            store.showToast(JobStore.corruptAppDataMessage)
        } else {
            isEditing = true
        }
    }

    private func finish(_ text: String?) {
        isEditing = false
        guard let text else { return }
        let label = job.label
        Task { await store.setProject(text, for: label) }
    }
}
