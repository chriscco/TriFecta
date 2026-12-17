import Testing
import Foundation
@testable import TriFectaSettingsCore

final class UninstallerTests {
  @Test func testShellSingleQuoteHandlesSpacesAndSingleQuotes() {
    #expect(Uninstaller.shellSingleQuote("/Library/Input Methods/Squirrel.app") ==
                   "'/Library/Input Methods/Squirrel.app'")
    #expect(Uninstaller.shellSingleQuote("O'Brien's Mac") ==
                   "'O'\\''Brien'\\''s Mac'")
  }

  @Test func testAppleScriptEscapeHandlesBackslashAndDoubleQuotes() {
    #expect(Uninstaller.appleScriptEscape(#"a\b "c""#) ==
                   #"a\\b \"c\""#)
  }

  @Test func testParseRegisteredBundlePathsStripsHexSuffixAndDeduplicates() {
    let dump = """
    --------------------------------------------------------------------------------
    bundle id:                  Mission Control (0xd4)
    path:                       /System/Applications/Mission Control.app (0xecc)
    identifier:                 com.apple.exposelauncher
    --------------------------------------------------------------------------------
    bundle id:                  Squirrel (0x4c8)
    path:                       /Library/Input Methods/Squirrel.app (0x144c)
    identifier:                 im.rime.inputmethod.Squirrel
    --------------------------------------------------------------------------------
    bundle id:                  Squirrel (0x54c)
    path:                       /Users/dev/Desktop/TriFecta/build/Build/Products/Release/Squirrel.app (0x14d4)
    identifier:                 im.rime.inputmethod.Squirrel
    --------------------------------------------------------------------------------
    bundle id:                  TriFectaSettings (0x600)
    path:                       /Library/Input Methods/Squirrel.app/Contents/MacOS/TriFectaSettings.app (0x1600)
    identifier:                 im.rime.inputmethod.Squirrel.settings
    --------------------------------------------------------------------------------
    bundle id:                  Squirrel Duplicate (0x700)
    path:                       /Library/Input Methods/Squirrel.app (0x1700)
    identifier:                 im.rime.inputmethod.Squirrel
    """

    let paths = Uninstaller.parseRegisteredBundlePaths(fromDump: dump)
    #expect(paths == [
      "/Library/Input Methods/Squirrel.app",
      "/Users/dev/Desktop/TriFecta/build/Build/Products/Release/Squirrel.app",
      "/Library/Input Methods/Squirrel.app/Contents/MacOS/TriFectaSettings.app",
    ])
  }

  @Test func testValidateRejectsDangerousOptions() throws {
    let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)

    #expect(throws: (any Error).self) { try Uninstaller.validate(options: UninstallOptions(loginUser: "", userHome: home)) }
    #expect(throws: (any Error).self) { try Uninstaller.validate(options: UninstallOptions(loginUser: "root", userHome: home)) }
    #expect(throws: (any Error).self) { try Uninstaller.validate(options: UninstallOptions(
      loginUser: "tester",
      userHome: URL(fileURLWithPath: "/", isDirectory: true)
    )) }
    #expect(throws: (any Error).self) { try Uninstaller.validate(options: UninstallOptions(
      loginUser: "tester",
      userHome: home,
      systemAppURL: URL(fileURLWithPath: "/Library/Input Methods", isDirectory: true)
    )) }
    #expect(throws: (any Error).self) { try Uninstaller.validate(options: UninstallOptions(
      loginUser: "tester",
      userHome: home,
      userDataURL: home
    )) }

    try Uninstaller.validate(options: UninstallOptions(
      loginUser: "tester",
      userHome: home
    ))
  }

  @Test func testGeneratedWorkerScriptHasValidBashSyntax() throws {
    let home = URL(fileURLWithPath: "/Users/test user's", isDirectory: true)
    let options = UninstallOptions(
      loginUser: "tester",
      userHome: home,
      removeUserData: true,
      settingsPID: 12345,
      showCompletionDialog: true
    )
    let tmpDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("trifecta-uninstall-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let scriptURL = tmpDir.appendingPathComponent("worker.sh")
    let logURL = tmpDir.appendingPathComponent("uninstall.log")
    let script = Uninstaller.buildWorkerScript(options: options, workDir: tmpDir, logURL: logURL)
    try script.write(to: scriptURL, atomically: true, encoding: .utf8)

    #expect(script.contains("REMOVE_USER_DATA=1"))
    #expect(script.contains("--disable-input-source"))
    #expect(script.contains("pkgutil --forget"))
    #expect(script.contains("TextInputMenuAgent"))

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/bin/bash")
    proc.arguments = ["-n", scriptURL.path]
    let errPipe = Pipe()
    proc.standardError = errPipe
    try proc.run()
    proc.waitUntilExit()

    let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    #expect(proc.terminationStatus == 0, "bash -n failed: \(stderr)")
  }

  @Test func testAuthorizationAppleScriptRedirectsIOForImmediateReturn() {
    let worker = URL(fileURLWithPath: "/tmp/trifecta-uninstall-1/worker.sh")
    let log = URL(fileURLWithPath: "/tmp/trifecta-uninstall.log")
    let script = Uninstaller.buildAuthorizationAppleScript(workerScriptURL: worker, logURL: log)
    #expect(script.contains("with administrator privileges"))
    #expect(script.contains("</dev/null >'/tmp/trifecta-uninstall.log' 2>&1 &"))
  }

  @Test func testIsUserCancellationDetection() {
    #expect(Uninstaller.isUserCancellation(exitCode: 1, stderr: "execution error: User canceled. (-128)"))
    #expect(Uninstaller.isUserCancellation(exitCode: 1, stderr: "execution error: 用户已取消。 (-128)"))
    #expect(!Uninstaller.isUserCancellation(exitCode: 0, stderr: "(-128)"))
    #expect(!Uninstaller.isUserCancellation(exitCode: 1, stderr: "permission denied"))
  }

  @Test func testHIToolboxCleanupJXARemovesSquirrelAndFallsBackToABC() throws {
    let domain = "com.trifecta.test.hitoolbox.\(UUID().uuidString)"
    let defaults = UserDefaults.standard
    let abc: [String: Any] = [
      "InputSourceKind": "Keyboard Layout",
      "KeyboardLayout ID": 252,
      "KeyboardLayout Name": "ABC",
    ]
    let squirrelMode: [String: Any] = [
      "Bundle ID": "im.rime.inputmethod.Squirrel",
      "Input Mode": "im.rime.inputmethod.Squirrel.Hans",
      "InputSourceKind": "Input Mode",
    ]
    let squirrelRoot: [String: Any] = [
      "Bundle ID": "im.rime.inputmethod.Squirrel",
      "InputSourceKind": "Keyboard Input Method",
    ]
    let scim: [String: Any] = [
      "Bundle ID": "com.apple.inputmethod.SCIM",
      "Input Mode": "com.apple.inputmethod.SCIM.ITABC",
      "InputSourceKind": "Input Mode",
    ]

    defaults.setPersistentDomain([
      "AppleEnabledInputSources": [abc, squirrelMode, squirrelRoot, scim],
      "AppleSelectedInputSources": [squirrelMode],
      "AppleInputSourceHistory": [squirrelMode, abc],
    ], forName: domain)
    defaults.synchronize()
    defer {
      defaults.removePersistentDomain(forName: domain)
      defaults.synchronize()
    }

    let jxa = Uninstaller.buildHIToolboxCleanupJXA(domain: domain)
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    proc.arguments = ["-l", "JavaScript", "-e", jxa]
    let errPipe = Pipe()
    proc.standardError = errPipe
    try proc.run()
    proc.waitUntilExit()

    let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    #expect(proc.terminationStatus == 0, "JXA failed: \(stderr)")

    defaults.synchronize()
    let updated = try #require(defaults.persistentDomain(forName: domain))

    let enabled = try #require(updated["AppleEnabledInputSources"] as? [[String: Any]])
    #expect(enabled.count == 2)
    #expect(!enabled.contains { ($0["Bundle ID"] as? String) == "im.rime.inputmethod.Squirrel" })

    let selected = try #require(updated["AppleSelectedInputSources"] as? [[String: Any]])
    #expect(selected.count == 1)
    #expect(selected.first?["KeyboardLayout Name"] as? String == "ABC")

    let history = try #require(updated["AppleInputSourceHistory"] as? [[String: Any]])
    #expect(history.count == 1)
    #expect(history.first?["KeyboardLayout Name"] as? String == "ABC")
  }
}
