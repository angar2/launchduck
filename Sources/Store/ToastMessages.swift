// 화면 아래 알림(토스트)에 띄우는 문구 모음. 여러 곳이 같은 문구를 쓰므로 한 곳에 둔다
import Foundation

enum ToastMessage {
    static let saved = "저장 완료"
    static let turnedOn = "켜기 완료"
    static let turnedOff = "끄기 완료"
    static let started = "실행 시작"
    static let restarted = "다시 시작 완료"
    static let moved = "이동 완료"
    static let pickWeekdays = "요일 선택 필요"
    static let corruptAppData = "jobs.json 손상, 읽기 전용으로 열림"
}
