import CryptoKit
import Darwin
import Foundation

enum WorkshopExecutionError: LocalizedError {
    case consentRequired, invalidTask, invalidProgram, identityChanged, programChanged, taskChanged, busy, timedOut, outputTooLarge
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .consentRequired: return "请明确同意高级本机执行；所选程序具有当前 App 的电脑访问范围，不受组件目录隔离。"
        case .invalidTask: return "本机任务参数或执行额度无效。"
        case .invalidProgram: return "请选择有效、可执行的普通本机程序。"
        case .identityChanged: return "组件包或实例已变化，请重新绑定本机程序。"
        case .programChanged: return "所选本机程序的文件身份或内容已变化，请重新绑定。"
        case .taskChanged: return "固定任务模板已变化，请重新绑定本机程序。"
        case .busy: return "本机执行任务正在运行，请稍后重试。"
        case .timedOut: return "本机执行超过任务时限，已请求终止进程组。"
        case .outputTooLarge: return "本机执行输出超过任务额度，已请求终止进程组。"
        case .failed(let reason): return "本机执行失败（\(reason)）。"
        }
    }
}

/// Only host UI creates this after an explicit program selection and consent.
/// It is installation data, never a package manifest or JavaScript payload.
struct WorkshopExecutionBinding: Codable, Equatable, Sendable {
    static let unrestrictedTrustLevel = "advanced-unrestricted"
    let identity: WorkshopInvocationIdentity
    let taskID: String
    let trustLevel: String
    let programPath: String
    let programSHA256: String
    let programSize: UInt64
    let programModifiedAt: Date
    let programFileNumber: UInt64
    let taskSHA256: String
    let createdAt: Date
    var programBookmark: Data? = nil

    static func make(programURL: URL, task: WorkshopLocalExecutionTask, identity: WorkshopInvocationIdentity,
                     acknowledgesUnrestrictedAccess: Bool) throws -> Self {
        guard acknowledgesUnrestrictedAccess else { throw WorkshopExecutionError.consentRequired }
        try validateTask(task)
        guard identity.packageDigest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else {
            throw WorkshopExecutionError.identityChanged
        }
        guard programURL.isFileURL else { throw WorkshopExecutionError.invalidProgram }
        let url = programURL.resolvingSymlinksInPath().standardizedFileURL
        let scoped = programURL.startAccessingSecurityScopedResource()
        defer { if scoped { programURL.stopAccessingSecurityScopedResource() } }
        let fingerprint = try fingerprint(url)
        var binding = Self(identity: identity, taskID: task.id, trustLevel: unrestrictedTrustLevel, programPath: url.path,
                     programSHA256: fingerprint.digest, programSize: fingerprint.size, programModifiedAt: fingerprint.modified,
                     programFileNumber: fingerprint.number, taskSHA256: try taskDigest(task), createdAt: .now)
        binding.programBookmark = try programURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        return binding
    }

    func validateIdentityAndTask(_ task: WorkshopLocalExecutionTask, identity: WorkshopInvocationIdentity) throws {
        guard trustLevel == Self.unrestrictedTrustLevel else { throw WorkshopExecutionError.consentRequired }
        guard self.identity == identity else { throw WorkshopExecutionError.identityChanged }
        try Self.validateTask(task)
        guard taskID == task.id, taskSHA256 == (try Self.taskDigest(task)) else { throw WorkshopExecutionError.taskChanged }
    }

    static func validateTask(_ task: WorkshopLocalExecutionTask) throws {
        guard WorkshopSurfaceNode.validID(task.id), task.arguments.count <= 32,
              task.arguments.allSatisfy({ $0.utf8.count <= 1024 && !$0.contains("\0") }),
              (task.stdin?.utf8.count ?? 0) <= 65536, !(task.stdin?.contains("\0") ?? false),
              (1...60).contains(task.timeoutSeconds), (1024...1048576).contains(task.maxOutputBytes) else {
            throw WorkshopExecutionError.invalidTask
        }
    }

    static func taskDigest(_ task: WorkshopLocalExecutionTask) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return SHA256.hash(data: try encoder.encode(task)).map { String(format: "%02x", $0) }.joined()
    }

    fileprivate func resolvedProgramURL() throws -> URL {
        guard let programBookmark else { return URL(fileURLWithPath: programPath) }
        var stale = false
        let url = try URL(resolvingBookmarkData: programBookmark, options: [.withSecurityScope, .withoutUI],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, url.resolvingSymlinksInPath().standardizedFileURL.path == programPath else { throw WorkshopExecutionError.programChanged }
        return url
    }

    fileprivate struct Fingerprint { let digest: String; let size: UInt64; let modified: Date; let number: UInt64 }
    fileprivate static func fingerprint(_ url: URL, cancelled: () -> Bool = { false }) throws -> Fingerprint {
        func attributes() throws -> (size: UInt64, modified: Date, number: UInt64) {
            let values = try FileManager.default.attributesOfItem(atPath: url.path)
            guard values[.type] as? FileAttributeType == .typeRegular,
                  let size = (values[.size] as? NSNumber)?.uint64Value,
                  let modified = values[.modificationDate] as? Date,
                  let number = (values[.systemFileNumber] as? NSNumber)?.uint64Value,
                  let mode = (values[.posixPermissions] as? NSNumber)?.uint16Value,
                  mode & 0o6000 == 0, FileManager.default.isExecutableFile(atPath: url.path) else {
                throw WorkshopExecutionError.invalidProgram
            }
            return (size, modified, number)
        }
        let before = try attributes()
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var readBytes: UInt64 = 0
        while let data = try handle.read(upToCount: 1048576), !data.isEmpty {
            if cancelled() { throw CancellationError() }
            guard readBytes <= before.size, UInt64(data.count) <= before.size - readBytes else { throw WorkshopExecutionError.programChanged }
            readBytes += UInt64(data.count)
            hasher.update(data: data)
        }
        let after = try attributes()
        guard readBytes == before.size, before.size == after.size, before.modified == after.modified, before.number == after.number else {
            throw WorkshopExecutionError.programChanged
        }
        return .init(digest: hasher.finalize().map { String(format: "%02x", $0) }.joined(),
                     size: before.size, modified: before.modified, number: before.number)
    }
}

struct WorkshopExecutionOutcome: Codable, Equatable, Sendable {
    let requestID: String
    let taskID: String
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

/// Both byte streams share one bounded buffer budget. JSON encoding is checked
/// as well, because control characters can expand when returned to a widget.
struct WorkshopExecutionCapture {
    let limit: Int
    private(set) var stdout = Data()
    private(set) var stderr = Data()
    mutating func append(_ data: Data, isError: Bool) -> Bool {
        let remaining = max(0, limit - stdout.count - stderr.count)
        if isError { stderr.append(data.prefix(remaining)) } else { stdout.append(data.prefix(remaining)) }
        return data.count <= remaining
    }
    func encoded(requestID: String, taskID: String, exitCode: Int32) throws -> Data {
        let result = WorkshopExecutionOutcome(requestID: requestID, taskID: taskID, exitCode: exitCode,
            stdout: String(decoding: stdout, as: UTF8.self), stderr: String(decoding: stderr, as: UTF8.self))
        let data = try JSONEncoder().encode(result)
        guard data.count <= limit else { throw WorkshopExecutionError.outputTooLarge }
        return data
    }
}

final class WorkshopExecutionControl: @unchecked Sendable {
    enum Stop { case cancelled, timedOut, outputTooLarge }
    private let lock = NSLock()
    private var pid: pid_t?
    private var reason: Stop?
    private var stoppedAt: UInt64?
    private let sendSignal: @Sendable (pid_t, Int32) -> Void

    init(sendSignal: @escaping @Sendable (pid_t, Int32) -> Void = { target, signal in _ = Darwin.kill(target, signal) }) {
        self.sendSignal = sendSignal
    }

    var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return reason != nil }
    func throwIfStopped() throws {
        lock.lock(); let reason = reason; lock.unlock()
        switch reason {
        case .cancelled: throw CancellationError()
        case .timedOut: throw WorkshopExecutionError.timedOut
        case .outputTooLarge: throw WorkshopExecutionError.outputTooLarge
        case nil: break
        }
    }
    func launch(_ spawn: () throws -> pid_t) throws -> pid_t {
        lock.lock(); defer { lock.unlock() }
        guard reason == nil else { throw CancellationError() }
        let launched = try spawn()
        pid = launched
        return launched
    }
    func stop(_ reason: Stop) {
        lock.lock(); defer { lock.unlock() }
        guard self.reason == nil else { return }
        self.reason = reason
        stoppedAt = DispatchTime.now().uptimeNanoseconds
        if let pid { sendSignal(-pid, SIGTERM) }
    }
    func escalateIfNeeded() {
        lock.lock(); defer { lock.unlock() }
        if let pid, let stoppedAt, DispatchTime.now().uptimeNanoseconds - stoppedAt >= 200_000_000 {
            sendSignal(-pid, SIGKILL)
        }
    }
    /// Host termination cannot wait for a worker/timer to escalate cancellation.
    /// Always send KILL, even if ordinary cancellation already recorded a reason.
    func shutdownForHostExit() {
        lock.lock(); defer { lock.unlock() }
        if reason == nil { reason = .cancelled }
        stoppedAt = DispatchTime.now().uptimeNanoseconds
        if let pid { sendSignal(-pid, SIGKILL) }
    }
    /// Stop remaining foreground descendants before reaping the leader, keeping
    /// its PID reserved until no delayed signal can accidentally address a new group.
    func finishGroup() {
        lock.lock(); defer { lock.unlock() }
        if let pid { sendSignal(-pid, SIGKILL) }
        pid = nil
    }
}

/// Registration precedes every asynchronous launch. Closing admission and marking
/// all registered controls synchronously prevents a queued launch after host exit.
final class WorkshopExecutionHostRegistry: @unchecked Sendable {
    static let shared = WorkshopExecutionHostRegistry()
    private let lock = NSLock()
    private var closed = false
    private var controls: [UUID: WorkshopExecutionControl] = [:]

    func register(_ control: WorkshopExecutionControl) throws -> UUID {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw CancellationError() }
        let token = UUID()
        controls[token] = control
        return token
    }
    func unregister(_ token: UUID) {
        lock.lock(); defer { lock.unlock() }
        controls[token] = nil
    }
    func shutdownForHostExit() {
        lock.lock()
        closed = true
        let registered = Array(controls.values)
        lock.unlock()
        // A launch holds its control mutex across spawn and PID registration;
        // this call either prevents that launch or immediately kills its group.
        for control in registered { control.shutdownForHostExit() }
    }
}

private final class WorkshopExecutionPipes {
    private var owned: Set<Int32> = []
    private(set) var input: [Int32] = []
    private(set) var output: [Int32] = []
    private(set) var errors: [Int32] = []
    init() throws {
        do {
            input = try pair(); output = try pair(); errors = try pair()
            for fd in [input[1], output[0], errors[0]] {
                let flags = fcntl(fd, F_GETFL)
                guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { throw WorkshopExecutionError.failed("pipe-nonblocking") }
            }
            guard fcntl(input[1], F_SETNOSIGPIPE, 1) == 0 else { throw WorkshopExecutionError.failed("pipe-sigpipe") }
        } catch { closeAll(); throw error }
    }
    deinit { closeAll() }
    private func pair() throws -> [Int32] {
        var pair: [Int32] = [0, 0]
        guard Darwin.pipe(&pair) == 0 else { throw WorkshopExecutionError.failed("pipe-create") }
        owned.formUnion(pair)
        for index in pair.indices {
            if pair[index] <= STDERR_FILENO {
                let copied = fcntl(pair[index], F_DUPFD_CLOEXEC, STDERR_FILENO + 1)
                guard copied >= 0 else { throw WorkshopExecutionError.failed("pipe-descriptor") }
                close(pair[index])
                pair[index] = copied
                owned.insert(copied)
            }
            let fd = pair[index]
            guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 else { throw WorkshopExecutionError.failed("pipe-close-on-exec") }
        }
        return pair
    }
    func close(_ fd: Int32) { if owned.remove(fd) != nil { _ = Darwin.close(fd) } }
    func isOpen(_ fd: Int32) -> Bool { owned.contains(fd) }
    func closeAll() { for fd in owned { _ = Darwin.close(fd) }; owned.removeAll() }
}

/// Advanced, explicitly unrestricted local tasks. cwd and a process group are
/// lifecycle controls, not filesystem/network isolation. Children that deliberately
/// start a different session are outside the process-group cleanup guarantee.
actor WorkshopExecutionService {
    static let shared = WorkshopExecutionService()
    private var active: [UUID: UUID] = [:]

    /// One-way, synchronous shutdown for process termination. It must run before
    /// the host exits; no Dispatch task is needed to send the final group signal.
    nonisolated static func shutdownForHostExit() {
        WorkshopExecutionHostRegistry.shared.shutdownForHostExit()
    }

    func execute(task: WorkshopLocalExecutionTask, binding: WorkshopExecutionBinding,
                 identity: WorkshopInvocationIdentity, requestID: String) async throws -> Data {
        try binding.validateIdentityAndTask(task, identity: identity)
        guard WorkshopSurfaceNode.validID(requestID) else { throw WorkshopExecutionError.invalidTask }
        guard active[identity.instanceID] == nil, active.count < 2 else { throw WorkshopExecutionError.busy }
        let token = UUID()
        active[identity.instanceID] = token
        defer { if active[identity.instanceID] == token { active[identity.instanceID] = nil } }
        let control = WorkshopExecutionControl()
        let registration = try WorkshopExecutionHostRegistry.shared.register(control)
        defer { WorkshopExecutionHostRegistry.shared.unregister(registration) }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let result = try await Task.detached(priority: .utility) {
                try Self.run(task: task, binding: binding, requestID: requestID, control: control)
            }.value
            try Task.checkCancellation()
            return result
        } onCancel: { control.stop(.cancelled) }
    }

    private nonisolated static func run(task: WorkshopLocalExecutionTask, binding: WorkshopExecutionBinding,
                                        requestID: String, control: WorkshopExecutionControl) throws -> Data {
        try control.throwIfStopped()
        let authorizedProgram = try binding.resolvedProgramURL()
        let scoped = authorizedProgram.startAccessingSecurityScopedResource()
        defer { if scoped { authorizedProgram.stopAccessingSecurityScopedResource() } }
        let program = authorizedProgram.resolvingSymlinksInPath().standardizedFileURL
        let actual = try WorkshopExecutionBinding.fingerprint(program, cancelled: { control.isStopped })
        guard actual.digest == binding.programSHA256, actual.size == binding.programSize,
              actual.modified == binding.programModifiedAt, actual.number == binding.programFileNumber else {
            throw WorkshopExecutionError.programChanged
        }
        let workingDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("cliperx-local-task-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: workingDirectory) }
        let pipes = try WorkshopExecutionPipes()
        let pid = try control.launch { try spawn(program: program.path, task: task, cwd: workingDirectory.path, pipes: pipes) }
        var reaped = false
        defer {
            control.finishGroup()
            if !reaped { var status: Int32 = 0; while waitpid(pid, &status, 0) < 0 && errno == EINTR {} }
        }
        pipes.close(pipes.input[0]); pipes.close(pipes.output[1]); pipes.close(pipes.errors[1])
        let stdin = Data((task.stdin ?? "").utf8)
        var inputOffset = 0
        if stdin.isEmpty { pipes.close(pipes.input[1]) }
        var capture = WorkshopExecutionCapture(limit: task.maxOutputBytes)
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(task.timeoutSeconds) * 1_000_000_000
        while true {
            if DispatchTime.now().uptimeNanoseconds >= deadline { control.stop(.timedOut) }
            control.escalateIfNeeded()
            var info = siginfo_t()
            let waited = waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT)
            if waited < 0, errno != EINTR { throw WorkshopExecutionError.failed("wait-status") }
            if waited == 0, info.si_pid == pid {
                control.finishGroup()
                for (fd, isError) in [(pipes.output[0], false), (pipes.errors[0], true)] where pipes.isOpen(fd) {
                    _ = try drain(fd, isError: isError, capture: &capture, control: control)
                }
                var status: Int32 = 0
                while waitpid(pid, &status, 0) < 0 { if errno != EINTR { throw WorkshopExecutionError.failed("wait-reap") } }
                reaped = true
                try control.throwIfStopped()
                let signal = status & 0x7f
                let exitCode = signal == 0 ? (status >> 8) & 0xff : 128 + signal
                return try capture.encoded(requestID: requestID, taskID: task.id, exitCode: exitCode)
            }
            var events = [pollfd(fd: pipes.isOpen(pipes.output[0]) ? pipes.output[0] : -1, events: Int16(POLLIN | POLLHUP), revents: 0),
                          pollfd(fd: pipes.isOpen(pipes.errors[0]) ? pipes.errors[0] : -1, events: Int16(POLLIN | POLLHUP), revents: 0)]
            if inputOffset < stdin.count { events.append(pollfd(fd: pipes.input[1], events: Int16(POLLOUT | POLLHUP), revents: 0)) }
            let ready = events.withUnsafeMutableBufferPointer { Darwin.poll($0.baseAddress, nfds_t($0.count), 50) }
            if ready < 0 { if errno == EINTR { continue }; throw WorkshopExecutionError.failed("poll") }
            for event in events where event.revents != 0 {
                if event.fd == pipes.input[1] {
                    if event.revents & Int16(POLLHUP | POLLERR) != 0 { inputOffset = stdin.count; pipes.close(event.fd); continue }
                    let written = stdin.withUnsafeBytes { bytes in
                        Darwin.write(event.fd, bytes.baseAddress!.advanced(by: inputOffset), min(4096, stdin.count - inputOffset))
                    }
                    if written > 0 { inputOffset += written }
                    else if written < 0, errno != EAGAIN, errno != EINTR { inputOffset = stdin.count }
                    if inputOffset == stdin.count { pipes.close(event.fd) }
                } else {
                    if try drain(event.fd, isError: event.fd == pipes.errors[0], capture: &capture, control: control) { pipes.close(event.fd) }
                }
            }
        }
    }

    private nonisolated static func drain(_ fd: Int32, isError: Bool, capture: inout WorkshopExecutionCapture,
                                          control: WorkshopExecutionControl) throws -> Bool {
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count == 0 { return true }
            if count < 0 && errno == EAGAIN { return false }
            if count < 0 { if errno == EINTR { continue }; throw WorkshopExecutionError.failed("output-read") }
            if !capture.append(Data(buffer.prefix(count)), isError: isError) { control.stop(.outputTooLarge); return false }
            if control.isStopped { return false }
        }
    }

    private nonisolated static func spawn(program: String, task: WorkshopLocalExecutionTask, cwd: String,
                                          pipes: WorkshopExecutionPipes) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw WorkshopExecutionError.failed("spawn-actions") }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attributes) == 0 else { throw WorkshopExecutionError.failed("spawn-attributes") }
        defer { posix_spawnattr_destroy(&attributes) }
        let flags = Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_RESETIDS)
        guard posix_spawnattr_setflags(&attributes, flags) == 0,
              posix_spawnattr_setpgroup(&attributes, 0) == 0 else { throw WorkshopExecutionError.failed("spawn-boundary") }
        let cwdCode: Int32
        if #available(macOS 26.0, *) { cwdCode = posix_spawn_file_actions_addchdir(&actions, cwd) }
        else { cwdCode = posix_spawn_file_actions_addchdir_np(&actions, cwd) }
        guard cwdCode == 0 else { throw WorkshopExecutionError.failed("spawn-cwd") }
        for (source, target) in [(pipes.input[0], STDIN_FILENO), (pipes.output[1], STDOUT_FILENO), (pipes.errors[1], STDERR_FILENO)] {
            guard posix_spawn_file_actions_adddup2(&actions, source, target) == 0 else { throw WorkshopExecutionError.failed("spawn-stdio") }
        }
        for fd in pipes.input + pipes.output + pipes.errors where fd > STDERR_FILENO {
            guard posix_spawn_file_actions_addclose(&actions, fd) == 0 else { throw WorkshopExecutionError.failed("spawn-close") }
        }
        let arguments = ([program] + task.arguments).map { value in value.withCString { strdup($0) } }
        let environmentValues = ["PATH=/usr/bin:/bin:/usr/sbin:/sbin", "LANG=en_US.UTF-8", "LC_ALL=en_US.UTF-8"]
        let environment = environmentValues.map { value in value.withCString { strdup($0) } }
        defer { for item in arguments + environment { free(item) } }
        guard arguments.allSatisfy({ $0 != nil }), environment.allSatisfy({ $0 != nil }) else { throw WorkshopExecutionError.failed("spawn-memory") }
        var argv = arguments + [nil], envp = environment + [nil]
        var pid: pid_t = 0
        let code = program.withCString { path in posix_spawn(&pid, path, &actions, &attributes, &argv, &envp) }
        guard code == 0 else { throw WorkshopExecutionError.failed("spawn-\(code)") }
        return pid
    }
}
