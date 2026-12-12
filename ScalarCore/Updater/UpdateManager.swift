import CryptoKit
import Foundation
import Observation

// MARK: - Public Data Types

public struct ReleaseInfo: Codable, Equatable, Sendable {
    public let version: String
    public let title: String
    public let releaseNotes: String
    public let downloadURL: URL
    public let sha256: String?
    public let publishedAt: String?

    public init(
        version: String,
        title: String,
        releaseNotes: String,
        downloadURL: URL,
        sha256: String? = nil,
        publishedAt: String? = nil
    ) {
        self.version = version
        self.title = title
        self.releaseNotes = releaseNotes
        self.downloadURL = downloadURL
        self.sha256 = sha256
        self.publishedAt = publishedAt
    }
}

public enum UpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case available(ReleaseInfo)
    case downloading(progress: Double)
    case readyToInstall(ReleaseInfo, localURL: URL)
    case error(String)
}

public enum UpdateError: LocalizedError, Equatable, Sendable {
    case invalidFeedURL(String)
    case httpError(Int)
    case invalidFeedPayload(String)
    case noCompatibleAsset
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)
    case invalidAppBundle(String)
    case notRunningFromAppBundle
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFeedURL(let raw):
            return "Invalid update feed URL: \(raw.isEmpty ? "(empty)" : raw)"
        case .httpError(let statusCode):
            return "Update server responded with HTTP \(statusCode)."
        case .invalidFeedPayload(let detail):
            return "Could not parse update metadata: \(detail)"
        case .noCompatibleAsset:
            return "No compatible macOS .zip release asset found."
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 verification failed (expected \(expected.prefix(12))…, got \(actual.prefix(12))…)."
        case .extractionFailed(let detail):
            return "Failed to extract update archive: \(detail)"
        case .invalidAppBundle(let detail):
            return "Downloaded update bundle is invalid: \(detail)"
        case .notRunningFromAppBundle:
            return "Automatic installation requires running from a packaged Scalar.app bundle."
        case .launchFailed(let detail):
            return "Failed to launch update installer: \(detail)"
        }
    }
}

// MARK: - SemVer Helper

public struct SemVer: Comparable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public init(major: Int, minor: Int = 0, patch: Int = 0, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(_ raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }

        // Strip build metadata (+...) per SemVer 2.0.0 precedence rules
        if let plusIdx = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIdx])
        }

        let corePart: String
        let prereleaseParts: [String]

        if let dashIdx = trimmed.firstIndex(of: "-") {
            corePart = String(trimmed[..<dashIdx])
            let preStr = String(trimmed[trimmed.index(after: dashIdx)...])
            guard !preStr.isEmpty else { return nil }
            let split = preStr.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !split.contains(where: { $0.isEmpty }) else { return nil }
            prereleaseParts = split
        } else {
            corePart = trimmed
            prereleaseParts = []
        }

        let numericStrings = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(numericStrings.count) else { return nil }

        var nums: [Int] = []
        for piece in numericStrings {
            guard !piece.isEmpty, piece.allSatisfy(\.isNumber), let val = Int(piece) else {
                return nil
            }
            nums.append(val)
        }

        self.major = nums[0]
        self.minor = nums.count > 1 ? nums[1] : 0
        self.patch = nums.count > 2 ? nums[2] : 0
        self.prerelease = prereleaseParts
    }

    public var description: String {
        let base = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty {
            return base
        }
        return "\(base)-\(prerelease.joined(separator: "."))"
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        // No prerelease has higher precedence than a prerelease
        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }

        let count = max(lhs.prerelease.count, rhs.prerelease.count)
        for i in 0..<count {
            if i >= lhs.prerelease.count { return true }
            if i >= rhs.prerelease.count { return false }

            let a = lhs.prerelease[i]
            let b = rhs.prerelease[i]
            if a == b { continue }

            let aNum = Int(a)
            let bNum = Int(b)
            switch (aNum, bNum) {
            case let (an?, bn?):
                return an < bn
            case (_?, nil):
                // Numeric identifiers always have lower precedence than non-numeric
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return a < b
            }
        }
        return false
    }

    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let c = SemVer(candidate), let cur = SemVer(current) else {
            return false
        }
        return c > cur
    }
}

// MARK: - Feed Parsing Models

private struct AppcastPayload: Decodable {
    let version: String
    let title: String?
    let releaseNotes: String?
    let downloadURL: String
    let sha256: String?
    let publishedAt: String?
}

private struct GitHubReleasePayload: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let name: String?
    let body: String?
    let publishedAt: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case publishedAt = "published_at"
        case assets
    }
}

// MARK: - UpdateManager

@Observable
@MainActor
public final class UpdateManager {
    public static let shared = UpdateManager()

    public private(set) var state: UpdateState = .idle
    public private(set) var lastCheckedAt: Date?
    public var currentVersion: String

    private let settings: ScalarSettings
    private let bundle: Bundle
    private let session: URLSession
    private let targetAppURLProvider: () -> URL
    private let terminateHandler: @MainActor () -> Void
    private var automaticCheckTask: Task<Void, Never>?

    public var feedURLString: String {
        get {
            let configured = settings.updateFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !configured.isEmpty {
                return configured
            }
            if let plistURL = bundle.infoDictionary?["ScalarUpdateFeedURL"] as? String {
                let trimmed = plistURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
            return ScalarSettings.defaultUpdateFeedURL
        }
        set {
            settings.updateFeedURL = newValue
        }
    }

    public init(
        settings: ScalarSettings = .shared,
        bundle: Bundle = .main,
        session: URLSession? = nil,
        currentVersion: String? = nil,
        targetAppURLProvider: (() -> URL)? = nil,
        terminateHandler: (@MainActor () -> Void)? = nil
    ) {
        self.settings = settings
        self.bundle = bundle
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 300
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
        self.currentVersion = currentVersion
            ?? (bundle.infoDictionary?["CFBundleShortVersionString"] as? String)
            ?? "1.0.0"
        self.targetAppURLProvider = targetAppURLProvider ?? { bundle.bundleURL }
        self.terminateHandler = terminateHandler ?? { exit(0) }
    }

    // MARK: - Public API

    public func checkForUpdates(userInitiated: Bool = true) async {
        switch state {
        case .checking, .downloading:
            return
        case .readyToInstall where !userInitiated:
            // Don't clobber an already-downloaded update during periodic background checks
            return
        default:
            break
        }

        let rawFeed = feedURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let feedURL = URL(string: rawFeed),
              Self.isAllowedUpdateURL(feedURL) else {
            if userInitiated {
                state = .error(UpdateError.invalidFeedURL(rawFeed).localizedDescription)
            }
            return
        }

        if userInitiated {
            state = .checking
        }

        do {
            let data = try await fetchData(from: feedURL)
            let parsed = try Self.parseReleaseWithSidecar(from: data)
            var release = parsed.release

            // Optionally fetch .sha256 sidecar asset from GitHub Releases if body didn't contain one
            if release.sha256 == nil, let sidecarURL = parsed.sidecarSHA256URL {
                if let sidecarData = try? await fetchData(from: sidecarURL),
                   let sidecarText = String(data: sidecarData, encoding: .utf8),
                   let extracted = Self.extractSHA256(
                       from: sidecarText,
                       matchingFileName: release.downloadURL.lastPathComponent
                   ) {
                    release = ReleaseInfo(
                        version: release.version,
                        title: release.title,
                        releaseNotes: release.releaseNotes,
                        downloadURL: release.downloadURL,
                        sha256: extracted,
                        publishedAt: release.publishedAt
                    )
                }
            }

            lastCheckedAt = Date()

            if SemVer.isNewer(release.version, than: currentVersion) {
                state = .available(release)
            } else if userInitiated {
                state = .upToDate(currentVersion: currentVersion)
            }
        } catch {
            if userInitiated {
                state = .error(error.localizedDescription)
            }
        }
    }

    public func downloadUpdate(_ release: ReleaseInfo) async {
        if case .downloading = state {
            return
        }

        state = .downloading(progress: 0.0)

        let updatesDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScalarUpdates", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: updatesDir, withIntermediateDirectories: true)
        } catch {
            state = .error("Could not prepare downloads directory: \(error.localizedDescription)")
            return
        }

        let safeFileName = release.downloadURL.lastPathComponent.isEmpty
            ? "Scalar-\(release.version).zip"
            : release.downloadURL.lastPathComponent
        let destURL = updatesDir.appendingPathComponent(safeFileName)
        try? FileManager.default.removeItem(at: destURL)

        guard Self.isAllowedUpdateURL(release.downloadURL) else {
            state = .error(UpdateError.invalidFeedURL(release.downloadURL.absoluteString).localizedDescription)
            return
        }

        do {
            let downloadSession = self.session
            let ver = self.currentVersion
            let dlURL = release.downloadURL
            let expectedHash = release.sha256?.trimmingCharacters(in: .whitespacesAndNewlines)

            // Perform file I/O and SHA-256 verification off @MainActor so the UI never stutters
            try await Task.detached(priority: .userInitiated) { [weak self] in
                if dlURL.isFileURL {
                    try FileManager.default.copyItem(at: dlURL, to: destURL)
                } else {
                    var request = URLRequest(url: dlURL)
                    request.setValue("Scalar/\(ver)", forHTTPHeaderField: "User-Agent")

                    let (asyncBytes, response) = try await downloadSession.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        throw UpdateError.httpError(http.statusCode)
                    }

                    let expectedLength = response.expectedContentLength
                    FileManager.default.createFile(atPath: destURL.path, contents: nil)
                    let handle = try FileHandle(forWritingTo: destURL)
                    defer { try? handle.close() }

                    var buffer = Data()
                    buffer.reserveCapacity(65_536)
                    var downloadedBytes: Int64 = 0
                    var lastReportedProgress: Double = 0.0

                    for try await byte in asyncBytes {
                        buffer.append(byte)
                        if buffer.count >= 65_536 {
                            try handle.write(contentsOf: buffer)
                            downloadedBytes += Int64(buffer.count)
                            buffer.removeAll(keepingCapacity: true)

                            if expectedLength > 0 {
                                let progress = min(1.0, Double(downloadedBytes) / Double(expectedLength))
                                if progress - lastReportedProgress >= 0.02 {
                                    lastReportedProgress = progress
                                    await MainActor.run { [weak self] in
                                        self?.state = .downloading(progress: progress)
                                    }
                                }
                            }
                        }
                    }

                    if !buffer.isEmpty {
                        try handle.write(contentsOf: buffer)
                    }
                    try handle.synchronize()
                }

                await MainActor.run { [weak self] in
                    self?.state = .downloading(progress: 1.0)
                }

                // Verify SHA-256 checksum if provided
                if let expectedHash, !expectedHash.isEmpty {
                    let actualHash = try UpdateManager.sha256Hex(of: destURL)
                    if actualHash.lowercased() != expectedHash.lowercased() {
                        try? FileManager.default.removeItem(at: destURL)
                        throw UpdateError.checksumMismatch(expected: expectedHash, actual: actualHash)
                    }
                }
            }.value

            state = .readyToInstall(release, localURL: destURL)
        } catch {
            try? FileManager.default.removeItem(at: destURL)
            state = .error(error.localizedDescription)
        }
    }

    public func installAndRelaunch(from localURL: URL) throws {
        // Re-verify SHA-256 if this file matches the pending release with a checksum
        if case .readyToInstall(let release, let readyURL) = state,
           readyURL.standardizedFileURL == localURL.standardizedFileURL,
           let expectedHash = release.sha256?.trimmingCharacters(in: .whitespacesAndNewlines),
           !expectedHash.isEmpty {
            let actualHash = try Self.sha256Hex(of: localURL)
            if actualHash.lowercased() != expectedHash.lowercased() {
                throw UpdateError.checksumMismatch(expected: expectedHash, actual: actualHash)
            }
        }

        let targetAppURL = targetAppURLProvider().standardizedFileURL
        guard targetAppURL.pathExtension.lowercased() == "app" else {
            throw UpdateError.notRunningFromAppBundle
        }
        let targetParent = targetAppURL.deletingLastPathComponent()
        if targetAppURL.path.contains("/AppTranslocation/") || !FileManager.default.isWritableFile(atPath: targetParent.path) {
            throw UpdateError.launchFailed("Scalar must be in a writable Applications folder to update automatically.")
        }

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("ScalarInstall-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        // Extract archive with ditto (drain stderr BEFORE waitUntilExit to avoid 64 KB pipe deadlock)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-xk", localURL.path, stagingDir.path]
        let errPipe = Pipe()
        ditto.standardError = errPipe
        ditto.standardOutput = FileHandle.nullDevice

        let errData: Data
        do {
            try ditto.run()
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            ditto.waitUntilExit()
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw UpdateError.extractionFailed(error.localizedDescription)
        }

        guard ditto.terminationStatus == 0 else {
            let errText = String(data: errData, encoding: .utf8) ?? ""
            try? fm.removeItem(at: stagingDir)
            throw UpdateError.extractionFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        guard let stagedAppURL = Self.locateScalarApp(in: stagingDir) else {
            try? fm.removeItem(at: stagingDir)
            throw UpdateError.invalidAppBundle("Scalar.app not found in archive.")
        }

        // Verify CFBundleIdentifier matches Scalar
        let stagedPlistURL = stagedAppURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")
        if let plistData = try? Data(contentsOf: stagedPlistURL),
           let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
           let bundleID = plist["CFBundleIdentifier"] as? String {
            let expectedID = bundle.bundleIdentifier ?? "com.scalar.app"
            if bundleID != expectedID && bundleID != "com.scalar.app" {
                try? fm.removeItem(at: stagingDir)
                throw UpdateError.invalidAppBundle("Unexpected bundle identifier '\(bundleID)'.")
            }
        }

        let executableURL = stagedAppURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("Scalar")

        guard fm.fileExists(atPath: executableURL.path), fm.isExecutableFile(atPath: executableURL.path) else {
            try? fm.removeItem(at: stagingDir)
            throw UpdateError.invalidAppBundle("Scalar.app/Contents/MacOS/Scalar executable missing.")
        }

        // Verify code signature of the staged bundle (fails on tampered bundles)
        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--verify", "--deep", "--strict", stagedAppURL.path]
        codesign.standardOutput = FileHandle.nullDevice
        let csErrPipe = Pipe()
        codesign.standardError = csErrPipe
        if (try? codesign.run()) != nil {
            let csErrData = csErrPipe.fileHandleForReading.readDataToEndOfFile()
            codesign.waitUntilExit()
            if codesign.terminationStatus != 0 {
                let csMsg = String(data: csErrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "signature invalid"
                try? fm.removeItem(at: stagingDir)
                throw UpdateError.invalidAppBundle("Code signature verification failed: \(csMsg)")
            }
        }

        let backupAppURL = targetAppURL.deletingLastPathComponent()
            .appendingPathComponent(".\(targetAppURL.lastPathComponent).bak-\(ProcessInfo.processInfo.processIdentifier)")

        let swapScript = """
        PID="$1"
        NEW_APP="$2"
        TARGET_APP="$3"
        BACKUP_APP="$4"
        STAGING_DIR="$5"
        ARCHIVE_FILE="$6"

        (
            i=0
            while kill -0 "$PID" 2>/dev/null; do
                sleep 0.2
                i=$((i + 1))
                if [ "$i" -ge 150 ]; then
                    rm -rf "$STAGING_DIR"
                    exit 1
                fi
            done

            rm -rf "$BACKUP_APP"
            if [ -e "$TARGET_APP" ]; then
                if ! mv "$TARGET_APP" "$BACKUP_APP"; then
                    rm -rf "$STAGING_DIR"
                    exit 1
                fi
            fi

            if mv "$NEW_APP" "$TARGET_APP"; then
                if open -n "$TARGET_APP"; then
                    rm -rf "$BACKUP_APP" "$STAGING_DIR" "$ARCHIVE_FILE"
                else
                    rm -rf "$TARGET_APP"
                    if [ -e "$BACKUP_APP" ]; then
                        mv "$BACKUP_APP" "$TARGET_APP" || true
                    fi
                    rm -rf "$STAGING_DIR"
                    exit 1
                fi
            else
                if [ -e "$BACKUP_APP" ]; then
                    mv "$BACKUP_APP" "$TARGET_APP" || true
                fi
                rm -rf "$STAGING_DIR"
                exit 1
            fi
        ) </dev/null >/dev/null 2>&1 &
        """

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = [
            "-c",
            swapScript,
            "_",
            String(ProcessInfo.processInfo.processIdentifier),
            stagedAppURL.path,
            targetAppURL.path,
            backupAppURL.path,
            stagingDir.path,
            localURL.path
        ]
        launcher.standardInput = FileHandle.nullDevice
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice

        do {
            try launcher.run()
            launcher.waitUntilExit()
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw UpdateError.launchFailed(error.localizedDescription)
        }

        guard launcher.terminationStatus == 0 else {
            try? fm.removeItem(at: stagingDir)
            throw UpdateError.launchFailed("Swap helper exited with status \(launcher.terminationStatus).")
        }

        terminateHandler()
    }

    public func startAutomaticCheckIfEnabled() {
        automaticCheckTask?.cancel()
        automaticCheckTask = nil

        guard settings.automaticallyCheckForUpdates else { return }

        automaticCheckTask = Task { [weak self] in
            // Short delay so app startup remains instant
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                guard let self else { return }
                if self.settings.automaticallyCheckForUpdates {
                    await self.checkForUpdates(userInitiated: false)
                }
                // Re-check every 24 hours
                try? await Task.sleep(for: .seconds(86_400))
            }
        }
    }

    // MARK: - Feed Parsing & Verification Helpers (Public for Unit Testing)

    public nonisolated static func parseRelease(from data: Data) throws -> ReleaseInfo {
        try parseReleaseWithSidecar(from: data).release
    }

    private struct ParsedFeedResult: Sendable {
        let release: ReleaseInfo
        let sidecarSHA256URL: URL?
    }

    private nonisolated static func parseReleaseWithSidecar(from data: Data) throws -> ParsedFeedResult {
        let decoder = JSONDecoder()

        // 1. Try custom appcast.json format first
        if let appcast = try? decoder.decode(AppcastPayload.self, from: data) {
            let version = normalizeVersionString(appcast.version)
            guard SemVer(version) != nil else {
                throw UpdateError.invalidFeedPayload("Invalid version '\(appcast.version)' in appcast.")
            }
            guard let downloadURL = URL(string: appcast.downloadURL),
                  isAllowedUpdateURL(downloadURL) else {
                throw UpdateError.invalidFeedPayload("Invalid downloadURL in appcast.")
            }
            let sha = appcast.sha256?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let cleanSHA = (sha?.isEmpty == false) ? sha : nil
            let release = ReleaseInfo(
                version: version,
                title: appcast.title?.isEmpty == false ? appcast.title! : "Scalar \(version)",
                releaseNotes: appcast.releaseNotes ?? "",
                downloadURL: downloadURL,
                sha256: cleanSHA,
                publishedAt: appcast.publishedAt
            )
            return ParsedFeedResult(release: release, sidecarSHA256URL: nil)
        }

        // 2. Try GitHub Releases API JSON format (/repos/{owner}/{repo}/releases/latest)
        if let gh = try? decoder.decode(GitHubReleasePayload.self, from: data) {
            let version = normalizeVersionString(gh.tagName)
            guard SemVer(version) != nil else {
                throw UpdateError.invalidFeedPayload("Invalid tag_name '\(gh.tagName)' in GitHub release.")
            }

            guard let chosenAsset = selectBestZipAsset(from: gh.assets),
                  let downloadURL = URL(string: chosenAsset.browserDownloadURL),
                  isAllowedUpdateURL(downloadURL) else {
                throw UpdateError.noCompatibleAsset
            }

            let bodyNotes = gh.body ?? ""
            let bodySHA = extractSHA256(from: bodyNotes, matchingFileName: chosenAsset.name)
            let sidecarURL = findSHA256SidecarURL(for: chosenAsset.name, in: gh.assets)

            let releaseTitle: String
            if let name = gh.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                releaseTitle = name
            } else {
                releaseTitle = "Scalar \(version)"
            }

            let release = ReleaseInfo(
                version: version,
                title: releaseTitle,
                releaseNotes: bodyNotes,
                downloadURL: downloadURL,
                sha256: bodySHA,
                publishedAt: gh.publishedAt
            )
            return ParsedFeedResult(release: release, sidecarSHA256URL: sidecarURL)
        }

        throw UpdateError.invalidFeedPayload("Payload is neither a valid appcast.json nor a GitHub Release JSON.")
    }

    public nonisolated static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public nonisolated static func verifySHA256(of fileURL: URL, expected: String) throws -> Bool {
        let actual = try sha256Hex(of: fileURL)
        return actual.lowercased() == expected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public nonisolated static func extractSHA256(from text: String, matchingFileName: String? = nil) -> String? {
        let lines = text.components(separatedBy: .newlines)

        // Pass 1: Look for a line containing the exact asset filename alongside a 64-hex digest
        if let fileName = matchingFileName, !fileName.isEmpty {
            let lowerName = fileName.lowercased()
            for line in lines where line.lowercased().contains(lowerName) {
                if let hex = firstHex64(in: line) {
                    return hex
                }
            }
        }

        // Pass 2: Look for a line mentioning sha256 / checksum alongside a 64-hex digest
        for line in lines {
            let lower = line.lowercased()
            if lower.contains("sha256") || lower.contains("sha-256") || lower.contains("checksum") {
                if let hex = firstHex64(in: line) {
                    return hex
                }
            }
        }

        // Pass 3: If the text itself is a short sidecar file (<= 4 lines), accept first 64-hex token
        if lines.count <= 4 {
            return firstHex64(in: text)
        }

        return nil
    }

    // MARK: - Private Utilities

    private func fetchData(from url: URL) async throws -> Data {
        if url.isFileURL {
            return try Data(contentsOf: url)
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json, application/json", forHTTPHeaderField: "Accept")
        request.setValue("Scalar/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw UpdateError.httpError(http.statusCode)
        }
        return data
    }

    private nonisolated static func normalizeVersionString(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    private nonisolated static func isAllowedUpdateURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "https" { return true }
        #if DEBUG
        if scheme == "file" { return true }
        #endif
        return false
    }

    private nonisolated static func selectBestZipAsset(from assets: [GitHubReleasePayload.Asset]) -> GitHubReleasePayload.Asset? {
        let zipAssets = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        guard !zipAssets.isEmpty else { return nil }

        #if arch(arm64)
        let hostArch = "arm64"
        let otherArch = "x86_64"
        #else
        let hostArch = "x86_64"
        let otherArch = "arm64"
        #endif

        // Prefer assets matching Scalar + host architecture or universal / .app.zip
        if let preferred = zipAssets.first(where: { asset in
            let lower = asset.name.lowercased()
            return lower.contains("scalar") && (lower.contains(hostArch) || lower.contains("universal") || lower.hasSuffix(".app.zip"))
        }) {
            return preferred
        }

        if let namedScalar = zipAssets.first(where: { asset in
            let lower = asset.name.lowercased()
            return lower.contains("scalar") && !lower.contains(otherArch)
        }) {
            return namedScalar
        }

        if let archMatch = zipAssets.first(where: {
            let lower = $0.name.lowercased()
            return lower.contains(hostArch) || lower.contains("universal") || lower.hasSuffix(".app.zip")
        }) {
            return archMatch
        }

        return zipAssets.first(where: { !$0.name.lowercased().contains(otherArch) })
    }

    private nonisolated static func findSHA256SidecarURL(
        for zipAssetName: String,
        in assets: [GitHubReleasePayload.Asset]
    ) -> URL? {
        let exactName = "\(zipAssetName).sha256".lowercased()
        if let exact = assets.first(where: { $0.name.lowercased() == exactName }),
           let url = URL(string: exact.browserDownloadURL) {
            return url
        }

        if let generic = assets.first(where: {
            let lower = $0.name.lowercased()
            return lower.hasSuffix(".sha256") || lower == "sha256sums" || lower == "sha256sums.txt"
        }), let url = URL(string: generic.browserDownloadURL) {
            return url
        }

        return nil
    }

    private nonisolated static func firstHex64(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "\\b([A-Fa-f0-9]{64})\\b") else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[swiftRange]).lowercased()
    }

    private nonisolated static func locateScalarApp(in stagingDir: URL) -> URL? {
        let direct = stagingDir.appendingPathComponent("Scalar.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }

        guard let children = try? FileManager.default.contentsOfDirectory(
            at: stagingDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        if let anyApp = children.first(where: { $0.pathExtension.lowercased() == "app" }) {
            return anyApp
        }

        for child in children {
            let nested = child.appendingPathComponent("Scalar.app", isDirectory: true)
            if FileManager.default.fileExists(atPath: nested.path) {
                return nested
            }
        }
        return nil
    }
}
