// Minimal reproduction: NSView.cacheDisplay(in:to:) and CALayer.render(in:) mis-draw a SwiftUI
// Capsule border (small vertical bars at the left and right ends; the text layer is dropped too),
// while ImageRenderer and the window server (CGWindowListCreateImage) draw it correctly.
// Seen on macOS 27.2 / Xcode 27.2. Run: swiftc -o repro snapshot-artifact.swift && ./repro
// Writes cacheDisplay.png and imageRenderer.png to the current directory.
import AppKit
import SwiftUI

let view = Text("Capsule").foregroundStyle(Color.black)
    .frame(width: 160, height: 30)
    .overlay(Capsule().strokeBorder(Color.black, lineWidth: 2))
    .padding(20).background(Color.white)

MainActor.assumeIsolated {
    _ = NSApplication.shared
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    try! NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "imageRenderer.png"))

    let host = NSHostingView(rootView: view)
    let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 200, height: 70), styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    window.orderFrontRegardless()
    for _ in 0..<8 { RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.display() }
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "cacheDisplay.png"))
}
