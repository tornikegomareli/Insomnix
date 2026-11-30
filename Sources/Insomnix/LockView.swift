import Collaboration
import IOKit.ps
import LocalAuthenticationEmbeddedUI
import SpriteKit
import SwiftUI

@Observable
final class LockModel {
    var password = ""
    var isVerifying = false
    var failedAttempts = 0
    var isUnlocking = false
    var clockPulse = 0
    var touchIDView: LAAuthenticationView?
    var submit: () -> Void = {}
    let fullName = NSFullUserName()
    let avatar = CBIdentity(name: NSUserName(), authority: .default())?.image
}

struct LockView: View {
    @Bindable var model: LockModel
    let showsControls: Bool
    @State private var hasAppeared = false
    @State private var nightShift = NightShiftScene()
    @State private var floor: CGImage?
    @FocusState private var isPasswordFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isShown: Bool { hasAppeared && !model.isUnlocking }

    /// The game runs at half rate on battery.
    private var framesPerSecond: Int {
        let source = IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo().takeRetainedValue()).takeUnretainedValue() as String
        return source == kIOPSACPowerValue ? 60 : 30
    }

    var body: some View {
        GeometryReader { proxy in
            // The floor lies below the clock. The game runs in front of the clock
            // and behind the unlock controls.
            ZStack {
                backdrop
                if let floor {
                    // The generated floor of the level, in art pixels.
                    Image(decorative: floor, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .opacity(isShown ? 1 : 0)
                }
                if showsControls {
                    clock(size: (proxy.size.height * 0.125).rounded())
                        .phaseAnimator([1, 1.04, 1], trigger: model.clockPulse) { clock, scale in
                            clock.scaleEffect(scale)
                        } animation: { _ in
                            .spring(response: 0.25, dampingFraction: 0.5)
                        }
                        .modifier(Materialize(isShown: isShown))
                        .foregroundStyle(.white)
                        .padding(.top, proxy.size.height * 0.085)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                if Settings.showsAgents, !reduceMotion {
                    SpriteView(
                        scene: nightShift,
                        preferredFramesPerSecond: framesPerSecond,
                        options: [.allowsTransparency])
                        .allowsHitTesting(false)
                        .focusable(false)
                        .opacity(isShown ? 1 : 0)
                }
                if showsControls {
                    controls
                        .foregroundStyle(.white)
                        .padding(.bottom, proxy.size.height * 0.07)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.25), value: model.isUnlocking)
        .animation(.easeInOut(duration: 0.8), value: floor)
        .onAppear {
            nightShift.hasClock = showsControls
            nightShift.onFloor = { floor = $0 }
            if showsControls {
                nightShift.onTick = { [model] in model.clockPulse += 1 }
            }
            withAnimation(.spring(response: 0.7, dampingFraction: 1).delay(0.1)) {
                hasAppeared = true
            }
        }
        .onChange(of: model.failedAttempts) { nightShift.intruderAlert() }
        .onChange(of: model.password) { _, password in
            if !password.isEmpty { nightShift.someoneIsTyping() }
        }
        .onChange(of: model.isUnlocking) { _, isUnlocking in
            if isUnlocking { nightShift.welcomeBack() }
        }
    }

    // Lighting over the live blur, as on a sheet of frosted glass: light from
    // the top left, dark edges, and fine grain. It reads no files, so the lock
    // cannot stall on a permission prompt.
    private var backdrop: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.1), location: 0),
                    .init(color: .clear, location: 0.55),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing)
            EllipticalGradient(
                colors: [.black.opacity(0.05), .black.opacity(0.5)],
                center: UnitPoint(x: 0.5, y: 0.3),
                endRadiusFraction: 0.8)
            Image(nsImage: Self.grain)
                .resizable(resizingMode: .tile)
                .opacity(0.04)
        }
    }

    private static let grain: NSImage = {
        let side = 256
        let pixels = (0..<side * side).map { _ in UInt8.random(in: 0...255) }
        let image = CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return NSImage(cgImage: image, size: NSSize(width: side, height: side))
    }()

    private func clock(size: CGFloat) -> some View {
        TimelineView(.everyMinute) { timeline in
            VStack(spacing: -size * 0.04) {
                Text(timeline.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: size * 0.15, weight: .semibold, design: .rounded))
                    .opacity(0.9)
                Text(timeline.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .tracking(-size * 0.02)
                    .foregroundStyle(
                        LinearGradient(colors: [.white, .white.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            }
            .shadow(color: .black.opacity(0.25), radius: 20, y: 6)
        }
    }

    private var controls: some View {
        // The password field takes no entrance effect. It arrives with the
        // window fade, so it can hold keyboard focus from the first frame.
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                avatar
                Text(model.fullName)
                    .font(.system(size: 16, weight: .semibold))
            }
            .modifier(Materialize(isShown: isShown))
            passwordField
                .padding(.top, 18)
            Text(model.touchIDView == nil ? "Enter your password to unlock" : "Touch ID or Enter Password")
                .font(.system(size: 12, weight: .medium))
                .opacity(0.6)
                .padding(.top, 14)
                .modifier(Materialize(isShown: isShown))
        }
        // The field can take focus only while its window is key, and the window
        // becomes key after the view appears.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            isPasswordFocused = true
        }
    }

    private var avatar: some View {
        Group {
            if let avatar = model.avatar {
                Image(nsImage: avatar)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: 28))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.15))
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1) }
        .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
    }

    private var passwordField: some View {
        HStack(spacing: 6) {
            SecureField("", text: $model.password, prompt: Text("Enter Password").foregroundStyle(.white.opacity(0.5)))
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .tint(.white)
                .focused($isPasswordFocused)
                .onSubmit { model.submit() }
            ZStack {
                if let touchIDView = model.touchIDView {
                    EmbeddedTouchID(view: touchIDView)
                        .id(ObjectIdentifier(touchIDView))
                        .opacity(model.isVerifying ? 0 : 1)
                }
                ProgressView()
                    .controlSize(.small)
                    .opacity(model.isVerifying ? 1 : 0)
            }
            .frame(width: 32, height: 32)
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .frame(width: 280, height: 44)
        .glassEffect(.regular, in: .capsule)
        .phaseAnimator([0, 10, -10, 6, -6, 0], trigger: model.failedAttempts) { field, offset in
            field.offset(x: offset)
        } animation: { _ in
            .linear(duration: 0.06)
        }
    }
}

// Content arrives from a slight blur and a smaller scale, and leaves the same way.
private struct Materialize: ViewModifier {
    let isShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .scaleEffect(isShown || reduceMotion ? 1 : 0.96)
            .blur(radius: isShown || reduceMotion ? 0 : 10)
    }
}

private struct EmbeddedTouchID: NSViewRepresentable {
    let view: LAAuthenticationView

    func makeNSView(context: Context) -> LAAuthenticationView { view }
    func updateNSView(_ nsView: LAAuthenticationView, context: Context) {}
}
