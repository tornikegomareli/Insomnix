import AppKit

// Test aid: `Insomnix --dump-frames DIR` renders the lock screen game to image sheets.
if let index = CommandLine.arguments.firstIndex(of: "--dump-frames"), CommandLine.arguments.count > index + 1 {
    FrameDump.run(to: CommandLine.arguments[index + 1])
    exit(0)
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
