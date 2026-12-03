import AppKit

// Restore the Pixort wordmark icon without redrawing the artwork.
// Run from the project root: swift scripts/generate_app_icon.swift
let source = URL(fileURLWithPath: "output/imagegen/pixort-app-icon-wordmark-1024.png")
let destination = URL(fileURLWithPath: "PhotoOrganize/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let data = try Data(contentsOf: source)
guard let bitmap = NSBitmapImageRep(data: data),
      bitmap.pixelsWide == 1024, bitmap.pixelsHigh == 1024, !bitmap.hasAlpha else {
    fatalError("The approved app icon must be a 1024 × 1024 opaque PNG.")
}
try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
try data.write(to: destination, options: .atomic)
print(destination.path)
