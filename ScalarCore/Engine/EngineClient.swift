import Darwin
import Foundation
import os

public actor EngineClient {
    private let explicitExecutableURL: URL?
    private var timeoutSeconds: Double
    private var idleSleepMinutes: Int

    private var process: Process?
    private let activePid = OSAllocatedUnfairLock<pid_t>(initialState: 0)
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var stderrHandle: FileHandle?
    private let stderrTail = OSAllocatedUnfairLock<Data>(initialState: Data())
    private var lineBuffer = Data()
    /// Incremented for every spawned worker so late output/termination events from a worker that
    /// was already replaced are ignored instead of corrupting the new worker's stream.
    private var workerGeneration: UInt64 = 0
    private var stdoutReaderTask: Task<Void, Never>?
    private var stdoutContinuation: AsyncStream<Data>.Continuation?

    private var nextRequestId: Int = 1
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private var timeoutTasks: [Int: Task<Void, Never>] = [:]
    private var activeEvalRequestId: Int?
    private var idleTask: Task<Void, Never>?

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        executableURL: URL? = nil,
        timeoutSeconds: Double = 3.0,
        idleSleepMinutes: Int = 5
    ) {
        self.explicitExecutableURL = executableURL
        self.timeoutSeconds = max(0.5, timeoutSeconds)
        self.idleSleepMinutes = max(1, idleSleepMinutes)
    }

    deinit {
        idleTask?.cancel()
        stdoutReaderTask?.cancel()
        stdoutContinuation?.finish()
        stdoutHandle?.readabilityHandler = nil
        stderrHandle?.readabilityHandler = nil
        for task in timeoutTasks.values {
            task.cancel()
        }
        terminateProcessSync()
    }

    /// Synchronously terminates any running worker subprocess (safe to call from `applicationWillTerminate`).
    public nonisolated func terminateSync() {
        terminateProcessSync()
    }

    private nonisolated func terminateProcessSync() {
        let pid = activePid.withLock { current -> pid_t in
            let p = current
            current = 0
            return p
        }
        guard pid > 0 else { return }
        _ = Darwin.kill(pid, SIGTERM)
        // Brief synchronous wait, then escalate to SIGKILL so no orphan survives app exit
        for _ in 0..<10 {
            if Darwin.kill(pid, 0) != 0 { return }
            usleep(10_000)
        }
        _ = Darwin.kill(pid, SIGKILL)
    }

    public var isRunning: Bool {
        process?.isRunning ?? false
    }

    public func updateConfiguration(timeoutSeconds: Double, idleSleepMinutes: Int) {
        self.timeoutSeconds = max(0.5, timeoutSeconds)
        self.idleSleepMinutes = max(1, idleSleepMinutes)
        if isRunning && pending.isEmpty {
            scheduleIdleSleep()
        }
    }

    // MARK: - Public RPC API

    public func eval(
        expr: String,
        vars: [String: String] = [:],
        funcs: [String: UserFunctionDef] = [:],
        angleMode: AngleMode = .rad,
        imagUnit: ImagUnit = .j,
        precision: Int = 10,
        autoNumericFallback: Bool = true,
        cancelInFlight: Bool = true
    ) async throws -> EvalResult {
        if cancelInFlight, let oldId = activeEvalRequestId, pending[oldId] != nil {
            // Supersede the in-flight eval: resolve its caller now and ask the engine to stop
            // working on it. The worker (and its warm caches) stays alive; the engine answers the
            // abandoned id with "cancelled", which is ignored because it is no longer pending.
            failRequest(id: oldId, error: EngineError.cancelled)
            sendCancel(for: oldId)
        }

        let reqId = allocateId()
        // Only supersedable evals are tracked, so a Quick Mode keystroke never cancels a
        // Workbench sheet evaluation sharing this worker.
        if cancelInFlight {
            activeEvalRequestId = reqId
        }
        defer {
            if activeEvalRequestId == reqId {
                activeEvalRequestId = nil
            }
        }

        let payload = EvalRequest(
            id: reqId,
            expr: expr,
            vars: vars,
            funcs: funcs,
            angleMode: angleMode.rawValue,
            imagUnit: imagUnit.rawValue,
            precision: precision,
            autoNumericFallback: autoNumericFallback
        )
        return try await sendRequest(id: reqId, payload: payload, as: EvalResult.self)
    }

    public func inspect(
        expr: String,
        vars: [String: String] = [:],
        funcs: [String: UserFunctionDef] = [:],
        angleMode: AngleMode = .rad,
        imagUnit: ImagUnit = .j
    ) async throws -> InspectResult {
        let reqId = allocateId()
        let payload = InspectRequest(
            id: reqId,
            expr: expr,
            vars: vars,
            funcs: funcs,
            angleMode: angleMode.rawValue,
            imagUnit: imagUnit.rawValue
        )
        return try await sendRequest(id: reqId, payload: payload, as: InspectResult.self)
    }

    public func plot2d(
        expr: String,
        variable: String = "x",
        vars: [String: String] = [:],
        funcs: [String: UserFunctionDef] = [:],
        xMin: Double = -10,
        xMax: Double = 10,
        samples: Int = 400,
        angleMode: AngleMode = .rad
    ) async throws -> Plot2DResult {
        let reqId = allocateId()
        let payload = Plot2DRequest(
            id: reqId,
            expr: expr,
            var: variable,
            vars: vars,
            funcs: funcs,
            xMin: xMin,
            xMax: xMax,
            samples: samples,
            angleMode: angleMode.rawValue
        )
        return try await sendRequest(id: reqId, payload: payload, as: Plot2DResult.self)
    }

    public func bode(
        expr: String,
        variable: String = "s",
        vars: [String: String] = [:],
        funcs: [String: UserFunctionDef] = [:],
        fMin: Double = 1,
        fMax: Double = 1e6,
        samples: Int = 300
    ) async throws -> BodeResult {
        let reqId = allocateId()
        let payload = BodeRequest(
            id: reqId,
            expr: expr,
            var: variable,
            vars: vars,
            funcs: funcs,
            fMin: fMin,
            fMax: fMax,
            samples: samples
        )
        return try await sendRequest(id: reqId, payload: payload, as: BodeResult.self)
    }

    public func poleZero(
        expr: String,
        variable: String = "s",
        vars: [String: String] = [:],
        funcs: [String: UserFunctionDef] = [:]
    ) async throws -> PoleZeroResult {
        let reqId = allocateId()
        let payload = PoleZeroRequest(
            id: reqId,
            expr: expr,
            var: variable,
            vars: vars,
            funcs: funcs
        )
        return try await sendRequest(id: reqId, payload: payload, as: PoleZeroResult.self)
    }

    public func terminate() {
        idleTask?.cancel()
        idleTask = nil
        killWorker(failRemainingWith: EngineError.cancelled)
    }

    // MARK: - Transport & Lifecycle

    private func allocateId() -> Int {
        let id = nextRequestId
        nextRequestId += 1
        return id
    }

    private func sendCancel(for id: Int) {
        guard let stdinHandle, process?.isRunning == true,
              var data = try? encoder.encode(CancelRequest(id: id)) else { return }
        data.append(0x0A)
        try? stdinHandle.write(contentsOf: data)
    }

    private func sendRequest<Req: Encodable, Res: Decodable>(
        id: Int,
        payload: Req,
        as responseType: Res.Type
    ) async throws -> Res {
        idleTask?.cancel()
        idleTask = nil

        // A caller whose task was already cancelled (e.g. a superseded plot) gets nothing sent.
        if Task.isCancelled {
            throw EngineError.cancelled
        }

        try ensureWorkerRunning()

        var jsonData = try encoder.encode(payload)
        jsonData.append(0x0A) // newline-delimited JSON

        let timeout = self.timeoutSeconds
        let responseData: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending[id] = continuation

                // Schedule tracked timeout guard so it is cancelled immediately when a reply arrives
                timeoutTasks[id] = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(timeout))
                    guard !Task.isCancelled else { return }
                    await self?.handleTimeout(for: id, timeoutSeconds: timeout)
                }

                guard let stdinHandle else {
                    failRequest(id: id, error: EngineError.processFailed("Engine stdin unavailable"))
                    killWorker(failRemainingWith: EngineError.processFailed("Broken pipe"))
                    return
                }
                do {
                    try stdinHandle.write(contentsOf: jsonData)
                } catch {
                    failRequest(id: id, error: EngineError.processFailed(error.localizedDescription))
                    killWorker(failRemainingWith: EngineError.processFailed("Broken pipe"))
                }
            }
        } onCancel: {
            // The awaiting task was cancelled (superseded inspector/plot/sheet pass): stop the
            // engine's work on this request too instead of letting it finish unseen.
            Task { await self.cancelPending(id: id) }
        }

        do {
            return try decoder.decode(responseType, from: responseData)
        } catch {
            let rawStr = String(data: responseData, encoding: .utf8) ?? "<binary>"
            throw EngineError.invalidResponse("\(error.localizedDescription) — raw: \(rawStr)")
        }
    }

    private func cancelPending(id: Int) {
        guard pending[id] != nil else { return }
        failRequest(id: id, error: EngineError.cancelled)
        sendCancel(for: id)
        if activeEvalRequestId == id {
            activeEvalRequestId = nil
        }
        if pending.isEmpty {
            scheduleIdleSleep()
        }
    }

    private func handleTimeout(for id: Int, timeoutSeconds: Double) {
        timeoutTasks.removeValue(forKey: id)
        guard pending[id] != nil else { return }
        failRequest(id: id, error: EngineError.timeout(timeoutSeconds))
        // Kill hung worker so next request respawns fresh
        killWorker(failRemainingWith: EngineError.timeout(timeoutSeconds))
    }

    private func failRequest(id: Int, error: Error) {
        timeoutTasks.removeValue(forKey: id)?.cancel()
        if let cont = pending.removeValue(forKey: id) {
            cont.resume(throwing: error)
        }
    }

    private func ensureWorkerRunning() throws {
        if let proc = process, proc.isRunning {
            return
        }

        let execURL = try resolveExecutableURL()
        let proc = Process()
        proc.executableURL = execURL

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        // Prevent SIGPIPE from killing the host app if the worker exits mid-write
        _ = fcntl(inPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        workerGeneration &+= 1
        let generation = workerGeneration

        // Drain stderr into a bounded 4 KB ring buffer so the child can never deadlock on a full pipe
        stderrTail.withLock { $0.removeAll(keepingCapacity: false) }
        let errHandle = errPipe.fileHandleForReading
        let tailLock = self.stderrTail
        errHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                tailLock.withLock { buf in
                    buf.append(chunk)
                    if buf.count > 4096 {
                        buf.removeFirst(buf.count - 4096)
                    }
                }
            }
        }

        // Deliver stdout chunks through one AsyncStream consumed by a single task, so chunks reach
        // the actor in the order they were read. (One `Task {}` per chunk gives no ordering
        // guarantee, which could interleave the pieces of a large response.)
        let (chunks, chunkContinuation) = AsyncStream<Data>.makeStream()
        let outHandle = outPipe.fileHandleForReading
        outHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                chunkContinuation.finish()
            } else {
                chunkContinuation.yield(chunk)
            }
        }

        proc.terminationHandler = { [weak self] terminatedProc in
            let status = terminatedProc.terminationStatus
            Task { await self?.handleTermination(status: status, generation: generation) }
        }

        do {
            try proc.run()
        } catch {
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil
            chunkContinuation.finish()
            throw EngineError.processFailed(error.localizedDescription)
        }

        self.process = proc
        self.activePid.withLock { $0 = proc.processIdentifier }
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutHandle = outHandle
        self.stderrHandle = errHandle
        self.lineBuffer.removeAll(keepingCapacity: true)
        self.stdoutContinuation = chunkContinuation
        self.stdoutReaderTask = Task { [weak self] in
            for await chunk in chunks {
                await self?.handleStdoutChunk(chunk, generation: generation)
            }
            await self?.handleEOF(generation: generation)
        }
    }

    private func handleStdoutChunk(_ chunk: Data, generation: UInt64) {
        guard generation == workerGeneration else { return }
        lineBuffer.append(chunk)
        while let newlineIdx = lineBuffer.firstIndex(of: 0x0A) {
            let lineData = Data(lineBuffer[..<newlineIdx])
            lineBuffer.removeSubrange(...newlineIdx)
            guard !lineData.isEmpty else { continue }
            dispatchResponseLine(lineData)
        }
    }

    private func dispatchResponseLine(_ lineData: Data) {
        struct IdEnvelope: Decodable {
            let id: Int
        }
        // The engine always starts a response with {"id":<int>, so the id is read straight from
        // the bytes; the full JSON is decoded once, later, by the awaiting caller.
        guard let responseId = Self.leadingResponseId(lineData)
                ?? (try? decoder.decode(IdEnvelope.self, from: lineData))?.id else {
            return
        }
        timeoutTasks.removeValue(forKey: responseId)?.cancel()
        if let cont = pending.removeValue(forKey: responseId) {
            cont.resume(returning: lineData)
        }
        if pending.isEmpty {
            scheduleIdleSleep()
        }
    }

    /// Parses `{"id":<integer>` at the start of a response line. Returns nil for any other shape
    /// (whitespace, string ids, ...), in which case the caller falls back to JSON decoding.
    static func leadingResponseId(_ line: Data) -> Int? {
        let prefix: [UInt8] = Array(#"{"id":"#.utf8)
        guard line.count > prefix.count else { return nil }
        return line.withUnsafeBytes { raw -> Int? in
            let bytes = raw.bindMemory(to: UInt8.self)
            for k in 0..<prefix.count where bytes[k] != prefix[k] {
                return nil
            }
            var i = prefix.count
            var negative = false
            if bytes[i] == UInt8(ascii: "-") {
                negative = true
                i += 1
            }
            var value = 0
            var digits = 0
            while i < bytes.count, bytes[i] >= UInt8(ascii: "0"), bytes[i] <= UInt8(ascii: "9") {
                value = value * 10 + Int(bytes[i] - UInt8(ascii: "0"))
                digits += 1
                i += 1
                if digits > 18 { return nil }
            }
            guard digits > 0, i < bytes.count,
                  bytes[i] == UInt8(ascii: ",") || bytes[i] == UInt8(ascii: "}") else {
                return nil
            }
            return negative ? -value : value
        }
    }

    private func stderrSummarySuffix() -> String {
        let data = stderrTail.withLock { $0 }
        guard !data.isEmpty,
              let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return ""
        }
        let tail = String(text.suffix(300))
        return " (\(tail))"
    }

    private func handleEOF(generation: UInt64) {
        guard generation == workerGeneration, process != nil else { return }
        killWorker(failRemainingWith: EngineError.processFailed("Engine closed stdout unexpectedly\(stderrSummarySuffix())"))
    }

    private func handleTermination(status: Int32, generation: UInt64) {
        guard generation == workerGeneration else { return }
        if process?.isRunning == false {
            killWorker(failRemainingWith: EngineError.processFailed("Engine exited with status \(status)\(stderrSummarySuffix())"))
        }
    }

    private func killWorker(failRemainingWith error: Error) {
        // Retire this worker's event streams first: anything it still emits is ignored.
        workerGeneration &+= 1
        stdoutContinuation?.finish()
        stdoutContinuation = nil
        stdoutReaderTask?.cancel()
        stdoutReaderTask = nil
        stdoutHandle?.readabilityHandler = nil
        stderrHandle?.readabilityHandler = nil
        try? stdinHandle?.close()
        try? stdoutHandle?.close()
        try? stderrHandle?.close()

        let pidToKill = activePid.withLock { current -> pid_t in
            let p = current
            current = 0
            return p
        }
        if let proc = process {
            if proc.isRunning {
                proc.terminate()
                let pid = proc.processIdentifier
                Task.detached(priority: .utility) {
                    try? await Task.sleep(for: .milliseconds(250))
                    if Darwin.kill(pid, 0) == 0 {
                        _ = Darwin.kill(pid, SIGKILL)
                    }
                }
            }
        } else if pidToKill > 0 {
            _ = Darwin.kill(pidToKill, SIGTERM)
        }
        process = nil
        stdinHandle = nil
        stdoutHandle = nil
        stderrHandle = nil
        lineBuffer.removeAll(keepingCapacity: false)

        for task in timeoutTasks.values {
            task.cancel()
        }
        timeoutTasks.removeAll()

        let remaining = pending
        pending.removeAll()
        for (_, cont) in remaining {
            cont.resume(throwing: error)
        }
    }

    private func scheduleIdleSleep() {
        idleTask?.cancel()
        let sleepSeconds = Double(idleSleepMinutes) * 60.0
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(sleepSeconds))
            guard !Task.isCancelled else { return }
            await self?.sleepIfIdle()
        }
    }

    private func sleepIfIdle() {
        guard pending.isEmpty else { return }
        killWorker(failRemainingWith: EngineError.cancelled)
    }

    private func resolveExecutableURL() throws -> URL {
        if let explicit = explicitExecutableURL {
            if FileManager.default.isExecutableFile(atPath: explicit.path) {
                return explicit
            }
            throw EngineError.binaryNotFound(searchedPaths: [explicit.path])
        }

        var candidates: [URL] = []

        // 1. App bundle resource (production Scalar.app/Contents/Resources/scalar-engine)
        if let bundled = Bundle.main.url(forResource: "scalar-engine", withExtension: nil) {
            candidates.append(bundled)
        }
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("scalar-engine"))
        }

        // 2. Current working directory & parent directories (dev / swift test)
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("Engine/scalar-engine"))
        candidates.append(cwd.deletingLastPathComponent().appendingPathComponent("Engine/scalar-engine"))

        #if DEBUG
        // 3. Relative to source file location (useful during Xcode / SPM test runs)
        let sourceFile = URL(fileURLWithPath: #filePath)
        let repoRoot = sourceFile
            .deletingLastPathComponent() // Engine/
            .deletingLastPathComponent() // ScalarCore/
            .deletingLastPathComponent() // Repo root
        candidates.append(repoRoot.appendingPathComponent("Engine/scalar-engine"))
        #endif

        for url in candidates {
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }

        throw EngineError.binaryNotFound(searchedPaths: candidates.map(\.path))
    }
}
