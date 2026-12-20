import AppKit
import Carbon

let usage = """
Usage: airfoil-hud up | down | PERCENT | start | quit
  up, down   Adjust Airfoil by one step and show the level.
  PERCENT    Preview a level from 0 to 100 without changing the speakers.
  start      Warm up the overlay without displaying it.
  quit       Quit the background helper. The next press starts it again.

Hold either volume shortcut configured in Alfred to repeat at the macOS keyboard rate.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let executable = Bundle.main.executableURL!.resolvingSymlinksInPath()
// Read the editable mix from the checkout for both swift run and the installed HUD.
let scriptURL = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "lib.applescript")

struct Hotkey: Codable {
    let key: CGKeyCode
    let modifiers: UInt64

    @MainActor var held: Bool {
        let required = CGEventFlags(rawValue: modifiers)
        var mask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        // Arrow and function keys can set Fn even without a physical Fn press.
        if required.contains(.maskSecondaryFn) { mask.insert(.maskSecondaryFn) }
        return Keyboard.modifiers.intersection(mask) == required.intersection(mask) && Keyboard.isDown(key)
    }

    // Follow the connections from hotkey triggers to the requested volume script.
    static func read(_ command: String, from url: URL) -> [Hotkey] {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let objects = plist["objects"] as? [[String: Any]],
              let connections = plist["connections"] as? [String: [[String: Any]]] else { return [] }
        let actions = Set(objects.compactMap { object -> String? in
            guard object["type"] as? String == "alfred.workflow.action.script",
                  let config = object["config"] as? [String: Any],
                  let path = config["scriptfile"] as? String,
                  (path as NSString).lastPathComponent == "airfoil-\(command).sh" else { return nil }
            return object["uid"] as? String
        })
        return objects.compactMap { object in
            guard object["type"] as? String == "alfred.workflow.trigger.hotkey",
                  let uid = object["uid"] as? String, let links = connections[uid],
                  links.contains(where: { actions.contains($0["destinationuid"] as? String ?? "") }),
                  let config = object["config"] as? [String: Any],
                  let key = config["hotkey"] as? CGKeyCode, key < 128,
                  let modifiers = config["hotmod"] as? UInt64, key != 0 || modifiers != 0 else { return nil }
            return Hotkey(key: key, modifiers: modifiers)
        }
    }
}

struct Request: Codable {
    let command: String
    // The server may have been started outside Alfred. Resolve the active
    // workflow in each client. An unbound Alfred action is still asynchronous.
    let hotkeys: [Hotkey]?

    init(_ command: String) {
        self.command = command
        let env = ProcessInfo.processInfo.environment
        hotkeys = env["alfred_workflow_uid"].map { uid in
            guard let preferences = env["alfred_preferences"], command == "up" || command == "down" else { return [] }
            let url = URL(fileURLWithPath: preferences).appendingPathComponent("workflows/\(uid)/info.plist")
            return Hotkey.read(command, from: url)
        }
    }
}

// Main-thread presentation state. A reply settles one press, never the whole burst.
@MainActor
final class Controller {
    static let shared = Controller()
    let overlay = Overlay()
    private var pending: [Double] = []
    private var anchor: Double?
    private var step = 0.0
    private var displayed: Double?
    private var repetition: Task<Void, Error>?

    func reset() {
        anchor = nil
        displayed = nil
    }

    func stopRepeating() {
        repetition?.cancel()
        repetition = nil
    }

    func press(_ command: String, hotkeys: [Hotkey]) {
        let direction = command == "up" ? 1.0 : -1.0
        enqueue(direction)
        guard let hotkey = hotkeys.first(where: { $0.held }) else { return }
        let delay = Keyboard.repeatDelay
        guard delay.isFinite, delay > 0 else { return }
        repetition = Task {
            try await Task.sleep(for: .seconds(delay))
            while !Task.isCancelled && hotkey.held {
                let interval = Keyboard.repeatInterval
                guard interval.isFinite, interval > 0 else { return }
                // Skip busy ticks so a slow speaker can't queue steps past release.
                if pending.isEmpty {
                    guard let anchor, direction > 0 ? anchor < 100 : anchor > 0 else { return }
                    enqueue(direction)
                    Airfoil.shared.submit(command)
                }
                try await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func enqueue(_ direction: Double) {
        pending.append(direction)
        render(force: true)
    }

    func prepared(_ volume: Volume) {
        // A quieter speaker may reject the write. Keep predicting from the
        // last confirmed level until we know which speaker accepted this step.
        if anchor == nil { anchor = volume.previous }
        step = volume.step
        render()
    }

    func finish(_ confirmed: Double?) {
        pending.removeFirst()
        if let confirmed { anchor = confirmed }
        else if pending.isEmpty { stopRepeating() }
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

struct Reply: Codable {
    var warning: String?
    var error: String?
}

// The serial request queue orders hotkeys. Only the worker touches the compiled
// AppleScript, leaving AppKit free to animate while Airfoil processes writes.
final class Airfoil: @unchecked Sendable {
    static let shared = Airfoil()
    let requests = DispatchQueue(label: "airfoil.requests", qos: .userInteractive)
    private let worker = DispatchQueue(label: "airfoil.speakers", qos: .userInitiated)
    private var source = ""
    private var script: NSAppleScript?

    func handle(_ request: Request) throws -> Reply {
        dispatchPrecondition(condition: .onQueue(requests))
        let command = request.command
        // End the previous hold before draining the worker or changing scripts.
        DispatchQueue.main.sync { Controller.shared.stopRepeating() }
        if command == "quit" {
            worker.sync {}
            requests.async { exit(0) }
            return Reply()
        }
        let preview = Double(command)
        let adjust = command == "up" || command == "down"
        guard adjust || command == "start" || (0...100).contains(preview ?? -1) else { return Reply(error: usage) }
        let text = try String(contentsOf: scriptURL, encoding: .utf8)
        if text != source {
            worker.sync { script = NSAppleScript(source: text) }
            source = text
            DispatchQueue.main.sync { Controller.shared.reset() }
        }
        if adjust {
            DispatchQueue.main.sync { Controller.shared.press(command, hotkeys: request.hotkeys ?? []) }
        }
        if request.hotkeys != nil && adjust {
            submit(command)
            return Reply()
        }
        return worker.sync { perform(command) }
    }

    func submit(_ command: String) {
        worker.async {
            let reply = self.perform(command)
            if let message = reply.error ?? reply.warning { NSLog("Airfoil: %@", message) }
        }
    }

    private func perform(_ command: String) -> Reply {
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
                  (0...100).contains(level), step > 0, step <= 100 else {
                return Reply(error: "Invalid Airfoil volume response.")
            }
            if adjust {
                let volume = Volume(level: level, step: step, previous: previous)
                DispatchQueue.main.sync { Controller.shared.prepared(volume) }
                let applied = try call("applylevel", NSAppleEventDescriptor(string: command))
                guard let actual = applied.atIndex(1)?.doubleValue, (0...100).contains(actual) else {
                    return Reply(error: "Invalid Airfoil volume response.")
                }
                confirmed = actual
                if let warning = applied.atIndex(4)?.stringValue, !warning.isEmpty {
                    return Reply(warning: warning)
                }
            } else if let preview = Double(command) {
                DispatchQueue.main.sync {
                    Controller.shared.reset()
                    Controller.shared.overlay.show(Volume(level: preview, step: step, previous: preview))
                }
            }
            return Reply()
        } catch {
            return Reply(error: error.localizedDescription)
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
    let port = CFMessagePortCreateLocal(nil, name, { @Sendable _, _, data, _ in
        guard let data else { return nil }
        let reply: Reply
        do {
            let request = try JSONDecoder().decode(Request.self, from: data as Data)
            reply = try Airfoil.shared.handle(request)
        } catch {
            reply = Reply(error: error.localizedDescription)
        }
        guard let response = try? JSONEncoder().encode(reply) else { return nil }
        return Unmanaged.passRetained(response as CFData)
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
let request = try JSONEncoder().encode(Request(command))
let status = CFMessagePortSendRequest(remote, 0, request as CFData, 1, 60,
                                      CFRunLoopMode.defaultMode.rawValue, &reply)
guard status == kCFMessagePortSuccess else { fail("Airfoil overlay did not respond.") }
guard let reply, let result = try? JSONDecoder().decode(Reply.self, from: reply.takeRetainedValue() as Data)
else { fail("Invalid Airfoil overlay reply.") }
if let error = result.error { fail(error) }
if let warning = result.warning { FileHandle.standardError.write(Data((warning + "\n").utf8)) }
