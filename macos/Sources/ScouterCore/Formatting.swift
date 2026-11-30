private let bytesPerMiB: UInt64 = 1024 * 1024
private let mebibytesPerGiB: UInt64 = 1024

/// "2,6": one decimal place with a comma, as in pt-BR.
private func formatDecimal(_ value: Double) -> String {
    let tenths = Int((value * 10).rounded())
    return "\(tenths / 10),\(tenths % 10)"
}

/// - Returns: e.g. "0 B", "412 MiB", "2,6 GiB".
public func formatSize(_ bytes: UInt64) -> String {
    if bytes == 0 {
        return "0 B"
    }
    let roundedMiB = UInt64((Double(bytes) / Double(bytesPerMiB)).rounded())
    if roundedMiB < mebibytesPerGiB {
        return "\(roundedMiB) MiB"
    }
    return "\(formatDecimal(Double(bytes) / Double(bytesPerMiB * mebibytesPerGiB))) GiB"
}

/// - Returns: e.g. "18,4%".
public func formatPercent(_ part: UInt64, of total: UInt64) -> String {
    let percent = total > 0 ? Double(part) / Double(total) * 100 : 0
    return "\(formatDecimal(percent))%"
}
