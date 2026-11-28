// 오른쪽 상세 화면: 선택한 작업의 머리 줄·정보 줄·설정 카드·로그 카드를 위에서부터 쌓는다
import SwiftUI

struct DetailView: View {
    let store: JobStore

    @State private var isConfigOpen = true
    @State private var isLogOpen = true
    /// 마지막으로 읽은 설정·로그 내용과 그 작업의 Label.
    @State private var loaded: (label: String, content: JobDetailContent)?

    var body: some View {
        if let job = store.selectedJob {
            let content = loaded?.label == job.label ? loaded?.content ?? .empty : .empty
            VStack(alignment: .leading, spacing: 9) {
                VStack(alignment: .leading, spacing: 11) {
                    DetailHeaderView(job: job, store: store)
                    DetailInfoView(job: job, store: store)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
                DetailConfigCard(
                    path: job.definition.fileURL.path,
                    runs: content.config,
                    isOpen: $isConfigOpen,
                    fillsHeight: content.log == nil || !isLogOpen)
                if let log = content.log {
                    DetailLogCard(log: log, isOpen: $isLogOpen)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // 선택이 바뀌거나 상태가 바뀔 때(실행이 끝나 로그가 늘었을 때 등), 바깥에서 설정 파일·로그가 바뀔 때 설정·로그를 다시 읽는다.
            .task(id: ReloadKey(job: job, revision: store.detailRevision)) {
                let result = await JobDetailLoader.loadInBackground(job.definition)
                guard !Task.isCancelled else { return }
                loaded = (job.label, result)
            }
        } else {
            Color.clear
        }
    }

    /// 이 값이 바뀌면 설정·로그를 다시 읽는다.
    private struct ReloadKey: Hashable {
        let label: String
        let path: String
        let status: String
        let runs: Int?
        /// 일정을 고치면 설정 카드가 새 설정 파일을 다시 읽는다.
        let schedule: String
        /// 바깥에서 설정 파일이나 로그가 바뀌면 오르는 번호(`JobStore+Watch.swift`).
        let revision: Int

        init(job: Job, revision: Int) {
            self.revision = revision
            label = job.label
            path = job.definition.fileURL.path
            status = job.status.text
            runs = job.runtime.runs
            schedule = job.schedule.text
        }
    }
}
