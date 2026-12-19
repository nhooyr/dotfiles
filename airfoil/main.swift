import AppKit
import Carbon

let usage = """
Usage: airfoil-hud up | down | PERCENT | start | quit
  up, down   Adjust Airfoil by one step and show the level.
  PERCENT    Preview a level from 0 to 100 without changing the speakers.
  start      Warm up the overlay without displaying it.
  quit       Quit the background helper. The next press starts it again.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let executable = Bundle.main.executableURL!.resolvingSymlinksInPath()
let scriptURL = executable.deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("lib.applescript")

@MainActor
final class Controller {
    static let shared = Controller()
    let overlay = Overlay()
    var script: NSAppleScript?
    var source = ""

    func handle(_ command: String) throws -> String {
        if command == "quit" {
            DispatchQueue.main.async { exit(0) }
            return ""
        }
        let preview = Double(command)
        let adjust = command == "up" || command == "down"
        guard adjust || command == "start" || (0...100).contains(preview ?? -1) else { return usage }

        // Reuse the compiled script but pick up edits to the mix on the next press.
        let text = try String(contentsOf: scriptURL, encoding: .utf8)
        if text != source {
            script = NSAppleScript(source: text)
            source = text
        }
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: "adjust"), forKeyword: AEKeyword(keyASSubroutineName))
        let arguments = NSAppleEventDescriptor.list()
        arguments.insert(NSAppleEventDescriptor(string: adjust ? command : "preview"), at: 1)
        event.setParam(arguments, forKeyword: AEKeyword(keyDirectObject))
        var error: NSDictionary?
        let result = script?.executeAppleEvent(event, error: &error)
        if let message = error?[NSAppleScript.errorMessage] as? String { return message }
        guard let level = result?.atIndex(1)?.doubleValue, let step = result?.atIndex(2)?.doubleValue,
              let previous = result?.atIndex(3)?.doubleValue, (0...100).contains(previous),
              (0...100).contains(level), step > 0, step <= 100 else { return "Invalid Airfoil volume response." }
        if command != "start" {
            overlay.show(Volume(level: preview ?? level, step: step, previous: preview ?? previous))
        }
        return ""
    }
}

// A single per-build message port keeps hotkeys ordered and returns script errors to Alfred.
let binary = open(executable.path, O_RDONLY | O_CLOEXEC)
var info = stat()
guard binary >= 0, fstat(binary, &info) == 0 else { fail("Cannot identify Airfoil helper.") }
let name = "ca.aqsnow.airfoil.hud.\(info.st_dev).\(info.st_ino)" as CFString
let args = Array(CommandLine.arguments.dropFirst())
if args.contains("-h") || args.contains("--help") {
    print(usage)
    exit(0)
}
guard args.count == 1 else { fail(usage) }
let command = args[0]

if command == "--serve" {
    let port = CFMessagePortCreateLocal(nil, name, { _, _, data, _ in
        guard let data else { return nil }
        let request = String(decoding: data as Data, as: UTF8.self)
        let message: String
        do {
            message = try MainActor.assumeIsolated { try Controller.shared.handle(request) }
        } catch {
            message = error.localizedDescription
        }
        return Unmanaged.passRetained(Data(message.utf8) as CFData)
    }, nil, nil)
    guard let port else { fail("Cannot start Airfoil message port.") }
    CFMessagePortSetDispatchQueue(port, .main)
    let replacement = DispatchSource.makeFileSystemObjectSource(fileDescriptor: binary, eventMask: [.delete, .rename], queue: .main)
    replacement.setEventHandler { exit(0) }
    replacement.resume()
    FileHandle.standardOutput.write(Data([1]))
    FileHandle.standardOutput.closeFile()
    withExtendedLifetime((port, replacement)) { Overlay.run() }
    exit(0)
}

guard ["up", "down", "start", "quit"].contains(command) || (0...100).contains(Double(command) ?? -1) else { fail(usage) }
// Hold the lock through the reply so a second press can't overtake a cold start.
guard flock(binary, LOCK_EX) == 0 else { fail("Cannot lock Airfoil helper.") }
var remote = CFMessagePortCreateRemote(nil, name)
if remote == nil {
    if command == "quit" { exit(0) }
    let child = Process()
    let ready = Pipe()
    child.executableURL = executable
    child.arguments = ["--serve"]
    child.standardInput = FileHandle.nullDevice
    child.standardOutput = ready
    child.standardError = FileHandle.nullDevice
    do { try child.run() }
    catch { fail(error.localizedDescription) }
    guard ready.fileHandleForReading.readData(ofLength: 1) == Data([1]) else { fail("Cannot start Airfoil overlay.") }
    remote = CFMessagePortCreateRemote(nil, name)
}
guard let remote else { fail("Cannot reach Airfoil overlay.") }
var reply: Unmanaged<CFData>?
let status = CFMessagePortSendRequest(remote, 0, Data(command.utf8) as CFData, 1, 60,
                                      CFRunLoopMode.defaultMode.rawValue, &reply)
guard status == kCFMessagePortSuccess else { fail("Airfoil overlay did not respond.") }
if let reply {
    let message = String(decoding: reply.takeRetainedValue() as Data, as: UTF8.self)
    if !message.isEmpty { fail(message) }
}
