public import SwiftUI
import Foundation

/// One named choice on an ``OuroRing``. Values must be unique within the ring.
public struct OuroRingOption<Value: Hashable>: Identifiable {
    public let label: String
    public let value: Value
    public var id: Value { value }

    public init(_ label: String, value: Value) {
        OuroAccessibleName.check(label, as: "OuroRingOption's label")
        self.label = label
        self.value = value
    }
}

/// A preview of core's Turn rule: drag or flick the ring, or tap a position to bring it to the top.
/// The numbers on the ring correspond to the named choices below it, which can also be tapped. Arrow keys and
/// VoiceOver's adjustable action move one choice at a time. The binding is updated as choices
/// pass the top; an empty list leaves it unchanged. An external selection not in the list shows no selection.
///
/// ```swift
/// OuroRing("Size", selection: $size, options: [
///     OuroRingOption("Small", value: Size.small),
///     OuroRingOption("Medium", value: Size.medium),
///     OuroRingOption("Large", value: Size.large),
/// ])
/// ```
public struct OuroRing<Value: Hashable>: View {
    private let label: String
    @Binding private var selection: Value
    private let options: [OuroRingOption<Value>]
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var rotation = 0.0
    @State private var turning: OuroTurn.Turning?
    @State private var motion: Task<Void, Never>?
    @GestureState private var touching = false

    public init(_ label: String, selection: Binding<Value>, options: [OuroRingOption<Value>]) {
        OuroAccessibleName.check(label, as: "OuroRing's label")
        self.label = label
        self._selection = selection
        self.options = options
    }

    private var selectedIndex: Int? { options.firstIndex { $0.value == selection } }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    public var body: some View {
        let palette = OuroTabsPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        return VStack(spacing: 8) {
            Text(label).font(.headline).foregroundStyle(Color(palette.selected))
            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)
                let radius = max(0, side / 2 - 22)
                ZStack {
                    Circle()
                        .stroke(Color(palette.line), lineWidth: 2)
                        .frame(width: radius * 2, height: radius * 2)
                    ForEach(Array(options.enumerated()), id: \.element.id) { index, _ in
                        let point = OuroTurn.place(index: index, count: options.count)
                        let radians = rotation * .pi / 180
                        let x = point.x * cos(radians) - point.y * sin(radians)
                        let y = point.x * sin(radians) + point.y * cos(radians)
                        Text("\(index + 1)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(palette.selected))
                            .frame(minWidth: 28, minHeight: 28)
                            .background(Circle().fill(Color(palette.surface)))
                            .overlay(Circle().stroke(Color(palette.line), lineWidth: index == selectedIndex ? 3 : 1))
                            .offset(x: CGFloat(x) * radius, y: CGFloat(y) * radius)
                    }
                    Text(selectedIndex.map { options[$0].label } ?? "—")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color(palette.selected))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: max(0, radius * 1.4))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(drag(in: geometry.size), including: isEnabled && !options.isEmpty ? .all : .none)
            }
            .frame(height: 240)
            .frame(maxWidth: .infinity)
            legend(palette)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(selectedIndex.map { options[$0].label } ?? "No selection"))
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment: move(1)
            case .decrement: move(-1)
            @unknown default: break
            }
        }
        .focusable(isEnabled && !options.isEmpty)
        .onKeyPress(.upArrow) { guard isEnabled, !options.isEmpty else { return .ignored }; move(1); return .handled }
        .onKeyPress(.downArrow) { guard isEnabled, !options.isEmpty else { return .ignored }; move(-1); return .handled }
        .onKeyPress(.rightArrow) { guard isEnabled, !options.isEmpty else { return .ignored }; move(1); return .handled }
        .onKeyPress(.leftArrow) { guard isEnabled, !options.isEmpty else { return .ignored }; move(-1); return .handled }
        .onAppear { synchronize() }
        .onChange(of: selection) { _, value in
            guard !options.isEmpty, options[OuroTurn.onTop(rotation: rotation, count: options.count)].value != value else { return }
            synchronize()
        }
        .onChange(of: options.map(\.value)) { _, _ in synchronize() }
        .onChange(of: touching) { _, active in
            if !active, turning != nil {
                turning = nil
                settle(to: options.isEmpty ? rotation : OuroTurn.nearestStop(rotation: rotation, count: options.count))
            }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced, motion != nil { synchronize() }
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled { turning = nil; synchronize() }
        }
        .onDisappear { motion?.cancel(); motion = nil; turning = nil }
    }

    private func legend(_ palette: OuroTabsPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1).").fontWeight(.semibold)
                    Text(option.label)
                }
                .foregroundStyle(Color(palette.selected))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard isEnabled else { return }
                    turning = nil
                    settle(to: OuroTurn.stopFor(index: index, rotation: rotation, count: options.count))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard isEnabled, !options.isEmpty else { return }
                let angle = OuroTurn.angleOf(x: Double(value.location.x - size.width / 2), y: Double(value.location.y - size.height / 2))
                if let current = turning {
                    let next = OuroTurn.follow(current, angle: angle, at: now)
                    turning = next
                    setRotation(next.rotation)
                } else {
                    motion?.cancel()
                    motion = nil
                    turning = OuroTurn.grab(rotation: rotation, angle: angle, at: now)
                }
            }
            .onEnded { value in
                guard let current = turning, !options.isEmpty else { return }
                turning = nil
                let distance = hypot(value.translation.width, value.translation.height)
                if distance < OuroTurn.tapWithin {
                    let angle = OuroTurn.angleOf(x: Double(value.location.x - size.width / 2), y: Double(value.location.y - size.height / 2))
                    let index = OuroTurn.under(angle: angle, rotation: rotation, count: options.count)
                    settle(to: OuroTurn.stopFor(index: index, rotation: rotation, count: options.count))
                } else {
                    let result = OuroTurn.release(current, at: now, count: options.count, reduced: reduceMotion)
                    coast(current, duration: result.coastFor, stopsAt: result.stopsAt, rest: result.rest)
                }
            }
    }

    private func move(_ step: Int) {
        guard !options.isEmpty else { return }
        turning = nil
        let index = ((selectedIndex ?? OuroTurn.onTop(rotation: rotation, count: options.count)) + step + options.count) % options.count
        motion?.cancel()
        motion = nil
        setRotation(OuroTurn.stopFor(index: index, rotation: rotation, count: options.count))
    }

    private func synchronize() {
        motion?.cancel()
        motion = nil
        turning = nil
        guard let index = selectedIndex, !options.isEmpty else { return }
        rotation = OuroTurn.stopFor(index: index, rotation: rotation, count: options.count)
    }

    private func setRotation(_ next: Double) {
        guard !options.isEmpty else { rotation = next; return }
        let oldStop = Int((rotation * Double(options.count) / 360).rounded())
        let newStop = Int((next * Double(options.count) / 360).rounded())
        rotation = next
        if oldStop != newStop {
            for _ in 0..<abs(newStop - oldStop) { OuroHaptics.play(.selected) }
        }
        let index = OuroTurn.onTop(rotation: next, count: options.count)
        if selection != options[index].value { selection = options[index].value }
    }

    private func coast(_ current: OuroTurn.Turning, duration: Double, stopsAt: Double, rest: Double) {
        motion?.cancel()
        guard duration > 0 else { settle(to: rest); return }
        motion = Task { @MainActor in
            let start = now
            while !Task.isCancelled {
                let elapsed = now - start
                if elapsed >= duration { break }
                setRotation(OuroTurn.coast(current, time: elapsed))
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled else { return }
            setRotation(stopsAt)
            settle(to: rest)
        }
    }

    private func settle(to target: Double) {
        motion?.cancel()
        let start = rotation
        let reduced = reduceMotion
        motion = Task { @MainActor in
            let began = now
            // Sample the Turn spring so a new touch can pick up the actual position, not an animation's target.
            let duration = reduced ? OuroTurn.reducedFor : 1.4
            while !Task.isCancelled {
                let elapsed = now - began
                if elapsed >= duration { break }
                let fraction: Double
                if reduced {
                    let t = elapsed / duration
                    fraction = t * t * (3 - 2 * t)
                } else {
                    let damping = OuroTurn.springDamping
                    let omega = 2 * Double.pi / OuroTurn.springResponse
                    let damped = omega * sqrt(1 - damping * damping)
                    fraction = 1 - exp(-damping * omega * elapsed) * (cos(damped * elapsed) + damping * omega / damped * sin(damped * elapsed))
                }
                setRotation(start + (target - start) * fraction)
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled else { return }
            setRotation(target)
            motion = nil
        }
    }
}
