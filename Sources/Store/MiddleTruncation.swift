// 긴 경로의 가운데를 …으로 줄이는 계산: 앞 40%, 뒤 60%를 남겨 파일 이름이 보이게 한다
import Foundation

enum MiddleTruncation {
    /// 앞뒤를 합쳐 `keep`글자를 남기고 가운데를 `…`으로 바꾼다. 앞은 올림한 40%, 나머지는 뒤다.
    static func shortened(_ full: String, keep: Int) -> String {
        let characters = Array(full)
        let keep = max(0, min(keep, characters.count))
        let head = Int((Double(keep) * 0.4).rounded(.up))
        let tail = keep - head
        return String(characters.prefix(head)) + "…" + String(characters.suffix(tail))
    }

    /// 들어가는 가장 긴 줄임 글자를 찾는다. 전체가 들어가면 그대로 쓴다. `fits`는 그 글자가 자리에 들어가는지 알려 준다.
    static func fit(_ full: String, fits: (String) -> Bool) -> String {
        if fits(full) { return full }
        var low = 0
        var high = full.count - 1
        var best = "…"
        while low <= high {
            let keep = (low + high) / 2
            let candidate = shortened(full, keep: keep)
            if fits(candidate) {
                best = candidate
                low = keep + 1
            } else {
                high = keep - 1
            }
        }
        return best
    }
}
