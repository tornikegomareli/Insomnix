import LocalAuthenticationEmbeddedUI
import SwiftUI

@Observable
final class LockModel {
    var password = ""
    var isVerifying = false
    var failedAttempts = 0
    var touchIDView: LAAuthenticationView?
    var submit: () -> Void = {}
}

struct LockView: View {
    @Bindable var model: LockModel
    let showsControls: Bool
    @FocusState private var isPasswordFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
            if showsControls {
                VStack {
                    clock
                    Spacer()
                    controls
                }
                .padding(.top, 96)
                .padding(.bottom, 88)
            }
        }
        .ignoresSafeArea()
        .foregroundStyle(.white)
    }

    private var clock: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(spacing: 2) {
                Text(timeline.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.system(size: 22, weight: .semibold))
                    .opacity(0.85)
                Text(timeline.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: 116, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            if let touchIDView = model.touchIDView {
                EmbeddedTouchID(view: touchIDView)
                    .id(ObjectIdentifier(touchIDView))
                    .fixedSize()
            }
            HStack(spacing: 8) {
                SecureField("", text: $model.password, prompt: Text("Enter Password").foregroundStyle(.white.opacity(0.55)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($isPasswordFocused)
                    .onSubmit { model.submit() }
                ProgressView()
                    .controlSize(.small)
                    .opacity(model.isVerifying ? 1 : 0)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(width: 240, height: 36)
            .glassEffect(.regular, in: .capsule)
            .phaseAnimator([0, 10, -10, 6, -6, 0], trigger: model.failedAttempts) { field, offset in
                field.offset(x: offset)
            } animation: { _ in
                .linear(duration: 0.06)
            }
            Text(model.touchIDView == nil ? "Enter your password to unlock" : "Touch ID or enter your password")
                .font(.system(size: 12, weight: .medium))
                .opacity(0.6)
        }
        .onAppear { isPasswordFocused = true }
    }
}

private struct EmbeddedTouchID: NSViewRepresentable {
    let view: LAAuthenticationView

    func makeNSView(context: Context) -> LAAuthenticationView { view }
    func updateNSView(_ nsView: LAAuthenticationView, context: Context) {}
}
