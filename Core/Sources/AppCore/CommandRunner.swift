import Foundation

enum CommandRunner {
    static func run(
        executable: URL, arguments: [String], environment: [String: String],
        timeout: Duration?, progress: CommandProgress?
    ) async throws -> String {
        let output = try Capture()
        let errors = try Capture()
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output.writer
        process.standardError = errors.writer

        let (stream, completion) = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in completion.finish() }
        try Task.checkCancellation()
        try process.run()

        // Always wait for the child to exit, even when the caller was cancelled.
        let exit = Task { for await _ in stream {} }
        let timer = timeout.map { duration in
            Task {
                do { try await Task.sleep(for: duration) } catch { return false }
                guard process.isRunning else { return false }
                process.terminate()
                return true
            }
        }
        let monitor = progress.map { report in
            Task {
                var last = ""
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                    let text = (try? errors.tail(1024)) ?? ""
                    let line = text.isEmpty ? (try? output.tail(1024)) ?? "" : text
                    if let current = line.split(whereSeparator: \.isNewline).last, current != last {
                        last = String(current)
                        report(last)
                    }
                }
            }
        }
        await withTaskCancellationHandler {
            await exit.value
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        timer?.cancel()
        monitor?.cancel()
        await monitor?.value
        try Task.checkCancellation()
        if await timer?.value == true {
            throw TartError("Tart didn’t respond in time. Try again.")
        }
        if process.terminationStatus != 0 {
            let diagnostic = try errors.tail(8192)
            let message = diagnostic.isEmpty ? try output.tail(8192) : diagnostic
            throw TartError(message.isEmpty ? "Tart exited with status \(process.terminationStatus)." : message)
        }
        switch arguments.first {
        case "list": return try output.response(limit: 16_777_216)
        case "--version", "ip", "exec": return try output.response(limit: 8192)
        default: return try output.tail(8192)
        }
    }

    /// Separate reader/writer offsets let the UI sample progress without
    /// blocking Tart on a full pipe. Unlink immediately so a running VM can
    /// outlive the window without leaving log files or depending on the app.
    private struct Capture: Sendable {
        let reader: FileHandle
        let writer: FileHandle

        init() throws {
            let url = URL.temporaryDirectory.appending(path: "tartytime-\(UUID().uuidString)")
            let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            writer = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? FileManager.default.removeItem(at: url) }
            reader = try FileHandle(forReadingFrom: url)
        }

        // Protocol responses must be complete. Lossy UTF-8 conversion can
        // silently change the name of the VM a command would act on.
        func response(limit: Int) throws -> String {
            let data = try reader.read(upToCount: limit + 1) ?? Data()
            guard data.count <= limit, let text = String(data: data, encoding: .utf8) else {
                throw TartError("Tart returned an oversized or invalid response. Check the selected version in Settings → Tart.")
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func tail(_ limit: Int) throws -> String {
            let end = try reader.seekToEnd()
            try reader.seek(toOffset: end - min(end, UInt64(limit)))
            let data = try reader.read(upToCount: limit) ?? Data()
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
