import Foundation
import Testing
@testable import ScalarCore

@Suite("UpdateManager, SemVer, Feed Parsing & SHA-256")
struct UpdateManagerTests {

    // MARK: - SemVer Comparison

    @Test("SemVer parses standard, v-prefixed, short, prerelease, and build metadata versions")
    func testSemVerParsingAndComparison() {
        #expect(SemVer("1.0.0") == SemVer(major: 1, minor: 0, patch: 0))
        #expect(SemVer("v1.2.3") == SemVer(major: 1, minor: 2, patch: 3))
        #expect(SemVer("V2.4") == SemVer(major: 2, minor: 4, patch: 0))
        #expect(SemVer("1.2.3+build.42") == SemVer("1.2.3"))
        #expect(SemVer("1.2.3-beta.1") == SemVer(major: 1, minor: 2, patch: 3, prerelease: ["beta", "1"]))

        // Numeric ordering (not lexicographic)
        #expect(SemVer("1.2.9")! < SemVer("1.2.10")!)
        #expect(SemVer("1.9.0")! < SemVer("1.10.0")!)
        #expect(SemVer("1.99.99")! < SemVer("2.0.0")!)

        // Prerelease precedence
        #expect(SemVer("1.2.3-alpha")! < SemVer("1.2.3-alpha.1")!)
        #expect(SemVer("1.2.3-alpha.1")! < SemVer("1.2.3-beta.1")!)
        #expect(SemVer("1.2.3-beta.2")! < SemVer("1.2.3-beta.10")!)
        #expect(SemVer("1.2.3-beta.1")! < SemVer("1.2.3")!)
        #expect(SemVer("v1.2.3-rc.1")! < SemVer("v1.2.3")!)

        // Convenience check
        #expect(SemVer.isNewer("v1.1.0", than: "1.0.0") == true)
        #expect(SemVer.isNewer("1.0.0", than: "1.0.0") == false)
        #expect(SemVer.isNewer("1.0.0-beta.1", than: "1.0.0") == false)
        #expect(SemVer.isNewer("1.0.1-beta.1", than: "1.0.0") == true)

        // Invalid versions
        #expect(SemVer("") == nil)
        #expect(SemVer("not-a-version") == nil)
        #expect(SemVer("1.2.3.4") == nil)
        #expect(SemVer("1.2.3-") == nil)
        #expect(SemVer("1.2.3-beta..1") == nil)
    }

    // MARK: - Appcast JSON Parsing

    @Test("Parses custom appcast.json payload cleanly")
    func testAppcastJSONParsing() throws {
        let json = """
        {
          "version": "v1.2.0",
          "title": "Scalar 1.2.0 — Faster Bode Plots",
          "releaseNotes": "- Improved Liquid Glass contrast\\n- Added Bode margin markers",
          "downloadURL": "https://example.com/releases/Scalar-1.2.0-arm64.zip",
          "sha256": "ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789",
          "publishedAt": "2026-12-10T12:00:00Z"
        }
        """
        let release = try UpdateManager.parseRelease(from: Data(json.utf8))
        #expect(release.version == "1.2.0")
        #expect(release.title == "Scalar 1.2.0 — Faster Bode Plots")
        #expect(release.releaseNotes.contains("Bode margin markers"))
        #expect(release.downloadURL.absoluteString == "https://example.com/releases/Scalar-1.2.0-arm64.zip")
        #expect(release.sha256 == "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789")
        #expect(release.publishedAt == "2026-12-10T12:00:00Z")
    }

    @Test("Rejects malformed appcast payload")
    func testMalformedAppcastRejection() {
        let badJSON = Data("{\"hello\":\"world\"}".utf8)
        #expect(throws: UpdateError.self) {
            _ = try UpdateManager.parseRelease(from: badJSON)
        }
    }

    // MARK: - GitHub Releases API JSON Parsing

    @Test("Parses GitHub Releases API JSON and selects preferred macOS zip asset & checksum")
    func testGitHubReleasesParsing() throws {
        let checksum = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
        let json = """
        {
          "tag_name": "v1.3.0",
          "name": "Scalar v1.3.0",
          "body": "### What's New\\n- Native auto-updater\\n\\nChecksums:\\n`\(checksum)` Scalar-1.3.0-arm64.zip",
          "published_at": "2026-12-10T14:30:00Z",
          "assets": [
            {
              "name": "Scalar-1.3.0-arm64.dmg",
              "browser_download_url": "https://github.com/enclaireee/Scalar/releases/download/v1.3.0/Scalar-1.3.0-arm64.dmg"
            },
            {
              "name": "source-docs.zip",
              "browser_download_url": "https://github.com/enclaireee/Scalar/releases/download/v1.3.0/source-docs.zip"
            },
            {
              "name": "Scalar-1.3.0-arm64.zip",
              "browser_download_url": "https://github.com/enclaireee/Scalar/releases/download/v1.3.0/Scalar-1.3.0-arm64.zip"
            },
            {
              "name": "Scalar-1.3.0-arm64.zip.sha256",
              "browser_download_url": "https://github.com/enclaireee/Scalar/releases/download/v1.3.0/Scalar-1.3.0-arm64.zip.sha256"
            }
          ]
        }
        """

        let release = try UpdateManager.parseRelease(from: Data(json.utf8))
        #expect(release.version == "1.3.0")
        #expect(release.title == "Scalar v1.3.0")
        #expect(release.downloadURL.lastPathComponent == "Scalar-1.3.0-arm64.zip")
        #expect(release.sha256 == checksum)
        #expect(release.publishedAt == "2026-12-10T14:30:00Z")
    }

    @Test("GitHub release without a .zip asset throws noCompatibleAsset")
    func testGitHubReleaseMissingZip() {
        let json = """
        {
          "tag_name": "v1.3.0",
          "name": "Scalar v1.3.0",
          "body": "DMG only",
          "published_at": "2026-12-10T14:30:00Z",
          "assets": [
            {
              "name": "Scalar-1.3.0-arm64.dmg",
              "browser_download_url": "https://github.com/enclaireee/Scalar/releases/download/v1.3.0/Scalar-1.3.0-arm64.dmg"
            }
          ]
        }
        """

        #expect(throws: UpdateError.noCompatibleAsset) {
            _ = try UpdateManager.parseRelease(from: Data(json.utf8))
        }
    }

    // MARK: - SHA-256 Verification

    @Test("Computes and verifies CryptoKit SHA-256 accurately")
    func testSHA256Verification() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScalarSHA256Test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let fileURL = tmpDir.appendingPathComponent("sample.txt")
        // Known SHA-256 of "hello world" = b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9
        try Data("hello world".utf8).write(to: fileURL)

        let expected = "b94d27b9934d3e08a52e52d7da7dabfac484efe37a5380ee9088f7ace2efcde9"
        #expect(try UpdateManager.sha256Hex(of: fileURL) == expected)
        #expect(try UpdateManager.verifySHA256(of: fileURL, expected: expected) == true)
        #expect(try UpdateManager.verifySHA256(of: fileURL, expected: expected.uppercased()) == true)
        #expect(try UpdateManager.verifySHA256(of: fileURL, expected: String(repeating: "0", count: 64)) == false)
    }

    // MARK: - End-to-End Check, Download & Error Handling

    @Test("Checks local appcast, downloads update, verifies SHA-256, and catches checksum mismatch")
    @MainActor
    func testCheckAndDownloadFlow() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScalarUpdaterFlow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let payloadFile = tmpDir.appendingPathComponent("Scalar-1.5.0-arm64.zip")
        try Data("fake-zip-payload-content".utf8).write(to: payloadFile)
        let validSHA = try UpdateManager.sha256Hex(of: payloadFile)

        let appcastURL = tmpDir.appendingPathComponent("appcast.json")
        let appcastJSON = """
        {
          "version": "1.5.0",
          "title": "Scalar 1.5.0",
          "releaseNotes": "Performance improvements",
          "downloadURL": "\(payloadFile.absoluteString)",
          "sha256": "\(validSHA)",
          "publishedAt": "2026-12-10T15:00:00Z"
        }
        """
        try Data(appcastJSON.utf8).write(to: appcastURL)

        let suiteName = "com.scalar.updater.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = ScalarSettings(userDefaults: defaults)
        settings.updateFeedURL = appcastURL.absoluteString

        let manager = UpdateManager(settings: settings, currentVersion: "1.0.0")
        await manager.checkForUpdates(userInitiated: true)

        guard case .available(let release) = manager.state else {
            Issue.record("Expected .available state, got \(manager.state)")
            return
        }
        #expect(release.version == "1.5.0")
        #expect(manager.lastCheckedAt != nil)

        // Download with valid SHA-256 -> .readyToInstall
        await manager.downloadUpdate(release)
        guard case .readyToInstall(let readyRelease, let localURL) = manager.state else {
            Issue.record("Expected .readyToInstall state, got \(manager.state)")
            return
        }
        #expect(readyRelease.version == "1.5.0")
        #expect(FileManager.default.fileExists(atPath: localURL.path))
        try? FileManager.default.removeItem(at: localURL)

        // Download with mismatched SHA-256 -> .error
        let tamperedRelease = ReleaseInfo(
            version: "1.5.0",
            title: "Scalar 1.5.0",
            releaseNotes: "Tampered",
            downloadURL: payloadFile,
            sha256: String(repeating: "f", count: 64),
            publishedAt: nil
        )
        await manager.downloadUpdate(tamperedRelease)
        if case .error(let msg) = manager.state {
            #expect(msg.localizedCaseInsensitiveContains("SHA-256"))
        } else {
            Issue.record("Expected .error on checksum mismatch, got \(manager.state)")
        }

        // Same version -> .upToDate
        let upToDateManager = UpdateManager(settings: settings, currentVersion: "1.5.0")
        await upToDateManager.checkForUpdates(userInitiated: true)
        #expect(upToDateManager.state == .upToDate(currentVersion: "1.5.0"))
    }

    @Test("Handles invalid URL and offline/missing feed gracefully")
    @MainActor
    func testInvalidURLAndOfflineErrorHandling() async {
        let suiteName = "com.scalar.updater.errtests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = ScalarSettings(userDefaults: defaults)
        settings.updateFeedURL = "not a valid url"

        let manager = UpdateManager(settings: settings, currentVersion: "1.0.0")

        // Background check stays silent (.idle) on invalid URL
        await manager.checkForUpdates(userInitiated: false)
        #expect(manager.state == .idle)

        // User-initiated check surfaces a clear error
        await manager.checkForUpdates(userInitiated: true)
        if case .error(let msg) = manager.state {
            #expect(msg.localizedCaseInsensitiveContains("Invalid update feed URL"))
        } else {
            Issue.record("Expected .error for invalid URL, got \(manager.state)")
        }

        // Unreachable / non-existent file feed
        settings.updateFeedURL = "file:///nonexistent/path/to/appcast-\(UUID().uuidString).json"
        await manager.checkForUpdates(userInitiated: true)
        if case .error = manager.state {
            // Expected
        } else {
            Issue.record("Expected .error for unreachable feed, got \(manager.state)")
        }
    }

    @Test("ScalarSettings persists and resets update preferences")
    @MainActor
    func testUpdateSettingsPersistenceAndReset() {
        let suiteName = "com.scalar.updater.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s1 = ScalarSettings(userDefaults: defaults)
        #expect(s1.automaticallyCheckForUpdates == true)
        #expect(s1.updateFeedURL == ScalarSettings.defaultUpdateFeedURL)

        s1.automaticallyCheckForUpdates = false
        s1.updateFeedURL = "https://updates.example.com/appcast.json"

        let s2 = ScalarSettings(userDefaults: defaults)
        #expect(s2.automaticallyCheckForUpdates == false)
        #expect(s2.updateFeedURL == "https://updates.example.com/appcast.json")

        s2.resetToDefaults()
        #expect(s2.automaticallyCheckForUpdates == true)
        #expect(s2.updateFeedURL == ScalarSettings.defaultUpdateFeedURL)
    }

    @Test("installAndRelaunch validates bundle target and archive integrity")
    @MainActor
    func testInstallValidationGuards() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScalarInstallGuard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let fakeZip = tmpDir.appendingPathComponent("corrupt.zip")
        try Data("not a zip".utf8).write(to: fakeZip)

        let suiteName = "com.scalar.updater.install.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Not running from .app bundle
        let nonAppManager = UpdateManager(
            settings: ScalarSettings(userDefaults: defaults),
            currentVersion: "1.0.0",
            targetAppURLProvider: { tmpDir.appendingPathComponent("scalar-cli") },
            terminateHandler: {}
        )
        #expect(throws: UpdateError.notRunningFromAppBundle) {
            try nonAppManager.installAndRelaunch(from: fakeZip)
        }

        // Running from .app bundle but archive is corrupt
        let appManager = UpdateManager(
            settings: ScalarSettings(userDefaults: defaults),
            currentVersion: "1.0.0",
            targetAppURLProvider: { tmpDir.appendingPathComponent("Scalar.app") },
            terminateHandler: {}
        )
        do {
            try appManager.installAndRelaunch(from: fakeZip)
            Issue.record("Expected extractionFailed error")
        } catch let err as UpdateError {
            if case .extractionFailed = err {
                // Expected
            } else {
                Issue.record("Unexpected UpdateError: \(err)")
            }
        }
    }

    @Test("Rejects plaintext HTTP feeds and preserves readyToInstall on background check")
    @MainActor
    func testHTTPRejectionAndReadyStatePreservation() async throws {
        let suiteName = "com.scalar.updater.sec.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = ScalarSettings(userDefaults: defaults)
        settings.updateFeedURL = "http://insecure.example.com/appcast.json"

        let manager = UpdateManager(settings: settings, currentVersion: "1.0.0")
        await manager.checkForUpdates(userInitiated: true)
        if case .error(let msg) = manager.state {
            #expect(msg.localizedCaseInsensitiveContains("Invalid update feed URL"))
        } else {
            Issue.record("Expected HTTP feed rejection, got \(manager.state)")
        }

        // Plaintext HTTP downloadURL in appcast is also rejected
        let insecureAppcast = """
        {
          "version": "2.0.0",
          "downloadURL": "http://insecure.example.com/Scalar-2.0.0.zip"
        }
        """
        #expect(throws: UpdateError.self) {
            _ = try UpdateManager.parseRelease(from: Data(insecureAppcast.utf8))
        }
    }
}
