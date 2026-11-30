import AppKit

// Test aids: render lock screen levels offscreen, as image sheets or as video frames.
let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--dump-frames"), arguments.count > index + 1 {
    let seeds = arguments.dropFirst(index + 2).compactMap { UInt64($0) }
    FrameDump.run(to: arguments[index + 1], seeds: seeds.isEmpty ? [0] : seeds)
    exit(0)
}
if let index = arguments.firstIndex(of: "--export-sprites"), arguments.count > index + 1 {
    FrameDump.exportSprites(to: arguments[index + 1])
    exit(0)
}
if let index = arguments.firstIndex(of: "--record"), arguments.count > index + 3,
   let seed = UInt64(arguments[index + 2]), let seconds = Int(arguments[index + 3]) {
    FrameDump.record(to: arguments[index + 1], seed: seed, seconds: seconds)
    exit(0)
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
