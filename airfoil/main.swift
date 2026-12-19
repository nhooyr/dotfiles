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

// Main-thread presentation state. A reply settles one press, never the whole burst.
@MainActor
final class Controller {
    static let shared = Controller()
    let overlay = Overlay()
    private var pending: [Double] = []
    private var anchor: Double?
    private var step = 0.0
    private var displayed: Double?

    func reset() {
        anchor = nil
        displayed = nil
    }

    func enqueue(_ direction: Double) {
        pending.append(direction)
        render(force: true)
    }

    func prepared(_ volume: Volume) {
        anchor = volume.previous
        step = volume.step
        render()
    }

    func finish(_ confirmed: Double?) {
        pending.removeFirst()
        if let confirmed { anchor = confirmed }
        render()
    }

    private func render(force: Bool = false) {
        guard let anchor else { return }
        let target = pending.reduce(anchor) { min(100, max(0, $0 + $1 * step)) }
        if !force, let displayed, abs(displayed - target) < 0.0001 { return }
        overlay.show(Volume(level: target, step: step, previous: displayed ?? anchor))
        displayed = target
    }
}

// The serial request queue orders hotkeys. Only the worker touches the compiled
// AppleScript, leaving AppKit free to animate while Airfoil processes writes.
final class Airfoil: @unchecked Sendable {
    static let shared = Airfoil()
    let requests = DispatchQueue(label: "airfoil.requests", qos: .userInteractive)
    private let worker = DispatchQueue(label: "airfoil.speakers", qos: .userInitiated)
    private var source = ""
    private var script: NSAppleScript?

    func handle(_ command: String, hotkey: Bool) throws -> String {
        dispatchPrecondition(condition: .onQueue(requests))
        if command == "quit" {
            worker.sync {}
            requests.async { exit(0) }
            return ""
        }
        let preview = Double(command)
        let adjust = command == "up" || command == "down"
        guard adjust || command == "start" || (0...100).contains(preview ?? -1) else { return usage }
        let text = try String(contentsOf: scriptURL, encoding: .utf8)
        if text != source {
            worker.sync { script = NSAppleScript(source: text) }
            source = text
            DispatchQueue.main.sync { Controller.shared.reset() }
        }
        if adjust {
            DispatchQueue.main.sync { Controller.shared.enqueue(command == "up" ? 1 : -1) }
        }
        if hotkey && adjust {
            worker.async {
                let message = self.perform(command)
                if !message.isEmpty { NSLog("Airfoil: %@", message) }
            }
            return ""
        }
        return worker.sync { perform(command) }
    }

    private func perform(_ command: String) -> String {
        let adjust = command == "up" || command == "down"
        var confirmed: Double?
        defer {
            if adjust {
                DispatchQueue.main.sync { Controller.shared.finish(confirmed) }
            }
        }
        do {
            let result = try call("preparelevel", NSAppleEventDescriptor(string: adjust ? command : "preview"))
            guard let level = result.atIndex(1)?.doubleValue, let step = result.atIndex(2)?.doubleValue,
                  let previous = result.atIndex(3)?.doubleValue, (0...100).contains(previous),
                  (0...100).contains(level), step > 0, step <= 100 else { return "Invalid Airfoil volume response." }
            if adjust {
                let volume = Volume(level: level, step: step, previous: previous)
                DispatchQueue.main.sync { Controller.shared.prepared(volume) }
                _ = try call("applylevel", NSAppleEventDescriptor(double: level))
                confirmed = level
            } else if let preview = Double(command) {
                DispatchQueue.main.sync {
                    Controller.shared.reset()
                    Controller.shared.overlay.show(Volume(level: preview, step: step, previous: preview))
                }
            }
            return ""
        } catch {
            return error.localizedDescription
        }
    }

    private func call(_ handler: String, _ argument: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: handler), forKeyword: AEKeyword(keyASSubroutineName))
        let arguments = NSAppleEventDescriptor.list()
        arguments.insert(argument, at: 1)
        event.setParam(arguments, forKeyword: AEKeyword(keyDirectObject))
        var error: NSDictionary?
        let result = script?.executeAppleEvent(event, error: &error)
        guard let result, error == nil else {
            let message = error?[NSAppleScript.errorMessage] as? String ?? "Cannot run Airfoil script."
            throw NSError(domain: "Airfoil", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return result
    }
}

// A single per-build message port keeps hotkeys ordered and reports errors to CLI callers.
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
    let port = CFMessagePortCreateLocal(nil, name, { @Sendable _, kind, data, _ in
        guard let data else { return nil }
        let request = String(decoding: data as Data, as: UTF8.self)
        let message: String
        do {
            message = try Airfoil.shared.handle(request, hotkey: kind == 1)
        } catch {
            message = error.localizedDescription
        }
        return Unmanaged.passRetained(Data(message.utf8) as CFData)
    }, nil, nil)
    guard let port else { fail("Cannot start Airfoil message port.") }
    CFMessagePortSetDispatchQueue(port, Airfoil.shared.requests)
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
// Alfred serializes repeated runs of each hotkey until its script returns.
let hotkey = ProcessInfo.processInfo.environment["alfred_workflow_uid"] != nil
let status = CFMessagePortSendRequest(remote, hotkey ? 1 : 0, Data(command.utf8) as CFData, 1, 60,
                                      CFRunLoopMode.defaultMode.rawValue, &reply)
guard status == kCFMessagePortSuccess else { fail("Airfoil overlay did not respond.") }
if let reply {
    let message = String(decoding: reply.takeRetainedValue() as Data, as: UTF8.self)
    if !message.isEmpty { fail(message) }
}
