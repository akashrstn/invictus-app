import SwiftUI

/// Settings, opened from the gear on Today: the signature card first, then the server address,
/// last synced, app version and Unpair.
struct SettingsView: View {
    let serverAddress: String?
    let lastSynced: Date?
    let version: String
    let clock: SignatureClock?
    var now: Date = Date()
    var onUnpair: () -> Void = {}
    var onDone: (() -> Void)? = nil
    /// The Stage 2 previews row; shown only behind the debug flag.
    var onPreviews: (() -> Void)? = nil
    /// N16: opens the Stuck list.
    var onStuck: (() -> Void)? = nil
    /// N7: what captures do by themselves, and the audit log.
    var onAutonomy: (() -> Void)? = nil
    var onActivity: (() -> Void)? = nil

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot
    @AppStorage(Haptics.enabledKey) private var hapticsOn = true
    @State private var confirmingUnpair = false

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Settings")
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.settings")
                    Spacer()
                    if let onDone {
                        Button("Done", action: onDone)
                            .scaledFont(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                            .accessibilityIdentifier("settings.done")
                    }
                }

                if let clock {
                    SignatureCard(clock: clock, now: now)
                }

                VStack(spacing: 0) {
                    row("Server address", serverAddress ?? "Not paired", id: "settings.server")
                    divider
                    row("Last synced", lastSyncedText, id: "settings.lastSynced")
                    divider
                    row("App version", version, id: "settings.version")
                }
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))

                hapticsRow

                if let onStuck {
                    Button(action: onStuck) {
                        HStack {
                            Text("Stuck list")
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(palette.muted)
                                .accessibilityHidden(true)
                        }
                        .scaledFont(Tokens.Text.md)
                        .padding(.horizontal, Tokens.Space.s4)
                        .frame(minHeight: Tokens.Size.control)
                        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.stuck")
                }

                if onAutonomy != nil || onActivity != nil {
                    VStack(spacing: 0) {
                        if let onAutonomy {
                            linkRow("Autonomy", detail: "What captures do by themselves", id: "settings.autonomy", action: onAutonomy)
                        }
                        if onAutonomy != nil && onActivity != nil { divider }
                        if let onActivity {
                            linkRow("Activity", detail: "Everything done, newest first", id: "settings.activity", action: onActivity)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
                }

                if let onPreviews {
                    Button("Stage 2 previews", action: onPreviews)
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("settings.previews")
                }

                Button("Unpair") { confirmingUnpair = true }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("settings.unpair")

                // Night 10: the gym's progression rule follows UpLift's idea (MIT); the notice is
                // also in ThirdParty/UpLift-LICENSE.txt.
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    Text("Acknowledgements")
                        .font(.system(size: Tokens.Text.sm, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("The gym's progression rule is adapted from UpLift (strength-training) by Daniel Kuhlwein, MIT licence, Copyright (c) 2025 Daniel Kuhlwein.")
                        .font(.system(size: Tokens.Text.sm))
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("settings.acknowledgements")
                }
            }
            .padding(Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
        .confirmationDialog("Unpair this phone?", isPresented: $confirmingUnpair, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { onUnpair() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The token is deleted from this phone. Pairing again needs a new code.")
        }
    }

    private var lastSyncedText: String {
        guard let lastSynced else { return "Not yet" }
        if now.timeIntervalSince(lastSynced) < 60 { return "Just now" }
        return SettingsView.relative.localizedString(for: lastSynced, relativeTo: now)
    }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.unitsStyle = .full
        return formatter
    }()

    /// Haptics on or off for the whole app (Haptics.play reads the same key).
    private var hapticsRow: some View {
        HStack(spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Haptics")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.ink)
                Text("A small tap when something starts, finishes or is undone")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityHidden(true)
            Spacer(minLength: Tokens.Space.s3)
            if isSnapshot {
                Text(hapticsOn ? "On" : "Off")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
            } else {
                Toggle("Haptics", isOn: $hapticsOn)
                    .labelsHidden()
                    .tint(BlockArea.education.fill(palette))
                    .accessibilityIdentifier("settings.haptics")
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s2)
        .frame(minHeight: Tokens.Size.control)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
    }

    private var divider: some View {
        Rectangle()
            .fill(palette.ink.opacity(Tokens.Alpha.rule))
            .frame(height: 1)
            .padding(.leading, Tokens.Space.s4)
    }

    private func linkRow(_ title: String, detail: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.ink)
                    Text(detail)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                }
                Spacer(minLength: Tokens.Space.s3)
                Image(systemName: "chevron.right")
                    .foregroundStyle(palette.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s2)
            .frame(minHeight: Tokens.Size.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func row(_ title: String, _ value: String, id: String) -> some View {
        HStack(spacing: Tokens.Space.s3) {
            Text(title)
                .foregroundStyle(palette.ink)
            Spacer(minLength: Tokens.Space.s3)
            Text(value)
                .foregroundStyle(palette.muted)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier(id)
        }
        .scaledFont(Tokens.Text.md)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.control)
    }
}

/// Days until the app's signature runs out, a 7-day strip and "By Fri 4 Dec".
/// Close to expiry (2 days or fewer) the card is outlined in crimson, never filled.
struct SignatureCard: View {
    let clock: SignatureClock
    let now: Date

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let days = clock.daysLeft(now: now)
        let warning = clock.isWarning(now: now)
        let accent = warning ? Tokens.warningText(scheme) : palette.ink
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                Text("\(days)")
                    .scaledDisplay(Tokens.Text.xxxl, digits: false)
                    .monospacedDigit()
                    .foregroundStyle(accent)
                Text(days == 1 ? "day until the app needs refreshing" : "days until the app needs refreshing")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.ink)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.daysLeft")

            HStack(spacing: Tokens.Space.s1) {
                ForEach(Array(clock.strip(now: now).enumerated()), id: \.offset) { item in
                    Capsule()
                        .fill(item.element ? accent : palette.neutral)
                        .frame(height: 6)
                }
            }
            .accessibilityHidden(true)

            HStack {
                Text(clock.byLabel())
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(palette.muted)
                Spacer()
                if warning {
                    WarningChip(text: "Refresh in SideStore soon")
                }
            }
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
        .overlay {
            if warning {
                RoundedRectangle(cornerRadius: Tokens.Radius.card).stroke(Tokens.warning, lineWidth: 1.5)
            }
        }
    }
}

/// Settings as the app shows it, filled from the app model.
struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showingPreviews = false
    @State private var showingStuck = false
    @State private var showingAutonomy = false
    @State private var showingActivity = false

    private var previewsAction: (() -> Void)? {
        guard model.options.stage2Previews else { return nil }
        return { showingPreviews = true }
    }

    var body: some View {
        SettingsView(serverAddress: model.serverAddress,
                     lastSynced: model.lastSyncedAt,
                     version: AppInfo.version,
                     clock: model.signatureClock,
                     now: Date(),
                     onUnpair: {
                         dismiss()
                         model.unpair()
                     },
                     onDone: { dismiss() },
                     onPreviews: previewsAction,
                     onStuck: { showingStuck = true },
                     onAutonomy: { showingAutonomy = true },
                     onActivity: { showingActivity = true })
            .sheet(isPresented: $showingPreviews) {
                Stage2PreviewsView()
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingStuck) {
                StuckListView(onDone: { showingStuck = false })
                    .environment(model)
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingAutonomy) {
                AutonomyView(onDone: { showingAutonomy = false })
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingActivity) {
                ActivityLogView(onDone: { showingActivity = false })
                    .presentationDragIndicator(.visible)
            }
    }
}
