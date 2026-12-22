// SPDX-License-Identifier: Apache-2.0
import Foundation
import JSONCLIEngine
import JSONFilterRuntime
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// The `swift-json` executable's host: POSIX descriptors, staged atomic file
/// installation and best-effort stderr. Adapters poll and use nonblocking
/// descriptors so cancellation can be observed between bounded reads/writes.
/// The kernel and filesystem's own work are outside quotas.
package final class CLIProcessHost: CLIHost {
    package init() {}
    package func openInput(_ path: String) throws -> any CLIByteSource { try DescriptorSource(path: path) }
    package func openOutput(destination: String?, overwrite: Bool, inputs: [String]) throws -> any CLIByteSink {
        try DescriptorSink(destination: destination, overwrite: overwrite, inputs: inputs)
    }
    package func writeDiagnostics(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        // Best effort has a fixed four-poll bound and no retry growth after terminal error.
        let flags = fcntl(STDERR_FILENO, F_GETFL)
        guard flags >= 0, fcntl(STDERR_FILENO, F_SETFL, flags | O_NONBLOCK) == 0 else { return }
        defer { _ = fcntl(STDERR_FILENO, F_SETFL, flags) }
        var offset = 0
        for _ in 0..<4 {
            if offset == bytes.count { break }
            var state = pollfd(fd: STDERR_FILENO, events: Int16(POLLOUT), revents: 0)
            guard unsafe poll(&state, 1, 100) > 0 else { continue }
            let count = bytes.withUnsafeBytes { unsafe writeDescriptor(STDERR_FILENO, $0.baseAddress!.advanced(by: offset), bytes.count - offset) }
            guard count > 0 else { break }; offset += count
        }
    }
}

private final class DescriptorSource: CLIByteSource {
    private let fd: Int32
    private let owned: Bool
    private let priorFlags: Int32
    init(path: String) throws {
        owned = path != "-"
        fd = unsafe (owned ? open(path, O_RDONLY | O_NONBLOCK) : STDIN_FILENO)
        guard fd >= 0 else { throw CLIError(.io, "openInput") }
        priorFlags = fcntl(fd, F_GETFL)
        guard priorFlags >= 0, fcntl(fd, F_SETFL, priorFlags | O_NONBLOCK) == 0 else {
            if owned { _ = close(fd) }; throw CLIError(.io, "nonblockingInput")
        }
    }
    deinit { if owned { _ = close(fd) } else { _ = fcntl(fd, F_SETFL, priorFlags) } }
    func read(maximum: Int, context: inout CLIJobContext) throws -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: maximum)
        while true {
            try context.work()
            var state = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = unsafe poll(&state, 1, 100)
            if ready < 0 { if errno == EINTR { continue }; throw CLIError(.io, "pollInput") }
            if ready == 0 { continue }
            let count = bytes.withUnsafeMutableBytes { unsafe readDescriptor(fd, $0.baseAddress, $0.count) }
            if count < 0 { if errno == EINTR || errno == EAGAIN { continue }; throw CLIError(.io, "readInput") }
            guard count > 0 else { return nil }
            return Array(bytes.prefix(count))
        }
    }
}

private final class DescriptorSink: CLIByteSink {
    private let fd: Int32
    private let priorFlags: Int32
    private let destination: String?
    private var staging: String?
    private let overwrite: Bool
    private var closed = false
    init(destination: String?, overwrite: Bool, inputs: [String]) throws {
        self.destination = destination; self.overwrite = overwrite
        if let destination {
            try Self.checkDestination(destination, overwrite: overwrite, inputs: inputs)
            let parent = URL(fileURLWithPath: destination).deletingLastPathComponent().path
            let temporary = parent + "/.swift-json-" + UUID().uuidString + ".tmp"
            let opened = unsafe open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
            guard opened >= 0 else { throw CLIError(.io, "openStaging") }
            fd = opened; staging = temporary
        } else { fd = STDOUT_FILENO }
        priorFlags = fcntl(fd, F_GETFL)
        guard priorFlags >= 0, fcntl(fd, F_SETFL, priorFlags | O_NONBLOCK) == 0 else {
            if destination != nil { _ = close(fd); if let staging { _ = unsafe unlink(staging) } }
            throw CLIError(.io, "nonblockingOutput")
        }
    }
    deinit {
        if !closed {
            if destination != nil { _ = close(fd) }
            else { _ = fcntl(fd, F_SETFL, priorFlags) }
        }
        if let staging { _ = unsafe unlink(staging) }
    }
    private static func checkDestination(_ path: String, overwrite: Bool, inputs: [String]) throws {
        var info = stat()
        if unsafe lstat(path, &info) == 0 {
            guard info.st_mode & mode_t(S_IFMT) != mode_t(S_IFLNK) else { throw CLIError(.io, "outputSymlink") }
            guard overwrite else { throw CLIError(.io, "outputExists") }
            for input in inputs where input != "-" {
                var source = stat()
                if unsafe stat(input, &source) == 0, info.st_dev == source.st_dev, info.st_ino == source.st_ino { throw CLIError(.io, "inputOutputCollision") }
            }
        } else if errno != ENOENT { throw CLIError(.io, "inspectOutput") }
        let target = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        for input in inputs where input != "-" {
            if URL(fileURLWithPath: input).standardizedFileURL.resolvingSymlinksInPath().path == target { throw CLIError(.io, "inputOutputCollision") }
        }
    }
    func write(_ bytes: [UInt8], range: Range<Int>, context: inout CLIJobContext) throws -> Int? {
        var state = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let ready = unsafe poll(&state, 1, 100)
        if ready < 0 { if errno == EINTR { return nil }; throw CLIError(.io, "pollOutput") }
        if ready == 0 { return nil }
        try context.checkpoint()
        let count = bytes.withUnsafeBytes { unsafe writeDescriptor(fd, $0.baseAddress!.advanced(by: range.lowerBound), range.count) }
        if count < 0 { if errno == EINTR || errno == EAGAIN { return nil }; throw CLIError(.io, "writeOutput") }
        return count
    }
    func finish(inputs: [String], context: inout CLIJobContext) throws {
        guard let destination, let staging else { return }
        // close(2) errors are operational, and no install happens before close succeeds.
        let status = close(fd); closed = true
        guard status == 0 else { throw CLIError(.io, "closeOutput") }
        try Self.checkDestination(destination, overwrite: overwrite, inputs: inputs)
        let installed = unsafe (overwrite ? rename(staging, destination) : link(staging, destination))
        guard installed == 0 else { throw CLIError(.io, "installOutput") }
        if !overwrite { _ = unsafe unlink(staging) }
        self.staging = nil
    }
}

private func readDescriptor(_ fd: Int32, _ bytes: UnsafeMutableRawPointer?, _ count: Int) -> Int {
    #if canImport(Darwin)
    unsafe Darwin.read(fd, bytes, count)
    #elseif canImport(Glibc)
    unsafe Glibc.read(fd, bytes, count)
    #elseif canImport(WASILibc)
    unsafe WASILibc.read(fd, bytes, count)
    #endif
}
private func writeDescriptor(_ fd: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
    #if canImport(Darwin)
    unsafe Darwin.write(fd, bytes, count)
    #elseif canImport(Glibc)
    unsafe Glibc.write(fd, bytes, count)
    #elseif canImport(WASILibc)
    unsafe WASILibc.write(fd, bytes, count)
    #endif
}

/// Process entry for the `swift-json` executable: process argv, POSIX host,
/// shared engine. Everything else lives in the engine behind `JSONCommands`.
package enum CLIProcess {
    package static func run() -> Int32 {
        CLIEngine.run(host: CLIProcessHost()) { context in
            (try CLIProcessArguments.read(context: &context), admitted: true)
        }
    }
}
