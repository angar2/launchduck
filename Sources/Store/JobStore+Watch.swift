// 바깥 변경 반영: 설정 파일 폴더·jobs.json·선택한 작업의 로그를 감시해 묶어서 한 번 다시 읽는다
import Foundation

extension JobStore {
    /// 변경 알림이 온 뒤 이만큼 기다렸다가 읽는다. 그 사이 온 변경은 같은 읽기에 묶인다.
    static let defaultExternalChangeSettle: Duration = .milliseconds(250)

    /// 지금 감시할 경로: 설정 파일 폴더, `jobs.json`, 선택한 작업의 로그 파일(`StandardOutPath`·`StandardErrorPath`).
    var watchTargets: [URL] {
        var targets = [paths.launchAgentsDirectory, paths.jobsFile]
        for path in [selectedJob?.definition.standardOutPath, selectedJob?.definition.standardErrorPath] {
            guard let path, !path.isEmpty else { continue }
            let url = URL(fileURLWithPath: path)
            if !targets.contains(url) { targets.append(url) }
        }
        return targets
    }

    /// 창이 보이면 감시를 켠다. 감시가 켜져 있는 동안 선택이 바뀌면 `refreshWatchTargets()`가 로그 경로를 바꾼다.
    func startWatching() {
        isWatching = true
        watcher.onChange = { [weak self] urls in self?.handleExternalChange(urls) }
        refreshWatchTargets()
    }

    /// 창이 가려지면 감시를 끈다. 기다리던 읽기도 버린다(창이 다시 보일 때 전체를 읽는다).
    func stopWatching() {
        isWatching = false
        watcher.stop()
        watchedTargets = []
        externalTask?.cancel()
        externalTask = nil
        pendingReload = false
        pendingDetail = false
    }

    /// 감시할 경로가 달라졌으면 감시기에 알린다. 선택이 바뀌었거나 설정 파일의 로그 경로가 바뀌었을 때다.
    func refreshWatchTargets() {
        guard isWatching else { return }
        let targets = watchTargets
        guard targets != watchedTargets else { return }
        let logChanged = Set(targets.dropFirst(2)) != Set(watchedTargets.dropFirst(2))
        watchedTargets = targets
        watcher.watch(targets)
        // 새로 감시하기 전에 붙은 줄이 있을 수 있으니, 로그 경로가 바뀌었을 때는 상세를 한 번 다시 읽게 한다.
        if logChanged { detailRevision += 1 }
    }

    /// 감시기가 바뀐 경로를 알려 올 때.
    func handleExternalChange(_ urls: [URL]) {
        let filesChanged = urls.contains(paths.launchAgentsDirectory) || urls.contains(paths.jobsFile)
        let logChanged = urls.contains { $0 != paths.launchAgentsDirectory && $0 != paths.jobsFile }
        guard filesChanged || logChanged else { return }
        pendingReload = pendingReload || filesChanged
        pendingDetail = pendingDetail || logChanged
        guard externalTask == nil else { return }
        externalTask = Task { [weak self] in await self?.drainExternalChanges() }
    }

    /// 쌓인 변경을 읽는다. 읽는 동안 또 온 변경은 끝난 뒤 한 번 더 읽는다.
    private func drainExternalChanges() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: externalChangeSettle)
            // 앱이 명령을 내리는 중(일정 저장의 쓰기 → 내리기 → 올리기)에 읽으면 작업이 잠깐 꺼짐으로 비친다.
            // 그 작업은 끝에서 스스로 다시 읽으므로, 끝난 뒤에 한 번만 읽는다.
            while !controlPendingLabels.isEmpty, !Task.isCancelled {
                try? await Task.sleep(for: externalChangeSettle)
            }
            guard !Task.isCancelled else { return }
            let (needsReload, needsDetail) = (pendingReload, pendingDetail)
            pendingReload = false
            pendingDetail = false
            guard needsReload || needsDetail else {
                externalTask = nil
                return
            }
            if needsReload { await reload() }
            // 설정 파일이 바뀌면 설정 카드가, 로그가 바뀌면 로그 카드가 다시 읽히도록 상세에 알린다.
            detailRevision += 1
        }
    }
}
