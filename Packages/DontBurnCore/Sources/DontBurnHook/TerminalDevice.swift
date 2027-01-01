import Foundation

/// The controlling terminal of a process.
public enum TerminalDevice {
    /// The name of the tty of process `processID`, such as `ttys004`, or `nil`
    /// when it has none or is gone. One `sysctl` call, not a list of every process.
    public static func name(ofProcess processID: Int32) -> String? {
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processID]
        // A process that is gone leaves the size at 0.
        guard sysctl(&name, u_int(name.count), &process, &size, nil, 0) == 0, size > 0 else { return nil }
        let device = process.kp_eproc.e_tdev
        // NODEV, (dev_t)-1, which Swift does not import.
        guard device != -1, let path = devname(device, S_IFCHR) else { return nil }
        return String(cString: path)
    }
}
