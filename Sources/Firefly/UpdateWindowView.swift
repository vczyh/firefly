import AppKit
import SwiftUI
import FireflyCore

struct UpdateWindowView: View {
    @ObservedObject var updates: UpdateCoordinator
    let close: () -> Void
    private let installability = UpdateInstaller.evaluateInstallability(bundleURL: Bundle.main.bundleURL)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 12) {
                if let release = updates.availableRelease {
                    Text("What's New").font(.headline)
                    FireflyCard {
                        ScrollView {
                            Text(notes(release.body)).font(.body).lineSpacing(3).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(13)
                        }.frame(maxHeight: .infinity)
                    }
                } else {
                    UpdateSourceSummary(preferences: updates.preferences)
                    Spacer(minLength: 0)
                }
                progress
                if updates.availableRelease != nil {
                    Label(installability.explanation, systemImage: "info.circle")
                        .labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.padding(.horizontal, 20).padding(.vertical, 16)
            Divider()
            actions.padding(.horizontal, 16).padding(.vertical, 12)
                .background(.bar)
        }
        .frame(width: 480, height: 460)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        let release = updates.availableRelease
        return HStack(spacing: 14) {
            FireflyEmblemView(awake: true, size: 56)
            VStack(alignment: .leading, spacing: 5) {
                Text(release.map { "Firefly \($0.tag_name) Is Available" } ?? "Software Update")
                    .font(.title3.bold()).lineLimit(2)
                if let release {
                    HStack(spacing: 6) {
                        versionPill(AppMetadata.currentVersion, highlight: false)
                        Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                        versionPill(release.tag_name, highlight: true)
                    }
                    if let date = release.publishedAt {
                        Text(date.formatted(date: .long, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Firefly \(AppMetadata.currentVersion) (Build \(AppMetadata.buildNumber))").font(.callout)
                    Text(headerStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.vertical, 18).frame(maxWidth: .infinity, minHeight: 100)
        .background {
            ZStack {
                LinearGradient(colors: [FireflyTheme.amber.opacity(0.14), FireflyTheme.moon.opacity(0.06)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                FireflyHorizon(awake: release != nil)
            }
        }.overlay(alignment: .bottom) { Divider() }
    }

    private var headerStatus: String {
        if case .failed = updates.state { return "The update check could not finish." }
        return updates.statusMessage
    }

    private func versionPill(_ text: String, highlight: Bool) -> some View {
        Text(text).font(.caption.weight(.semibold)).monospacedDigit()
            .foregroundStyle(highlight ? FireflyTheme.amberText : Color.secondary)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(highlight ? FireflyTheme.amber.opacity(0.18) : FireflyTheme.card, in: Capsule())
    }

    private func notes(_ body: String?) -> AttributedString {
        guard let body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return AttributedString("No release notes provided.")
        }
        return (try? AttributedString(markdown: body, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(body)
    }

    @ViewBuilder private var progress: some View {
        switch updates.state {
        case .downloading(_, let value):
            VStack(spacing: 6) {
                HStack {
                    Text("Downloading update…")
                    Spacer()
                    Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }.font(.caption.weight(.medium))
                ProgressView(value: value).tint(FireflyTheme.gold)
                    .animation(.linear(duration: 0.15), value: value)
            }
        case .checking, .verifying, .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(updates.statusMessage).font(.callout)
            }
        case .readyToInstall:
            Label("Ready to install", systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.green)
        case .failed(let message):
            ScrollView { FireflyErrorBanner(message: message) }.fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: 90, alignment: .top)
        default: EmptyView()
        }
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                releaseLinks
                Spacer(minLength: 4)
                updateButtons
            }
            VStack(alignment: .trailing, spacing: 6) {
                releaseLinks.frame(maxWidth: .infinity, alignment: .leading)
                updateButtons
            }
        }
    }

    @ViewBuilder private var releaseLinks: some View {
        if let release = updates.availableRelease {
            HStack(spacing: 4) {
                Button { updates.skipVersion(release.tag_name) } label: {
                    Text("Skip Version").padding(.horizontal, 6).frame(minHeight: 30)
                }.disabled(updates.isBusy)
                Link(destination: release.html_url) {
                    Label("GitHub", systemImage: "arrow.up.right.square")
                        .padding(.horizontal, 6).frame(minHeight: 30)
                }.help("View release on GitHub").accessibilityLabel("View release on GitHub")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .buttonStyle(FireflyButtonStyle())
            .fixedSize()
        }
    }

    private var updateButtons: some View {
        HStack(spacing: 8) {
            FireflySecondaryButton(title: "Later", action: close).keyboardShortcut(.cancelAction)
            if let release = updates.availableRelease {
                if case .readyToInstall(let app, _) = updates.state {
                    let reveal = { NSWorkspace.shared.activateFileViewerSelecting([app]) }
                    if case .supported(let target) = installability {
                        FireflySecondaryButton(title: "Reveal in Finder", action: reveal)
                        FireflyPrimaryButton(title: "Install & Relaunch") {
                            updates.installAndRelaunch(stagedAppURL: app, targetAppURL: target)
                        }
                    } else { FireflyPrimaryButton(title: "Reveal in Finder", action: reveal) }
                } else {
                    let title = if case .supported = installability { "Download & Install" } else { "Download Update" }
                    FireflyPrimaryButton(title: title) { Task { await updates.downloadAndStage(release: release) } }
                        .disabled(updates.isBusy)
                }
            } else {
                FireflyPrimaryButton(title: "Check Now") {
                    Task { await updates.checkForUpdates(userInitiated: true) }
                }.disabled(updates.isBusy)
            }
        }
    }
}

private struct UpdateSourceSummary: View {
    @ObservedObject var preferences: PreferencesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Update Source").font(.headline)
            FireflyCard {
                VStack(spacing: 0) {
                    row("Repository", value: AppMetadata.githubRepository)
                    Divider().padding(.leading, 12)
                    row("Release channel", value: preferences.includePrereleases ? "Including pre-releases" : "Stable releases")
                    Divider().padding(.leading, 12)
                    row("Last checked", value: preferences.lastUpdateCheckDate?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                }
            }
        }
    }

    private func row(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(1).truncationMode(.middle)
        }.font(.callout).padding(12)
    }
}
