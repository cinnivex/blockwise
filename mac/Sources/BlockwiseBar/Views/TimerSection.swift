import BlockwiseCore
import SwiftUI

struct TimerSection: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Group {
            if let category = store.shownCategory {
                active(category)
            } else {
                idle
            }
        }
        .padding(16)
    }

    // MARK: Running or paused

    private func active(_ category: CategoryRef) -> some View {
        let isPaused = store.paused != nil
        let mode = store.running?.entry.mode ?? store.paused?.mode ?? .stopwatch
        return VStack(spacing: 12) {
            Text(category.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Theme.color(hex: category.color)))

            Text(TimeFormat.clock(store.displaySeconds))
                .font(.system(size: 44, weight: .medium, design: .rounded))
                .monospacedDigit()
                .accessibilityLabel("\(isPaused ? "Paused at" : mode == .countdown ? "Time left" : "Elapsed") \(TimeFormat.clock(store.displaySeconds))")

            Text(isPaused ? "Paused · this time is saved" : mode == .countdown ? "Countdown · time left" : "Stopwatch")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let progress = store.progress {
                ProgressView(value: progress)
                    .tint(Theme.color(hex: category.color))
                    .frame(maxWidth: 220)
            }

            HStack(spacing: 10) {
                if isPaused {
                    Button("Resume") { Task { await store.resume() } }
                        .buttonStyle(PillButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                    Button("Done") { store.dismissPaused() }
                        .buttonStyle(PillButtonStyle())
                } else {
                    Button("Pause") { Task { await store.pause() } }
                        .buttonStyle(PillButtonStyle())
                    Button("Stop") { Task { await store.stop() } }
                        .buttonStyle(PillButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .disabled(store.busy)

            errorText
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Idle

    @ViewBuilder
    private var idle: some View {
        if store.categories.isEmpty {
            VStack(spacing: 10) {
                Text("Start your first block")
                    .font(.system(size: 16, weight: .medium, design: .serif))
                Text("Create a category for something you work on, like “Studying” or “Deep work”.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Create a category") { store.openSite("categories") }
                    .buttonStyle(PillButtonStyle(prominent: true))
                Button("Refresh") { Task { await store.refresh() } }
                    .buttonStyle(.link)
                    .font(.callout)
                errorText
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("What are you working on?")
                    .font(.system(size: 13, weight: .medium))

                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(store.categories) { category in
                            categoryButton(category)
                        }
                    }
                }
                .frame(maxHeight: store.categories.count > 8 ? 160 : nil)

                Picker("Mode", selection: $store.mode) {
                    Text("Stopwatch").tag(TimerMode.stopwatch)
                    Text("Countdown").tag(TimerMode.countdown)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if store.mode == .countdown { countdownPicker }

                Button {
                    Task { await store.startSelected() }
                } label: {
                    Text(store.busy ? "Starting…" : "Start")
                }
                .buttonStyle(PillButtonStyle(prominent: true, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .disabled(store.busy || store.selectedCategoryID == nil)

                errorText
            }
        }
    }

    private func categoryButton(_ category: BlockwiseCore.Category) -> some View {
        let selected = store.selectedCategoryID == category.id
        return Button {
            store.selectedCategoryID = category.id
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Theme.color(hex: category.color))
                    .frame(width: 12, height: 12)
                Text(category.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.subtleFill : Color.clear))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? Color.primary.opacity(0.7) : Theme.border, lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var countdownPicker: some View {
        HStack(spacing: 6) {
            ForEach([15, 25, 50], id: \.self) { minutes in
                chip("\(minutes)m", selected: !store.useCustomMinutes && store.presetMinutes == minutes) {
                    store.presetMinutes = minutes
                    store.useCustomMinutes = false
                }
            }
            chip("Custom", selected: store.useCustomMinutes) { store.useCustomMinutes = true }
            if store.useCustomMinutes {
                Stepper(value: $store.customMinutes, in: 1...720, step: 5) {
                    Text("\(store.customMinutes)m").monospacedDigit().font(.system(size: 12))
                }
                .fixedSize()
            }
        }
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? Theme.subtleFill : Color.clear))
                .overlay(Capsule().strokeBorder(selected ? Color.primary.opacity(0.7) : Theme.border))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var errorText: some View {
        if let error = store.error {
            Text(error)
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
