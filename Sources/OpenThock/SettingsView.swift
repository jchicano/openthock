import Combine
import SwiftUI
import OpenThockCore

struct SettingsView: View {
    @ObservedObject var state: AppState

    private let permissionTimer = Timer
        .publish(every: 2, on: .main, in: .common)
        .autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !state.hasAccessibility {
                        permissionCard
                    }
                    soundSection
                    behaviorSection
                    generalSection
                    footer
                }
                .padding(22)
            }
        }
        .frame(width: 660, height: 780)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { state.refreshPermission() }
        .onReceive(permissionTimer) { _ in
            state.refreshPermission()
        }
        .alert(
            "Could not import pack",
            isPresented: Binding(
                get: { state.importError != nil },
                set: { if !$0 { state.importError = nil } }
            )
        ) {
            Button("OK") { state.importError = nil }
        } message: {
            Text(state.importError ?? "")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "keyboard")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 50, height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 3) {
                Text("OpenThock")
                    .font(.system(size: 20, weight: .semibold))
                Text(state.isEnabled
                     ? "Active · \(state.currentPack.name)"
                     : "Paused")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: $state.isEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .help(state.isEnabled ? "Pause keyboard sounds" : "Enable keyboard sounds")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
    }

    // MARK: - Permission

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Accessibility access required")
                    .font(.system(size: 13, weight: .semibold))
            }

            Text("""
            macOS blocks apps from hearing global keystrokes until you allow \
            OpenThock in System Settings → Privacy & Security → \
            Accessibility. The app only reads key codes to choose a sound. \
            It never stores, logs or sends what you type.
            """)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button("Grant Access") {
                    state.requestAccessibility()
                }
                .buttonStyle(.borderedProminent)

                Button("Open System Settings") {
                    state.openAccessibilitySettings()
                }

                Spacer()
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.orange.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - Sound

    private var soundSection: some View {
        section(
            "Sound",
            subtitle: "16 built-in packs are synthesized on your Mac. Import your own recordings for everything else."
        ) {
            HStack(spacing: 8) {
                Text("\(SoundCatalog.builtInPacks.count) built-in · \(state.customPacks.count) imported")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Import Pack…") {
                    state.importPack()
                }
                .controlSize(.small)

                Button("Reveal Folder") {
                    state.revealPacksFolder()
                }
                .controlSize(.small)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(state.allPacks) { pack in
                    PackRow(
                        pack: pack,
                        selected: pack.id == state.selectedPackID,
                        onSelect: {
                            state.selectPack(id: pack.id, preview: true)
                        },
                        onPreview: {
                            state.preview(pack)
                        },
                        onDelete: pack.isCustom
                            ? { state.deletePack(pack) }
                            : nil
                    )
                }
            }

            Divider()
                .padding(.vertical, 4)

            HStack(spacing: 12) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Slider(value: $state.volume, in: 0...1)

                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Text("\(Int(state.volume * 100))%")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }
        }
    }

    // MARK: - Behaviour

    private var behaviorSection: some View {
        section("Keystroke") {
            ToggleRow(
                title: "Pitch variation",
                subtitle: "Randomly pick between three slightly detuned samples.",
                isOn: $state.pitchVariation
            )
            Divider()
            ToggleRow(
                title: "Expressive typing",
                subtitle: "Use soft, medium, hard and slam samples based on typing speed. Affects tiered packs.",
                isOn: $state.expressiveTyping
            )
            Divider()
            ToggleRow(
                title: "Spatial audio",
                subtitle: "Slightly pan and vary each keystroke for a wider sound.",
                isOn: $state.spatialAudio
            )
            Divider()
            ToggleRow(
                title: "Key-up sound",
                subtitle: "Play a softer sound when a key is released.",
                isOn: $state.playKeyUp
            )
            Divider()
            ToggleRow(
                title: "Modifier keys",
                subtitle: "Play sounds for Shift, Control, Option, Command and Caps Lock.",
                isOn: $state.playModifiers
            )
        }
    }

    // MARK: - General

    private var generalSection: some View {
        section("General") {
            ToggleRow(
                title: "Launch at login",
                subtitle: "Start OpenThock silently when you log in.",
                isOn: $state.launchAtLogin
            )

            if let error = state.loginItemError {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keystrokes today")
                        .font(.system(size: 13))
                    Text("Counted locally. Reset at midnight.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(state.keysToday.formatted())
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Accessibility")
                        .font(.system(size: 13))
                    Text(state.hasAccessibility
                         ? "Granted. OpenThock can hear keystrokes."
                         : "Not granted yet.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Circle()
                    .fill(state.hasAccessibility ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Text("v1.1 · Native macOS · No typing data leaves your Mac")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            Spacer()

            Button("Quit") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.link)
            .font(.system(size: 11))
        }
        .padding(.top, 2)
    }

    // MARK: - Building blocks

    private func section<Content: View>(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.8)

                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            content()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct PackRow: View {
    let pack: SoundPack
    let selected: Bool
    let onSelect: () -> Void
    let onPreview: () -> Void
    let onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(pack.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)

                        if pack.isCustom {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .help("Imported pack")
                        }
                    }

                    HStack(spacing: 6) {
                        Text(pack.family.label)
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(familyColor.opacity(0.16)))
                            .foregroundStyle(familyColor)

                        Text(pack.blurb)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onPreview) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Preview \(pack.name)")

            if let onDelete, selected {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Delete imported pack")
            }

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color.accentColor)
                .opacity(selected ? 1 : 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(selected
                      ? Color.accentColor.opacity(0.12)
                      : Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(selected
                        ? Color.accentColor.opacity(0.55)
                        : Color.clear,
                        lineWidth: 1)
        )
        .contextMenu {
            if let onDelete {
                Button("Delete Imported Pack", role: .destructive, action: onDelete)
            }
        }
    }

    private var familyColor: Color {
        switch pack.family {
        case .linear: return .blue
        case .tactile: return .orange
        case .clicky: return .pink
        case .topre: return .purple
        case .buckling: return .green
        }
    }
}

private struct ToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}
