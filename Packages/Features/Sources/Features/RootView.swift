import DesignSystem
import Foundation
import SwiftUI

/// The app's root view. On first launch the onboarding flow covers it until it's finished or
/// skipped (UI tests pass `-skipOnboarding`, or `-onboarding` to see it).
public struct RootView: View {
    @AppStorage(OnboardingStore.completedKey) private var hasOnboarded = false
    @State private var lock = AppLockModel.standard()
    /// Delete all data takes the app down while it deletes (#286).
    @State private var eraser = DataEraser()
    @Environment(\.scenePhase) private var scenePhase
    private let skipsOnboarding = ProcessInfo.processInfo.arguments.contains("-skipOnboarding")

    public init() {}

    private var showsOnboarding: Binding<Bool> {
        Binding(
            get: { !hasOnboarded && !skipsOnboarding },
            set: { isShown in
                if !isShown {
                    hasOnboarded = true
                }
            },
        )
    }

    public var body: some View {
        Group {
            if eraser.isErasing {
                ErasingView()
            } else {
                AppShellView()
            }
        }
        .overlay(alignment: .top) {
            if let outcome = eraser.outcome, !eraser.isErasing {
                ErasedNotice(outcome: outcome) { eraser.outcome = nil }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .environment(eraser)
        .environment(lock)
        .onboardingCover(isPresented: showsOnboarding) {
            OnboardingFlow { hasOnboarded = true }
        }
        .appLockWindow(lock)
        // Plum everywhere, onboarding included: nothing in the app is system blue.
        .tint(Palette.brand.color)
        .onChange(of: scenePhase) { _, phase in
            lock.scenePhaseChanged(to: phase)
            // Leaving the app with photos still to look through: ask iOS to carry on while charging.
            if phase == .background {
                MemoryScanBackground.scheduleIfNeeded()
            }
        }
    }
}

#if os(iOS)
    private extension View {
        func onboardingCover(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
            fullScreenCover(isPresented: isPresented, content: content)
        }
    }

#else
    private extension View {
        /// macOS (package tests only) has no full-screen cover; a sheet will do.
        func onboardingCover(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
            sheet(isPresented: isPresented, content: content)
        }
    }
#endif

#Preview {
    RootView()
}
