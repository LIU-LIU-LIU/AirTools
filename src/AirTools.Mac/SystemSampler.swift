import Foundation

struct SystemSample {
    var cpu: Double?
    var memory = "—"
    var disk = "—"
    var network = "—"
}

final class SystemSampler {
    private var previousCPU: [UInt32]?
    private var previousNetwork: (received: UInt64, sent: UInt64, time: TimeInterval)?
    private let gigabyte = Double(1 << 30)

    func sample() -> SystemSample {
        var value = SystemSample()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        var cpu = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: cpu) / MemoryLayout<integer_t>.stride)
        let cpuResult = withUnsafeMutablePointer(to: &cpu) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if cpuResult == KERN_SUCCESS {
            let ticks = [cpu.cpu_ticks.0, cpu.cpu_ticks.1, cpu.cpu_ticks.2, cpu.cpu_ticks.3]
            if let previousCPU {
                let deltas = zip(ticks, previousCPU).map { Double($0.0 &- $0.1) }
                let total = deltas.reduce(0, +)
                if total > 0 { value.cpu = (1 - deltas[Int(CPU_STATE_IDLE)] / total) * 100 }
            }
            previousCPU = ticks
        }

        var vm = vm_statistics64_data_t()
        count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.stride)
        let vmResult = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if vmResult == KERN_SUCCESS {
            let usedPages = UInt64(vm.internal_page_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
            let used = Double(usedPages * UInt64(vm_kernel_page_size)) / gigabyte
            value.memory = String(format: "%.1f / %.1f GiB", used, Double(ProcessInfo.processInfo.physicalMemory) / gigabyte)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let resources = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]), let available = resources.volumeAvailableCapacity {
            value.disk = String(format: "%.1f GiB 可用", Double(available) / gigabyte)
        }

        if let totals = networkTotals() {
            let now = ProcessInfo.processInfo.systemUptime
            if let previousNetwork, now > previousNetwork.time,
               totals.received >= previousNetwork.received, totals.sent >= previousNetwork.sent {
                let elapsed = now - previousNetwork.time
                let download = Double(totals.received - previousNetwork.received) / elapsed
                let upload = Double(totals.sent - previousNetwork.sent) / elapsed
                value.network = "↓ \(rate(download))  ↑ \(rate(upload))"
            }
            previousNetwork = (totals.received, totals.sent, now)
        }
        return value
    }

    private func networkTotals() -> (received: UInt64, sent: UInt64)? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return nil }
        defer { freeifaddrs(first) }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = current?.pointee {
            current = interface.ifa_next
            guard interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            received += UInt64(data.ifi_ibytes)
            sent += UInt64(data.ifi_obytes)
        }
        return (received, sent)
    }

    private func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond >= 1_048_576 { return String(format: "%.1f MiB/s", bytesPerSecond / 1_048_576) }
        return String(format: "%.0f KiB/s", bytesPerSecond / 1024)
    }
}
