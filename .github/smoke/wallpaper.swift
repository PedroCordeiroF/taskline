import AppKit
let size = NSSize(width: 1920, height: 1080)
let image = NSImage(size: size)
image.lockFocus()
NSGradient(colors: [.systemPink, .systemOrange, .systemPurple, .systemBlue, .systemTeal])!
    .draw(in: NSRect(origin: .zero, size: size), angle: -25)
image.unlockFocus()
let url = URL(fileURLWithPath: "/tmp/wall.png")
try! NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: url)
for screen in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:]) }
