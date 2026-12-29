public import CoreGraphics
#if os(macOS)
import AppKit
import ApplicationServices
#endif
import Foundation

/// Drives Xcode's Device Hub through accessibility, so a Mac job can fold, open and turn the iPhone Duo simulator.
/// The one copy of the `devicehub.swift` Spoonjoy and Gatefold each carry (byte-identical in both), with the same
/// `dump` and `press` output and exit codes, so their workflows switch by changing one path.
public enum OuroDeviceHub {
    /// One accessibility element of Device Hub's window.
    public struct Element: Equatable, Sendable {
        public var role: String
        public var description: String
        public var help: String
        public var frame: CGRect

        public init(role: String, description: String, help: String, frame: CGRect) {
            self.role = role
            self.description = description
            self.help = help
            self.frame = frame
        }
    }

    /// Why a command failed; each keeps the exit code the apps' scripts already check.
    public enum Failure: Error, Equatable, Sendable, CustomStringConvertible {
        case noProcess
        case notFound(String)
        case notTrusted
        case pressFailed(String, code: Int32)

        public var exitCode: Int32 {
            switch self {
            case .noProcess: 1
            case .notFound: 2
            case .notTrusted: 3
            case .pressFailed: 4
            }
        }

        public var description: String {
            switch self {
            case .noProcess: "no DeviceHub process"
            case let .notFound(query): "not found: \(query)"
            case .notTrusted: "not trusted for accessibility"
            case let .pressFailed(query, code): "pressed \(query): \(code)"
            }
        }
    }

    /// The first element whose description or help is exactly `query` ("Partially Open", "Rotate Right").
    public static func match(_ query: String, in elements: [Element]) -> Element? {
        elements.first { $0.description == query || $0.help == query }
    }

    /// `dump`'s lines: each button's description, help and frame.
    public static func dumpLines(_ elements: [Element]) -> [String] {
        elements.filter { $0.role == "AXButton" }.map {
            "\($0.description) | \($0.help) | \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))"
        }
    }

    /// The first node, parents before children, that `matches`, and how many were read to find it. It reads no further: each
    /// read asks Device Hub a question. 35 elements take about 0.3 s, and took 4.2 s once on a busy Mac (#531).
    static func first<Node>(from node: Node, depth: Int = 0, children: (Node) -> [Node], matches: (Node) -> Bool) -> (hit: Node?, read: Int) {
        if matches(node) { return (node, 1) }
        var read = 1
        guard depth < 40 else { return (nil, read) }
        for child in children(node) {
            let below = first(from: child, depth: depth + 1, children: children, matches: matches)
            read += below.read
            if let hit = below.hit { return (hit, read) }
        }
        return (nil, read)
    }

    #if os(macOS)
    /// Device Hub, asked to be readable. Needs the calling process trusted for accessibility.
    static func application() throws(Failure) -> AXUIElement {
        guard AXIsProcessTrusted() else { throw .notTrusted }
        guard let pid = deviceHubPID() else { throw .noProcess }
        let root = AXUIElementCreateApplication(pid)
        // SwiftUI and Catalyst apps build their accessibility tree only once an assistive client asks.
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        return root
    }

    /// Device Hub's elements, read live.
    public static func elements() throws(Failure) -> (root: AXUIElement, all: [(element: AXUIElement, info: Element)]) {
        let root = try application()
        usleep(treeBuilds)
        var all: [(AXUIElement, Element)] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            all.append((e, Element(role: string(e, kAXRoleAttribute), description: string(e, kAXDescriptionAttribute), help: string(e, kAXHelpAttribute), frame: frame(e))))
            if depth < 40 { children(e).forEach { walk($0, depth + 1) } }
        }
        walk(root, 0)
        return (root, all)
    }

    /// Presses the first element matching `query`.
    public static func press(_ query: String) throws(Failure) { try press(query, log: { _ in }) }

    /// The same, telling `log` each step as it ends.
    package static func press(_ query: String, log: (String) -> Void) throws(Failure) {
        let root = try application()
        func find() -> (hit: AXUIElement?, read: Int) {
            first(from: root, children: children) { string($0, kAXDescriptionAttribute) == query || string($0, kAXHelpAttribute) == query }
        }
        var found = find()
        // Not built yet, perhaps: waiting before every press took 1.5 seconds of each (#793).
        if found.hit == nil {
            usleep(treeBuilds)
            found = find()
        }
        log("\(found.hit == nil ? "no" : "found the") button \(query), \(found.read) elements read")
        guard let hit = found.hit else { throw .notFound(query) }
        let result = AXUIElementPerformAction(hit, kAXPressAction as CFString)
        guard result == .success else { throw .pressFailed(query, code: result.rawValue) }
    }

    /// How long Device Hub gets to build its accessibility tree, in microseconds.
    private static let treeBuilds: UInt32 = 1_500_000

    static func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        AXUIElementCopyAttributeValue(e, name as CFString, &value)
        return value
    }

    static func string(_ e: AXUIElement, _ name: String) -> String { (attribute(e, name) as? String) ?? "" }

    static func children(_ e: AXUIElement) -> [AXUIElement] { (attribute(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }

    static func frame(_ e: AXUIElement) -> CGRect {
        var p = CGPoint.zero, s = CGSize.zero
        if let v = attribute(e, kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
        if let v = attribute(e, kAXSizeAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgSize, &s) }
        return CGRect(origin: p, size: s)
    }

    /// Device Hub's NSRunningApplication reports pid -1, so the process is found by its executable path.
    static func deviceHubPID() -> pid_t? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-f", "DeviceHub.app/Contents/MacOS"]
        let out = Pipe()
        p.standardOutput = out
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return text.split(separator: "\n").compactMap { pid_t($0) }.first
    }
    #endif
}
