import SwiftUI
import PolyCore

struct MyAppsView: View {
    @EnvironmentObject private var model: StoreModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    refreshBanner
                    if !model.availableUpdates.isEmpty {
                        SectionHeaderLabel(text: "Updates (\(model.availableUpdates.count))")
                        appCard(model.availableUpdates)
                    }
                    SectionHeaderLabel(text: "Installed (\(model.installed.count))")
                    if model.installed.isEmpty {
                        VStack(spacing: 8) {
                            Text("No apps yet")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("Install from Featured or import existing apps from BariStore in Options.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Color.polyMuted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .padding(.horizontal, 20)
                        .oledCard()
                        .padding(.horizontal, 16)
                    } else {
                        appCard(model.installed)
                    }
                    Spacer(minLength: 96)
                }
            }
            .background(Color.polyBG.ignoresSafeArea())
        }
    }

    private var header: some View {
        HStack {
            Text("My Apps")
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(.white)
            Spacer()
            if !model.accounts.isEmpty {
                QuotaPill(
                    text: model.poolSummary.unlimited ? "∞" : "\(model.poolSummary.totalLeft)/\(model.poolSummary.totalMax) IDs",
                    tone: model.poolSummary.needsAuth > 0 ? .warn : .accent
                )
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private var refreshBanner: some View {
        Button {
            Task { await model.refreshAllApps() }
        } label: {
            HStack(spacing: 12) {
                IconBadge(systemName: "arrow.triangle.2.circlepath", color: Color.polyButton)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Refresh all")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(model.accounts.count > 1 ? "Isolated across \(model.accounts.count) Apple IDs" : "Renew provisioning profiles")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.polyMuted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.polyAccent)
            }
            .padding(14)
            .oledCard(fill: Color.polySoft.opacity(0.65), border: Color.polyAccent.opacity(0.28))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func appCard(_ apps: [InstalledApp]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(apps.enumerated()), id: \.element.id) { idx, app in
                HStack(spacing: 12) {
                    ExpiryRingIcon(app: app, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("v\(app.version) · \(app.team.isEmpty ? "Cert" : app.team)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.polyMuted)
                            .lineLimit(1)
                        let days = Int(ceil(app.daysRemaining))
                        QuotaPill(
                            text: app.isExpired ? "Expired" : "\(days)d left",
                            tone: app.isExpired ? .bad : app.isExpiringSoon ? .warn : .good
                        )
                        .padding(.top, 2)
                    }
                    Spacer()
                    Menu {
                        Button(role: .destructive) {
                            model.removeInstalled(app)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.polyMuted)
                            .frame(width: 32, height: 32)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                if idx < apps.count - 1 {
                    Divider().background(Color.polyLine).padding(.leading, 80)
                }
            }
        }
        .oledCard()
        .padding(.horizontal, 16)
    }
}
