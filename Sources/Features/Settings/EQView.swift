import SwiftUI
import TonearmCore

struct EQView: View {
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss

    @State private var settings = EQSettingsPersistence.load()
    @State private var presets = EQSettingsPersistence.allPresets()
    @State private var presetName = ""
    @ScaledMetric(relativeTo: .body) private var bandSliderHeight: CGFloat = 150

    private var store: EQSettingsStore {
        EQSettingsStore(presets: presets)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    controls
                    bands
                    savePreset
                }
                .padding(18)
            }
            .foregroundStyle(Palette.ink)
            .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("10-band EQ")
            .compactNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    BackChevronButton { dismiss() }
                }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            Toggle("Bypass", isOn: Binding(
                get: { !settings.enabled },
                set: { bypassed in
                    settings.enabled = !bypassed
                    commit(settings)
                }
            ))
            .tint(Palette.accent)
            .padding(.vertical, 8)

            Divider().overlay(Palette.hairline)

            Picker("Preset", selection: Binding(
                get: { settings.activePresetID ?? EQPreset.flat.id },
                set: { presetID in
                    settings = store.applyingPreset(id: presetID, to: settings)
                    commit(settings)
                }
            )) {
                ForEach(presets) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            .pickerStyle(.menu)
            .padding(.vertical, 8)

            if store.isModifiedFromPreset(settings) {
                Text("Modified from preset")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 8)
            }
        }
        .padding(15)
        .glassSurface(cornerRadius: Metrics.glassCornerRadius)
    }

    private var bands: some View {
        GeometryReader { geometry in
            let spacing: CGFloat = 2
            let horizontalPadding: CGFloat = 6
            let available = max(0, geometry.size.width - horizontalPadding * 2)
            let bandCount = CGFloat(EQEngine.bandCount)
            let bandWidth = max(20, (available - spacing * (bandCount - 1)) / bandCount)
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<EQEngine.bandCount, id: \.self) { index in
                    VStack(spacing: 6) {
                        Text(gainLabel(settings.bands[index], compact: bandWidth < 32))
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .frame(width: bandWidth)
                            .frame(minHeight: 14)
                            .monospacedDigit()
                        Slider(value: Binding(
                            get: { Double(settings.bands[index]) },
                            set: { value in
                                settings = store.updatingBand(at: index, to: Float(value), in: settings)
                                commit(settings)
                            }
                        ), in: Double(EQSettingsStore.minGain)...Double(EQSettingsStore.maxGain), step: 0.5)
                        .rotationEffect(.degrees(-90))
                        .frame(width: max(120, bandSliderHeight), height: 24)
                        .frame(width: bandWidth, height: bandSliderHeight)
                        .tint(Palette.accent)
                        .accessibilityLabel(Text(frequencyLabel(EQEngine.bandFrequencies[index]) + " band"))
                        .accessibilityValue(Text(gainLabel(settings.bands[index])))
                        Text(frequencyLabel(EQEngine.bandFrequencies[index]))
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkTertiary)
                            .lineLimit(1)
                            .frame(width: bandWidth)
                    }
                    .frame(width: bandWidth)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, horizontalPadding)
        }
        .frame(height: bandSliderHeight + 64)
        .padding(.vertical, 12)
        .glassSurface(cornerRadius: Metrics.glassCornerRadius)
    }

    private var savePreset: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Preset name", text: $presetName)
                .platformAutocapitalization(.words)
                .padding(.horizontal, Metrics.spacingM)
                .frame(minHeight: Metrics.fieldHeight)
                .background(Palette.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: Metrics.cornerSmall))

            Button {
                guard let preset = store.userPreset(named: presetName, settings: settings) else { return }
                EQSettingsPersistence.saveUserPreset(preset)
                presets = EQSettingsPersistence.allPresets()
                settings.activePresetID = preset.id
                presetName = ""
                commit(settings)
            } label: {
                Label("Save preset", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.primaryAction)
            .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(15)
        .glassSurface(cornerRadius: Metrics.glassCornerRadius)
    }

    private func commit(_ next: EQSettings) {
        settings = store.normalized(next)
        player.updateEQ(settings: settings)
    }

    private func gainLabel(_ gain: Float, compact: Bool = false) -> String {
        guard gain != 0 else { return "0" }
        return String(format: compact ? "%+.0f" : "%+.1f", gain)
    }

    private func frequencyLabel(_ frequency: Double) -> String {
        frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))"
    }
}
