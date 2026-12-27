import SwiftUI

struct FoliaSettingsFormContent: View {
    @Bindable var preferences: FoliaLyricsPreferences
    var showsModeAndBackgroundPickers = true
    var showsResetButton = true
    var onReset: (() -> Void)? = nil

    var body: some View {
        Section {
            if showsModeAndBackgroundPickers {
                Picker("ui.folia.settings.mode", selection: $preferences.mode) {
                    ForEach(FoliaMode.allCases) { mode in
                        Label("\(mode.title) · \(mode.englishName)", systemImage: mode.systemImage)
                            .tag(mode)
                    }
                }

                Picker("ui.folia.settings.background", selection: $preferences.backgroundStyle) {
                    ForEach(FoliaBackgroundStyle.allCases) { bg in
                        Label(bg.title, systemImage: bg.systemImage)
                            .tag(bg)
                    }
                }
            }

            Picker("ui.folia.settings.intensity", selection: $preferences.animationIntensity) {
                ForEach(FoliaAnimationIntensity.allCases) { level in
                    Text(level.title).tag(level)
                }
            }
        } header: {
            Text("ui.folia.settings.section.stage")
        } footer: {
            if showsModeAndBackgroundPickers {
                Text("\(preferences.mode.description)\n\(preferences.backgroundStyle.description)")
            } else {
                Text(preferences.mode.description)
            }
        }

        Section {
            sliderRow(
                title: L10n.string("ui.folia.settings.font_scale"),
                value: $preferences.fontScale,
                range: FoliaLyricsPreferences.fontScaleRange,
                step: 0.05,
                text: L10n.percent(preferences.fontScale)
            )

            sliderRow(
                title: L10n.string("ui.folia.settings.glow_intensity"),
                value: $preferences.glowIntensity,
                range: FoliaLyricsPreferences.glowIntensityRange,
                step: 0.1,
                text: L10n.percent(preferences.glowIntensity)
            )

            Toggle("ui.folia.settings.serif_typography", isOn: $preferences.prefersSerifTypography)
            if preferences.backgroundStyle == .fluidGeometric {
                Toggle("ui.folia.settings.geometric_particles", isOn: $preferences.showsGeometricParticles)
            } else if preferences.backgroundStyle == .monet {
                Toggle("ui.folia.settings.monet_bg_full", isOn: $preferences.monetBackgroundFullOverlay)
            } else if preferences.backgroundStyle == .nomand {
                Picker("ui.folia.settings.nomand_effect", selection: $preferences.nomandEffect) {
                    ForEach(FoliaNomandEffect.allCases) { effect in
                        Text(effect.title).tag(effect)
                    }
                }
            }
            Toggle("ui.folia.settings.keep_screen_awake", isOn: $preferences.keepsScreenAwake)
        } header: {
            Text("ui.folia.settings.section.appearance")
        }

        Section {
            Toggle("ui.folia.settings.translation_subtitle", isOn: $preferences.showsTranslationSubtitle)
            Toggle("ui.folia.settings.upcoming_subtitle", isOn: $preferences.showsUpcomingSubtitle)
            Toggle("ui.folia.settings.subtitle_glow_backdrop", isOn: $preferences.showsSubtitleGlowBackdrop)
        } header: {
            Text("ui.folia.settings.section.subtitles")
        }

        modeSpecificSection

        if showsResetButton {
            Section {
                Button("ui.folia.settings.reset", role: .destructive) {
                    if let onReset {
                        onReset()
                    } else {
                        preferences.reset()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var modeSpecificSection: some View {
        switch preferences.mode {
        case .luminous:
            Section("ui.folia.mode.luminous") {
                Toggle("ui.folia.settings.luminous_rotation", isOn: $preferences.luminousEnableWordRotation)
            }
        case .partita:
            Section("ui.folia.mode.partita") {
                Toggle("ui.folia.settings.partita_guides", isOn: $preferences.partitaShowsGuideLines)
            }
        case .pendolo:
            Section("ui.folia.mode.pendolo") {
                Toggle("ui.folia.settings.pendolo_clockwork", isOn: $preferences.pendoloShowsClockworkDecor)
                Toggle("ui.folia.settings.pendolo_cover_dial", isOn: $preferences.pendoloShowsCoverInDial)
            }
        case .claddagh:
            Section("ui.folia.mode.claddagh") {
                sliderRow(
                    title: L10n.string("ui.folia.settings.claddagh_tilt"),
                    value: $preferences.claddaghEllipseTiltDegrees,
                    range: FoliaLyricsPreferences.claddaghTiltRange,
                    step: 1,
                    text: "\(Int(preferences.claddaghEllipseTiltDegrees.rounded()))°"
                )
            }
        case .diorama:
            Section("ui.folia.mode.diorama") {
                Toggle("ui.folia.settings.diorama_reflection", isOn: $preferences.dioramaShowsWaterReflection)
                Toggle("ui.folia.settings.diorama_particles", isOn: $preferences.dioramaShowsParticleField)
            }
        case .monet:
            Section("ui.folia.mode.monet") {
                Toggle("ui.folia.settings.monet_mirror", isOn: $preferences.monetMirrorsLayout)
                Toggle("ui.folia.settings.monet_square_portrait", isOn: $preferences.monetUsesSquarePortrait)
                Toggle("ui.folia.settings.monet_line_spectrum", isOn: $preferences.monetUsesLineSpectrum)
            }
        case .cappella:
            Section("ui.folia.mode.cappella") {
                Toggle("ui.folia.settings.cappella_emo", isOn: $preferences.cappellaShowsEmoMessages)
            }
        case .sonnet:
            Section("ui.folia.mode.sonnet") {
                Toggle("ui.folia.settings.sonnet_frame", isOn: $preferences.sonnetShowsOuterFrame)
            }
        case .tempera:
            Section("ui.folia.mode.tempera") {
                Toggle("ui.folia.settings.tempera_high_contrast", isOn: $preferences.temperaHighContrastBlocks)
            }
        case .nebbia:
            Section("ui.folia.mode.nebbia") {
                Picker("ui.folia.settings.nebbia_scene", selection: $preferences.nebbiaScene) {
                    ForEach(FoliaNebbiaScene.allCases) { scene in
                        Text(scene.title).tag(scene)
                    }
                }
            }
        case .metaphor:
            Section("ui.folia.mode.metaphor") {
                Toggle("ui.folia.settings.metaphor_invert", isOn: $preferences.metaphorInvertColors)
            }
        case .hanabi:
            Section("ui.folia.mode.hanabi") {
                Toggle("ui.folia.settings.hanabi_collage", isOn: $preferences.hanabiShowsCollage)
            }
        case .tune:
            Section("ui.folia.mode.tune") {
                Picker("ui.folia.settings.tune_scene", selection: $preferences.tuneScene) {
                    ForEach(FoliaTuneScene.allCases) { scene in
                        Text(scene.title).tag(scene)
                    }
                }
            }
        case .machi:
            Section("ui.folia.mode.machi") {
                Picker("ui.folia.settings.machi_scene", selection: $preferences.machiScene) {
                    ForEach(FoliaMachiScene.allCases) { scene in
                        Text(scene.title).tag(scene)
                    }
                }
            }
        case .fume, .mindscape, .tilt, .still, .miro, .lumiere:
            EmptyView()
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        text: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title, value: text)
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(text)
        }
    }
}
