import Foundation
import Testing
@testable import Launchduck

struct AppInfoTests {
    @Test func defaultWindowSizeMatchesMockup() {
        #expect(AppInfo.defaultWindowSize.width == 733)
        #expect(AppInfo.defaultWindowSize.height == 453)
    }

    @Test func bundleIdentifierIsLaunchduck() {
        #expect(Bundle.main.bundleIdentifier == "com.angar2.launchduck")
    }

    @Test func sidebarWidthRules() {
        #expect(AppInfo.sidebarWidth == 270)
        #expect(AppInfo.sidebarMinWidth == 220)
        #expect(AppInfo.sidebarMaxWidth(windowWidth: 1000) == 500)
        #expect(AppInfo.sidebarMaxWidth(windowWidth: 733) == 366.5)
    }

    @Test func sidebarWidthIsClampedToMinAndHalfOfWindow() {
        #expect(AppInfo.clampedSidebarWidth(100, windowWidth: 1000) == 220)
        #expect(AppInfo.clampedSidebarWidth(300, windowWidth: 1000) == 300)
        #expect(AppInfo.clampedSidebarWidth(900, windowWidth: 1000) == 500)
        #expect(AppInfo.clampedSidebarWidth(270, windowWidth: 600) == 270)
        #expect(AppInfo.clampedSidebarWidth(400, windowWidth: 600) == 300)
    }

    @Test func windowMinSizeKeepsSidebarWithinHalf() {
        #expect(AppInfo.windowMinSize.width == 600)
        #expect(AppInfo.windowMinSize.height == 420)
        #expect(AppInfo.windowMinSize.width <= AppInfo.defaultWindowSize.width)
        #expect(AppInfo.windowMinSize.height <= AppInfo.defaultWindowSize.height)
        // 최소 폭에서도 최소 폭 사이드(220)가 창 폭의 50% 안에 든다.
        #expect(AppInfo.sidebarMinWidth <= AppInfo.windowMinSize.width * AppInfo.sidebarMaxWidthRatio)
        #expect(AppInfo.sidebarMaxWidth(windowWidth: 300) == 220)
    }
}
