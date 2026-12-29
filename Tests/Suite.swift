import Foundation
#if !STANDALONE
import XCTest
@testable import ChatFold
#endif

@MainActor
final class Suite {
    var failures: [String] = []
    var count = 0

    func expect(_ value: Bool, _ name: String, line: Int = #line) {
        count += 1
        if !value { failures.append("第 \(line) 行 · \(name)") }
    }

    func run() async {
        recognition()
        launchChoices()
        sessionStates()
        logoutMenus()
        discovery()
        editing()
        rememberMultiple()
        matchMultiple()
        offlineAccounts()
        accountLogins()
        legacyLogins()
        nicknameMatching()
        accountRemoval()
        profileLayouts()
        unreadBadges()
        persistence()
        layout()
        await switching()
        await automaticPlacement()
        await fallback()
        await follow()
        await responsiveSwitching()
        await mixedGeometry()
        await screenLimit()
        await transientSuccess()
        await slowAnimation()
        await roundedFrame()
        await resumeShift()
        await onePointDrift()
        await delayedWindow()
        #if !CORE_ONLY
        deskBehavior()
        manualWeChatProfiles()
        accountRows()
        accountSwitching()
        switchedWhileClosed()
        upgradedAccounts()
        await unidentifiedAccounts()
        limitedAccounts()
        multiLaunch()
        copyOwnership()
        await badgesWhileRunning()
        await unreadNavigation()
        badgesAfterLogout()
        travel()
        unknownState()
        processExit()
        avatars()
        shortcuts()
        #endif
    }
}

#if STANDALONE
@main
struct Runner {
    @MainActor static func main() async {
        let checks = Suite()
        await checks.run()
        for failed in checks.failures { print("失败 · \(failed)") }
        print("共 \(checks.count) 项检查，失败 \(checks.failures.count) 项")
        if !checks.failures.isEmpty { exit(1) }
    }
}
#else
final class ChatFoldTests: XCTestCase {
    @MainActor func testChatFold() async {
        let checks = Suite()
        await checks.run()
        for failure in checks.failures { XCTFail(failure) }
    }
}
#endif
