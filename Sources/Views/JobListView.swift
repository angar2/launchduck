// 왼쪽 목록: 내 작업은 프로젝트별 접이식 폴더, 그 외는 평평한 카드 목록
import SwiftUI

struct JobListView: View {
    let store: JobStore

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                switch store.tab {
                case .mine:
                    ForEach(store.folders) { folder in
                        FolderHeader(folder: folder, isCollapsed: store.isCollapsed(folder)) {
                            withAnimation(.easeInOut(duration: 0.2)) { store.toggleFolder(folder) }
                        }
                        if !store.isCollapsed(folder) {
                            cards(folder.jobs)
                        }
                    }
                case .others:
                    cards(store.jobs(in: .others))
                }
            }
            .padding(7)
        }
    }

    private func cards(_ jobs: [Job]) -> some View {
        ForEach(jobs) { job in
            JobCardView(job: job, isSelected: job.label == store.selectedLabel) {
                store.select(job.label)
            } move: {
                Task { await store.moveToOtherTab(job.label) }
            }
        }
    }
}

/// 폴더 머리: 이름, 작업 수, 접힘 표시. 누르면 접고 편다.
private struct FolderHeader: View {
    let folder: JobFolder
    let isCollapsed: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(folder.title)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(folder.jobs.count)")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
                .padding(.trailing, 4)
            DisclosureTriangle(isOpen: !isCollapsed)
        }
        // 줄 높이(10.5pt x 1.45)에 맞춘다.
        .frame(minHeight: 15)
        .padding(.horizontal, 8)
        .padding(.top, 3)
        .padding(.bottom, 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isCollapsed ? "접힘" : "펼침")
        .accessibilityAction { toggle() }
    }
}
