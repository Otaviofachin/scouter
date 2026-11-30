public struct ProcessGroup: Equatable {
    public let key: String
    public let label: String
    public let showsCount: Bool
    public var bytes: UInt64
    public var count: Int

    /// Terminal programs show how many processes they have: "node (17)".
    public var displayLabel: String {
        showsCount && count > 1 ? "\(label) (\(count))" : label
    }
}

public struct RankingRow: Equatable {
    public let label: String
    public let bytes: UInt64
}

public struct Ranking: Equatable {
    public let top: [RankingRow]
    public let othersBytes: UInt64
}

struct GroupIdentity: Equatable {
    let key: String
    let label: String
    let showsCount: Bool
}

public let defaultTopCount = 5

private let dockerIdentity = GroupIdentity(key: "docker", label: "Docker", showsCount: false)
private let virtualMachineIdentity = GroupIdentity(key: "virtual-machine", label: "Máquina virtual", showsCount: false)
private let dockerBundleSuffix = "/Docker.app"
private let virtualMachineServiceName = "com.apple.Virtualization.VirtualMachine"

/// "/Applications/Google Chrome.app/Contents/Frameworks/.../Helper.app/Contents/MacOS/Helper"
/// → "/Applications/Google Chrome.app". The outermost bundle is the app the user opened.
public func outermostAppBundlePath(of executablePath: String) -> String? {
    guard let bundleEnd = executablePath.firstRange(of: ".app/") else { return nil }
    return String(executablePath[..<bundleEnd.lowerBound]) + ".app"
}

private func lastPathComponent(_ path: String) -> String {
    path.split(separator: "/").last.map(String.init) ?? path
}

private func bundleDisplayName(_ bundlePath: String) -> String {
    String(lastPathComponent(bundlePath).dropLast(".app".count))
}

private func isVersionLike(_ name: String) -> Bool {
    !name.isEmpty && name.allSatisfy { ("0"..."9").contains($0) || $0 == "." }
}

/// The executable's basename, or the process name when there is no path or the
/// executable is named after a version (e.g. ~/.local/share/claude/versions/2.1.332).
private func processName(_ process: ProcessSample) -> String {
    let executableName = process.executablePath.map(lastPathComponent) ?? ""
    return executableName.isEmpty || isVersionLike(executableName) ? process.name : executableName
}

private func isDockerBundle(_ bundlePath: String?) -> Bool {
    bundlePath?.hasSuffix(dockerBundleSuffix) ?? false
}

/// Virtualization.framework runs each VM in an XPC service outside the app that started it.
private func isVirtualMachineService(_ process: ProcessSample) -> Bool {
    if let executablePath = process.executablePath {
        return lastPathComponent(executablePath) == virtualMachineServiceName
    }
    // proc_name truncates long names, so only a prefix is reliable.
    return virtualMachineServiceName.hasPrefix(process.name) && process.name.count >= "com.apple.Virtual".count
}

func resolveGroup(
    _ process: ProcessSample,
    appNamesByBundlePath: [String: String],
    isDockerRunning: Bool
) -> GroupIdentity {
    if isVirtualMachineService(process) {
        return isDockerRunning ? dockerIdentity : virtualMachineIdentity
    }

    if let bundlePath = process.executablePath.flatMap(outermostAppBundlePath) {
        if isDockerBundle(bundlePath) {
            return dockerIdentity
        }
        let label = appNamesByBundlePath[bundlePath] ?? bundleDisplayName(bundlePath)
        return GroupIdentity(key: "app:\(bundlePath)", label: label, showsCount: false)
    }

    let name = processName(process)
    return GroupIdentity(key: "process:\(name)", label: name, showsCount: true)
}

/// - Parameter appNamesByBundlePath: display names of running apps, keyed by bundle path.
/// - Returns: groups sorted by memory, largest first.
public func groupProcesses(
    _ processes: [ProcessSample],
    appNamesByBundlePath: [String: String] = [:]
) -> [ProcessGroup] {
    let isDockerRunning = processes.contains { isDockerBundle($0.executablePath.flatMap(outermostAppBundlePath)) }

    var groupsByKey: [String: ProcessGroup] = [:]
    for process in processes {
        let identity = resolveGroup(process, appNamesByBundlePath: appNamesByBundlePath, isDockerRunning: isDockerRunning)
        var group = groupsByKey[identity.key]
            ?? ProcessGroup(key: identity.key, label: identity.label, showsCount: identity.showsCount, bytes: 0, count: 0)
        group.bytes += process.footprintBytes
        group.count += 1
        groupsByKey[identity.key] = group
    }

    return groupsByKey.values.sorted { first, second in
        first.bytes != second.bytes ? first.bytes > second.bytes : first.label < second.label
    }
}

/// Others = used memory minus the top groups, so the rows add up to the used total.
/// Footprint and "Memory Used" are not the same measure, hence the floor at zero.
public func buildRanking(_ groups: [ProcessGroup], usedBytes: UInt64, topCount: Int = defaultTopCount) -> Ranking {
    let top = groups.prefix(topCount).map { RankingRow(label: $0.displayLabel, bytes: $0.bytes) }
    let topBytes = top.reduce(UInt64(0)) { $0 + $1.bytes }
    return Ranking(top: top, othersBytes: usedBytes > topBytes ? usedBytes - topBytes : 0)
}
