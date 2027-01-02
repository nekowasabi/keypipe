import Foundation

#if canImport(Glibc)
    import Glibc
#endif
#if os(macOS)
    import AppKit
#endif

private func emit(_ line: String) {
    print(line)
    fflush(stdout)
}

let invocation: Invocation
do { invocation = try Invocation.parse(Array(CommandLine.arguments.dropFirst())) } catch {
    fputs("keypipe: \(error)\n\(usage)\n", stderr)
    finish(.badArgument)
}

let givenConfig: String?
let command: Command
switch invocation {
case .help:
    emit(usage)
    finish(.done)
case .job:
    runJobProcess()
case .probe:
    var probe: [String: Any] = ["trusted": false, "focus": "none", "focusIsTextField": false]
    #if os(macOS)
        probe["trusted"] = MacDesktop.trusted()
        let mac = MacDesktop()
        let snapshot = mac.snapshot()
        probe["app"] = snapshot.app ?? NSNull()
        switch snapshot.focus {
        case .text: probe["focus"] = "textField"
        case .composing: probe["focus"] = "composing"
        case .terminal: probe["focus"] = "terminal"
        case .nothing: probe["focus"] = "none"
        }
        probe["focusIsTextField"] = snapshot.focus == .text
        if let field = snapshot.field { probe["fieldText"] = mac.text(field) ?? NSNull() }
    #endif
    let data = try! JSONSerialization.data(
        withJSONObject: probe, options: [.sortedKeys, .withoutEscapingSlashes])
    emit(String(decoding: data, as: UTF8.self))
    finish(.done)
case .selectionContext:
    // selection-prompt.sh calls this between its Cmd+C and putting the old clipboard back.
    // Why exit 0 with nothing printed on any failure: the context is extra, the selection still goes.
    #if os(macOS)
        let context = selectionContext(
            readSelectionCopy(), axLinks: selectedLinkURLs,
            tabURL: {
                if case .value(let url) = MacDesktop().fact(.url) { return url }
                return nil
            })
        if !context.isEmpty { emit(context) }
    #endif
    finish(.done)
case .configured(let config, let parsed):
    givenConfig = config
    command = parsed
}

/// $XDG_CONFIG_HOME/keypipe/config.json, or ~/.config/keypipe/config.json.
let defaultConfigFile: String = {
    let environment = ProcessInfo.processInfo.environment
    let base =
        environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
        ?? NSString(string: "~/.config").expandingTildeInPath
    return base + "/keypipe/config.json"
}()
let configFile = givenConfig ?? defaultConfigFile
let loaded: KeypipeConfig
let configBytes: Data
let fake: FakeDesktop
do {
    configBytes = try readConfigData(path: configFile)
    loaded = try loadConfig(data: configBytes)
    if let path = command.context {
        fake = try FakeDesktop(path: path)
    } else {
        fake = FakeDesktop()
    }
} catch {
    fputs("\(error)\n", stderr)
    if givenConfig == nil {
        fputs(
            "keypipe: no --config given; copy config.example.json to \(defaultConfigFile)\n", stderr
        )
    }
    finish(.badConfig)
}

let spawnJob: (Job) -> Bool = {
    startJob($0, configPath: configFile, configBytes: configBytes, emit: emit)
}

switch command {
case .triggers:
    var seen = Set<String>()
    for rule in loaded.rules {
        if case .text(let text) = rule.trigger, seen.insert(text).inserted { emit(text) }
    }
    finish(.done)
case .bridge(let target, let givenApp, let report):
    // The zsh widget's bridge (--line) and voice-switch's call by name (--rule): stdin is the line
    // without the trigger, stdout the new line.
    let trigger: Trigger
    var named: Int?
    switch target {
    case .rule(let name):
        guard let index = loaded.rules.firstIndex(where: { $0.name == name }) else {
            fputs("keypipe: no rule named \(name)\n", stderr)
            finish(.unknownRule)
        }
        named = index
        trigger = loaded.rules[index].trigger
    case .trigger(let text):
        trigger = .text(text)
    }
    var app = givenApp
    #if os(macOS)
        if app == nil { app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    #endif
    let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    // Why: --line's stdin is the line before the trigger the user typed; a rule called by name
    // was never typed, so its line is the input alone.
    let suffix: String
    if named == nil, case .text(let text) = trigger { suffix = text } else { suffix = "" }
    let desktop = LineDesktop(app: app, line: input + suffix)
    // Why: stdout carries only the line, so the transcript goes to stderr.
    let toStderr: (String) -> Void = { fputs($0 + "\n", stderr) }
    var engine = Engine(
        config: loaded, desktop: desktop, shell: runShell, emit: toStderr,
        background: {
            startJob($0, configPath: configFile, configBytes: configBytes, emit: toStderr)
        }, lookupEnv: { lookupEnvironment($0) })
    let result = named.map { engine.fire(rule: $0, input: input) } ?? engine.fire(trigger)
    // Why: --report is for callers that act on the outcome (the verify skills). Plain --line keeps
    // the zsh widget's contract byte for byte: the line on stdout, exit 0 on a hit, 2 otherwise.
    if report {
        FileHandle.standardOutput.write(Data((result.reportJSON + "\n").utf8))
        finish(.reported)
    }
    guard result.isHit else { finish(.nothingRan) }
    FileHandle.standardOutput.write(Data((desktop.line ?? input).utf8))
    finish(.matched)
case .smoke(_, let keys, let hotkey):
    var engine = Engine(
        config: loaded, desktop: fake, shell: runShell, emit: emit, background: spawnJob)
    for character in keys {
        fake.key(character)
        engine.key(character)
    }
    if let hotkey { engine.hotkey(hotkey) }
    emit("keypipe smoke-feed hits \(engine.hits)")
    emit("keypipe field \(jsonString(fake.fieldText))")
    finish(engine.hits > 0 ? .matched : .nothingRan)
case .feedStdin:
    var engine = Engine(
        config: loaded, desktop: fake, shell: runShell, emit: emit, background: spawnJob)
    emit("keypipe started with \(loaded.rules.count) rule(s) from \(configFile)")
    while let line = readLine(strippingNewline: false) {
        for character in line {
            fake.key(character)
            engine.key(character)
        }
    }
    emit("keypipe field \(jsonString(fake.fieldText))")
    finish(.done)
case .daemon:
    #if os(macOS)
        guard MacDesktop.trusted(prompt: true) else {
            fputs(
                "keypipe: Accessibility not granted; turn keypipe on in System Settings > Privacy & Security > Accessibility, then start it again\n",
                stderr)
            exit(1)
        }
        let desktop = MacDesktop()
        var live = LiveConfig(path: configFile, bytes: configBytes)
        func daemonEngine(_ config: KeypipeConfig) -> Engine {
            Engine(
                config: config, desktop: desktop, shell: runShell, emit: emit,
                background: {
                    startJob($0, configPath: configFile, configBytes: live.bytes, emit: emit)
                }, lookupEnv: { lookupEnvironment($0) })
        }
        var engine = daemonEngine(loaded)
        // Why: Engine.key blocks on shells and erase readback; the tap callback must not.
        let queue = DispatchQueue(label: "keypipe.engine")
        guard
            let tap = MacKeyTap(onInput: { input in
                queue.async {
                    let reloaded = live.poll { reason in
                        emit("keypipe reload-failed \(jsonString(reason))")
                        notifyUser("keypipe: config not reloaded, keeping the old rules: \(reason)")
                    }
                    if let reloaded {
                        engine = daemonEngine(reloaded)
                        emit("keypipe reloaded \(reloaded.rules.count) rule(s) from \(configFile)")
                    }
                    switch input {
                    case .char(let character): engine.key(character)
                    case .hotkey(let hotkey): engine.hotkey(hotkey)
                    }
                }
            })
        else {
            fputs("keypipe: could not create the event tap\n", stderr)
            exit(1)
        }
        emit("keypipe started with \(loaded.rules.count) rule(s) from \(configFile)")
        // Why: the busy spinner is an AppKit window, which a bare CFRunLoopRun does not drive.
        // Accessory keeps keypipe off the Dock and the menu bar; the tap is on .commonModes.
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(tap) { NSApplication.shared.run() }
    #else
        fputs("keypipe: the daemon needs macOS; use --smoke-feed or --feed-stdin here\n", stderr)
        exit(1)
    #endif
}
