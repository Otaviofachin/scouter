/// Page counters from `host_statistics64(HOST_VM_INFO64)` used to compute the used memory.
public struct VMPageCounts: Equatable {
    public let internalPages: UInt64
    public let purgeablePages: UInt64
    public let wiredPages: UInt64
    public let compressedPages: UInt64

    public init(internalPages: UInt64, purgeablePages: UInt64, wiredPages: UInt64, compressedPages: UInt64) {
        self.internalPages = internalPages
        self.purgeablePages = purgeablePages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
    }

    /// Activity Monitor's "Memory Used": app memory (internal − purgeable) + wired + compressed.
    public func usedBytes(pageSize: UInt64) -> UInt64 {
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        return (appPages + wiredPages + compressedPages) * pageSize
    }
}

public struct MemorySummary: Equatable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let swapTotalBytes: UInt64
    public let swapUsedBytes: UInt64

    public init(totalBytes: UInt64, usedBytes: UInt64, swapTotalBytes: UInt64, swapUsedBytes: UInt64) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.swapTotalBytes = swapTotalBytes
        self.swapUsedBytes = swapUsedBytes
    }
}

public struct ProcessSample: Equatable {
    public let pid: Int32
    /// Executable path from `proc_pidpath`; nil when unreadable.
    public let executablePath: String?
    /// Short name from `proc_name`.
    public let name: String
    /// `ri_phys_footprint` from `proc_pid_rusage`.
    public let footprintBytes: UInt64

    public init(pid: Int32, executablePath: String?, name: String, footprintBytes: UInt64) {
        self.pid = pid
        self.executablePath = executablePath
        self.name = name
        self.footprintBytes = footprintBytes
    }
}

public struct MemorySnapshot: Equatable {
    public let summary: MemorySummary
    public let processes: [ProcessSample]

    public init(summary: MemorySummary, processes: [ProcessSample]) {
        self.summary = summary
        self.processes = processes
    }
}
