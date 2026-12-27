import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Keep the screen sample sharp at 252 pt on a 3× display. The native
// documents and master exports retain their original 16-bit components.
func savePreview(from source: URL, at target: URL) throws {
    guard let provider = CGImageSourceCreateWithURL(source as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(provider, 0, nil),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: image.width, height: image.height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let preview = context.makeImage(),
          let output = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(output, preview, nil)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
}

// Run from the repository root with the same Xcode used to build the app.
// No arguments exports AppIcon. --choices adds all alternates, --all renders
// six appearances, and --previews rebuilds just the app's light/dark samples.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let resources = root.appendingPathComponent("PhotoOrganize/Resources", isDirectory: true)
let folder = root.appendingPathComponent("build/Pixort-Icon-Exports", isDirectory: true)
let flags = Set(CommandLine.arguments.dropFirst())
let previews = flags.contains("--previews")
let choices = flags.contains("--choices") || previews
let all = flags.contains("--all")
let selection = Process()
let output = Pipe()
selection.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
selection.arguments = ["-p"]
selection.standardOutput = output
try selection.run()
selection.waitUntilExit()
guard selection.terminationStatus == 0 else { exit(selection.terminationStatus) }
let path = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    .trimmingCharacters(in: .whitespacesAndNewlines)
let developer = URL(fileURLWithPath: path, isDirectory: true)
let tool = developer.deletingLastPathComponent()
    .appendingPathComponent("Applications/Icon Composer.app/Contents/Executables/ictool")

let appearances = previews ? ["Default", "Dark"] : all
    ? ["Default", "Dark", "TintedLight", "TintedDark", "ClearLight", "ClearDark"] : ["Default"]
let icons = choices ? try FileManager.default.contentsOfDirectory(atPath: resources.path)
    .filter { $0.hasSuffix(".icon") }.map { String($0.dropLast(5)) }.sorted() : ["AppIcon"]
for icon in icons {
    let source = resources.appendingPathComponent("\(icon).icon")
    let name = icon == "AppIcon" ? (choices ? "PixortBeacon" : "Pixort") : icon
    let size = previews ? "756" : "1024"
    let directory = previews
        ? resources.appendingPathComponent("Assets.xcassets/\(icon)Preview.imageset")
        : choices || all ? folder : root.appendingPathComponent("build")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for appearance in appearances {
        let file = previews ? "\(appearance).png"
            : choices || all ? "\(name)-\(appearance).png" : "Pixort-AppIcon.png"
        let target = directory.appendingPathComponent(file)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { if previews { try? FileManager.default.removeItem(at: temporary) } }
        let exporter = Process()
        exporter.executableURL = tool
        var arguments = [source.path, "--export-image", "--platform", "iOS", "--rendition", appearance,
                         "--width", size, "--height", size, "--scale", "1", "--design-generation", "27",
                         "--output-file", previews ? temporary.path : target.path]
        if appearance.hasPrefix("Tinted") {
            arguments += ["--tint-color", icon == "AppIcon" ? "0.645" : "0.57", "--tint-strength", "0.34"]
        }
        exporter.arguments = arguments
        try exporter.run()
        exporter.waitUntilExit()
        guard exporter.terminationStatus == 0 else { exit(exporter.terminationStatus) }
        if previews { try savePreview(from: temporary, at: target) }
        print(target.path)
    }
    if previews {
        let manifest = """
        {
          "images": [
            { "filename": "Default.png", "idiom": "universal" },
            {
              "appearances": [{ "appearance": "luminosity", "value": "dark" }],
              "filename": "Dark.png", "idiom": "universal"
            }
          ],
          "info": { "author": "xcode", "version": 1 },
          "properties": { "template-rendering-intent": "original" }
        }

        """
        try manifest.write(to: directory.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    }
}
