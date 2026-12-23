import GaugeCore

/// An amount of memory as the menu bar and the dropdown write it, for example "7.5 GB".
func memoryText(_ bytes: UInt64) -> String {
    Formatters.bytes(Int64(clamping: bytes), style: .memory)
}
