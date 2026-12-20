import Foundation

// Export the default iOS appearance from the same layered document Xcode builds.
// Run from the project root: swift scripts/generate_app_icon.swift
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let source = root.appendingPathComponent("PhotoOrganize/Resources/AppIcon.icon")
let destination = root.appendingPathComponent("build/Pixort-AppIcon.png")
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
let exporter = Process()
exporter.executableURL = developer.deletingLastPathComponent()
    .appendingPathComponent("Applications/Icon Composer.app/Contents/Executables/ictool")
try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
exporter.arguments = [source.path, "--export-image", "--platform", "iOS", "--rendition", "Default",
                      "--width", "1024", "--height", "1024", "--scale", "1", "--output-file", destination.path]
try exporter.run()
exporter.waitUntilExit()
guard exporter.terminationStatus == 0 else { exit(exporter.terminationStatus) }
print(destination.path)
