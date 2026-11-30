public struct SummaryRow: Equatable {
    public let title: String
    public let usage: String
    public let percent: String
}

public struct UsageRow: Equatable {
    public let label: String
    public let percent: String
    public let size: String
    public let isOthers: Bool
}

/// Everything the menu shows, already formatted, so the AppKit layer only lays it out.
public struct MenuContent: Equatable {
    public let summaryRows: [SummaryRow]
    public let usageRows: [UsageRow]
}

public let othersLabel = "Outros"

public func buildMenuContent(
    _ snapshot: MemorySnapshot,
    appNamesByBundlePath: [String: String],
    topCount: Int = defaultTopCount
) -> MenuContent {
    let summary = snapshot.summary
    let groups = groupProcesses(snapshot.processes, appNamesByBundlePath: appNamesByBundlePath)
    let ranking = buildRanking(groups, usedBytes: summary.usedBytes, topCount: topCount)

    let summaryRows = [
        SummaryRow(
            title: "RAM",
            usage: "\(formatSize(summary.usedBytes)) / \(formatSize(summary.totalBytes))",
            percent: formatPercent(summary.usedBytes, of: summary.totalBytes)),
        SummaryRow(
            title: "Swap",
            usage: "\(formatSize(summary.swapUsedBytes)) / \(formatSize(summary.swapTotalBytes))",
            percent: ""),
    ]

    let topRows = ranking.top.map { row in
        UsageRow(
            label: row.label,
            percent: formatPercent(row.bytes, of: summary.totalBytes),
            size: formatSize(row.bytes),
            isOthers: false)
    }
    let othersRow = UsageRow(
        label: othersLabel,
        percent: formatPercent(ranking.othersBytes, of: summary.totalBytes),
        size: formatSize(ranking.othersBytes),
        isOthers: true)

    return MenuContent(summaryRows: summaryRows, usageRows: topRows + [othersRow])
}
