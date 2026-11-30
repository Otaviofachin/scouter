import Darwin
import ScouterCore

enum MemoryReadError: Error {
    case systemCounters
}

/// Reads memory straight from the kernel (sysctl, Mach and libproc), without running commands.
enum SystemMemoryReader {
    private static let executablePathBufferSize = 4 * Int(MAXPATHLEN)
    private static let processNameBufferSize = 2 * Int(MAXCOMLEN) + 1

    static func readSnapshot() throws -> MemorySnapshot {
        guard
            let totalBytes = readTotalBytes(),
            let pageCounts = readPageCounts(),
            let swapUsage = readSwapUsage()
        else {
            throw MemoryReadError.systemCounters
        }

        let summary = MemorySummary(
            totalBytes: totalBytes,
            usedBytes: pageCounts.usedBytes(pageSize: UInt64(vm_kernel_page_size)),
            swapTotalBytes: swapUsage.xsu_total,
            swapUsedBytes: swapUsage.xsu_used)
        return MemorySnapshot(summary: summary, processes: listProcessIds().compactMap(readProcess))
    }

    private static func readSysctl<Value>(_ name: String, as _: Value.Type, initialValue: Value) -> Value? {
        var value = initialValue
        var size = MemoryLayout<Value>.size
        let result = withUnsafeMutableBytes(of: &value) { valueBytes in
            sysctlbyname(name, valueBytes.baseAddress, &size, nil, 0)
        }
        return result == 0 ? value : nil
    }

    private static func readTotalBytes() -> UInt64? {
        readSysctl("hw.memsize", as: UInt64.self, initialValue: 0)
    }

    private static func readSwapUsage() -> xsw_usage? {
        readSysctl("vm.swapusage", as: xsw_usage.self, initialValue: xsw_usage())
    }

    private static func readPageCounts() -> VMPageCounts? {
        var statistics = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { statisticsPointer in
            statisticsPointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { integerPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, integerPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return nil
        }
        return VMPageCounts(
            internalPages: UInt64(statistics.internal_page_count),
            purgeablePages: UInt64(statistics.purgeable_count),
            wiredPages: UInt64(statistics.wire_count),
            compressedPages: UInt64(statistics.compressor_page_count))
    }

    private static func listProcessIds() -> [pid_t] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else {
            return []
        }
        // Processes can start between the two calls, so leave some headroom.
        var processIds = [pid_t](repeating: 0, count: Int(estimatedCount) * 2)
        let bufferSize = Int32(processIds.count * MemoryLayout<pid_t>.size)
        let listedCount = processIds.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, bufferSize)
        }
        return Array(processIds.prefix(max(0, Int(listedCount)))).filter { $0 > 0 }
    }

    /// Processes owned by other users (root, _windowserver) are not readable without root:
    /// they are skipped and end up in "Outros".
    private static func readProcess(_ pid: pid_t) -> ProcessSample? {
        guard let footprintBytes = readFootprintBytes(pid) else {
            return nil
        }
        return ProcessSample(
            pid: pid,
            executablePath: readExecutablePath(pid),
            name: readProcessName(pid),
            footprintBytes: footprintBytes)
    }

    private static func readFootprintBytes(_ pid: pid_t) -> UInt64? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { usagePointer in
            usagePointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rawPointer in
                proc_pid_rusage(pid, RUSAGE_INFO_V4, rawPointer)
            }
        }
        return result == 0 ? usage.ri_phys_footprint : nil
    }

    private static func readExecutablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: executablePathBufferSize)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(cString: buffer) : nil
    }

    private static func readProcessName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: processNameBufferSize)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(cString: buffer) : ""
    }
}
