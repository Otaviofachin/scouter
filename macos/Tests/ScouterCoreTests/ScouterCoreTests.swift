import XCTest
@testable import ScouterCore

private let kibibyte: UInt64 = 1024

private func sample(_ executablePath: String?, name: String = "", kib: UInt64 = 1) -> ProcessSample {
    ProcessSample(pid: 1, executablePath: executablePath, name: name, footprintBytes: kib * kibibyte)
}

private func identity(
    _ process: ProcessSample,
    appNames: [String: String] = [:],
    isDockerRunning: Bool = false
) -> GroupIdentity {
    resolveGroup(process, appNamesByBundlePath: appNames, isDockerRunning: isDockerRunning)
}

private let chromePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
private let chromeHelperPath = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework"
    + "/Versions/131.0/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
private let dockerBackendPath = "/Applications/Docker.app/Contents/MacOS/com.docker.backend"
private let virtualMachinePath = "/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices"
    + "/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine"

final class UsedMemoryTests: XCTestCase {
    func testUsedMemoryIsAppMemoryPlusWiredPlusCompressed() {
        let pages = VMPageCounts(internalPages: 1000, purgeablePages: 100, wiredPages: 300, compressedPages: 200)
        XCTAssertEqual(pages.usedBytes(pageSize: 16384), (900 + 300 + 200) * 16384)
    }

    func testAppMemoryNeverGoesNegative() {
        let pages = VMPageCounts(internalPages: 50, purgeablePages: 80, wiredPages: 10, compressedPages: 0)
        XCTAssertEqual(pages.usedBytes(pageSize: 4096), 10 * 4096)
    }
}

final class GroupingTests: XCTestCase {
    func testOutermostBundleOfNestedHelper() {
        XCTAssertEqual(outermostAppBundlePath(of: chromeHelperPath), "/Applications/Google Chrome.app")
        XCTAssertNil(outermostAppBundlePath(of: "/opt/homebrew/bin/node"))
        XCTAssertNil(outermostAppBundlePath(of: "/Users/u/my.application/bin/tool"))
    }

    func testAppBundleUsesRunningAppName() {
        let appNames = ["/Applications/Google Chrome.app": "Google Chrome"]
        XCTAssertEqual(
            identity(sample(chromeHelperPath), appNames: appNames),
            GroupIdentity(key: "app:/Applications/Google Chrome.app", label: "Google Chrome", showsCount: false))
    }

    func testAppBundleWithoutRunningAppFallsBackToBundleName() {
        XCTAssertEqual(identity(sample("/Applications/Zed.app/Contents/MacOS/zed")).label, "Zed")
    }

    func testCommandLineProcessUsesExecutableNameAndShowsCount() {
        XCTAssertEqual(
            identity(sample("/opt/homebrew/bin/node", name: "node")),
            GroupIdentity(key: "process:node", label: "node", showsCount: true))
    }

    func testFallsBackToProcessNameWithoutPathOrWithVersionNamedExecutable() {
        XCTAssertEqual(identity(sample(nil, name: "launchd")).label, "launchd")
        XCTAssertEqual(identity(sample("/Users/u/.local/share/claude/versions/2.1.332", name: "claude")).label, "claude")
    }

    func testDockerBundleBecomesDocker() {
        XCTAssertEqual(identity(sample(dockerBackendPath)), GroupIdentity(key: "docker", label: "Docker", showsCount: false))
    }

    func testVirtualMachineJoinsDockerOnlyWhenDockerIsRunning() {
        XCTAssertEqual(identity(sample(virtualMachinePath), isDockerRunning: true).key, "docker")
        XCTAssertEqual(
            identity(sample(virtualMachinePath), isDockerRunning: false),
            GroupIdentity(key: "virtual-machine", label: "Máquina virtual", showsCount: false))
    }

    func testVirtualMachineRecognizedByTruncatedNameWhenPathIsUnreadable() {
        XCTAssertEqual(identity(sample(nil, name: "com.apple.Virtualization.Virtu"), isDockerRunning: true).key, "docker")
        XCTAssertEqual(identity(sample(nil, name: "com.apple")).key, "process:com.apple")
    }

    func testGroupProcessesSumsAndSortsLargestFirst() {
        let groups = groupProcesses(
            [
                sample(chromePath, kib: 100),
                sample("/Users/u/.local/share/claude/versions/2.1.330", name: "claude", kib: 50),
                sample(chromeHelperPath, kib: 200),
                sample("/Users/u/.local/share/claude/versions/2.1.332", name: "claude", kib: 50),
                sample(virtualMachinePath, kib: 900),
                sample(dockerBackendPath, kib: 100),
            ],
            appNamesByBundlePath: ["/Applications/Google Chrome.app": "Google Chrome"])

        XCTAssertEqual(groups.map(\.displayLabel), ["Docker", "Google Chrome", "claude (2)"])
        XCTAssertEqual(groups.map(\.bytes), [1000 * kibibyte, 300 * kibibyte, 100 * kibibyte])
    }

    func testVirtualMachineWithoutDockerStaysSeparate() {
        let groups = groupProcesses([sample(virtualMachinePath, kib: 900)])
        XCTAssertEqual(groups.map(\.label), ["Máquina virtual"])
    }
}

final class RankingTests: XCTestCase {
    private func group(_ label: String, _ bytes: UInt64, count: Int = 1, showsCount: Bool = false) -> ProcessGroup {
        ProcessGroup(key: label, label: label, showsCount: showsCount, bytes: bytes, count: count)
    }

    func testTopFiveAndOthersAddUpToUsedMemory() {
        let groups = [
            group("a", 700), group("b", 600), group("claude", 500, count: 2, showsCount: true),
            group("d", 400), group("e", 300), group("f", 200), group("g", 100),
        ]
        let ranking = buildRanking(groups, usedBytes: 2800 + 1000)

        XCTAssertEqual(ranking.top.map(\.label), ["a", "b", "claude (2)", "d", "e"])
        XCTAssertEqual(ranking.othersBytes, 200 + 100 + 1000)
    }

    func testOthersNeverGoesNegative() {
        XCTAssertEqual(buildRanking([group("a", 700)], usedBytes: 500).othersBytes, 0)
    }

    func testCountIsHiddenForSingleProcess() {
        XCTAssertEqual(buildRanking([group("solo", 50, showsCount: true)], usedBytes: 50).top.first?.label, "solo")
    }
}

final class FormattingTests: XCTestCase {
    func testFormatSize() {
        XCTAssertEqual(formatSize(0), "0 B")
        XCTAssertEqual(formatSize(421_888 * kibibyte), "412 MiB")
        XCTAssertEqual(formatSize(2_726_297 * kibibyte), "2,6 GiB")
        XCTAssertEqual(formatSize(16 * 1024 * 1024 * kibibyte), "16,0 GiB")
        XCTAssertEqual(formatSize(1_048_570 * kibibyte), "1,0 GiB")
    }

    func testFormatPercent() {
        XCTAssertEqual(formatPercent(1, of: 8), "12,5%")
        XCTAssertEqual(formatPercent(5, of: 0), "0,0%")
    }
}

final class MenuContentTests: XCTestCase {
    func testBuildsSummaryRankingAndOthers() {
        let gibibyte = 1024 * 1024 * kibibyte
        let snapshot = MemorySnapshot(
            summary: MemorySummary(
                totalBytes: 16 * gibibyte, usedBytes: 8 * gibibyte,
                swapTotalBytes: 2 * gibibyte, swapUsedBytes: 0),
            processes: [
                ProcessSample(pid: 10, executablePath: chromePath, name: "Google Chrome", footprintBytes: 2 * gibibyte),
                ProcessSample(pid: 20, executablePath: "/opt/homebrew/bin/node", name: "node", footprintBytes: gibibyte),
            ])

        let content = buildMenuContent(
            snapshot, appNamesByBundlePath: ["/Applications/Google Chrome.app": "Google Chrome"])

        XCTAssertEqual(content.summaryRows, [
            SummaryRow(title: "RAM", usage: "8,0 GiB / 16,0 GiB", percent: "50,0%"),
            SummaryRow(title: "Swap", usage: "0 B / 2,0 GiB", percent: ""),
        ])
        XCTAssertEqual(content.usageRows, [
            UsageRow(label: "Google Chrome", percent: "12,5%", size: "2,0 GiB", isOthers: false),
            UsageRow(label: "node", percent: "6,3%", size: "1,0 GiB", isOthers: false),
            UsageRow(label: "Outros", percent: "31,3%", size: "5,0 GiB", isOthers: true),
        ])
    }
}
