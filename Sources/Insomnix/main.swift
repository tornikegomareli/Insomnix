import AppKit

// Test aid: `Insomnix --dump-frames DIR SEED...` renders lock screen levels to image sheets.
if let index = CommandLine.arguments.firstIndex(of: "--dump-frames"), CommandLine.arguments.count > index + 1 {
    let seeds = CommandLine.arguments.dropFirst(index + 2).compactMap { UInt64($0) }
    FrameDump.run(to: CommandLine.arguments[index + 1], seeds: seeds.isEmpty ? [0] : seeds)
    exit(0)
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
