import SwiftUI
import PolyCore

struct OptionsView: View {
    @EnvironmentObject private var model: StoreModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Options")
                        .font(.system(size: 32, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.top, 10)

                    accountPoolTopCard

                    VStack(spacing: 0) {
                        optionsRow("square.stack.3d.up.fill", Color(hex: "EAB308"), "Sources",
                                   value: "\(model.sources.filter(\.enabled).count)") { SourcesView() }
                        rowDivider
                        optionsRow("link", Color(hex: "22C55E"), "Pairing",
                                   value: model.pairingRecord != nil ? "Paired" : "Not paired") { PairingView() }
                        rowDivider
                        optionsRow("checkmark.seal.fill", Color(hex: "A855F7"), "Certificates",
                                   value: model.certificates.isEmpty ? "" : "\(model.certificates.count)") { CertificatesView() }
                        rowDivider
                        optionsRow("slider.horizontal.3", Color(hex: "F97316"), "Install Options") { InstallOptionsView() }
                    }
                    .oledCard()
                    .padding(.horizontal, 16)

                    VStack(spacing: 0) {
                        optionsRow("moon.fill", Color(hex: "6366F1"), "Appearance",
                                   value: model.settings.oledBlack ? "OLED" : model.settings.theme.displayName) { AppearanceView() }
                        rowDivider
                        optionsRow("square.and.arrow.down.fill", Color.polyButton, "Import from BariStore") { ImportBariStoreView() }
                        rowDivider
                        optionsRow("internaldrive.fill", Color(hex: "71717A"), "Storage") { StorageView() }
                    }
                    .oledCard()
                    .padding(.horizontal, 16)

                    VStack(spacing: 0) {
                        optionsRow("doc.text.fill", Color(hex: "06B6D4"), "Diagnostic Log") { LogView() }
                        rowDivider
                        optionsRow("info.circle.fill", Color.polyButton, "About", value: "2.0.0") { AboutView() }
                    }
                    .oledCard()
                    .padding(.horizontal, 16)

                    Text("MIT Licence · Native Swift/ObjC · Zero tracking")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.polyMuted)
                        .padding(.horizontal, 26)
                        .padding(.top, 2)

                    Spacer(minLength: 96)
                }
            }
            .background(Color.polyBG.ignoresSafeArea())
        }
    }

    private var accountPoolTopCard: some View {
        let s = model.poolSummary
        let title: String
        let sub: String
        if model.accounts.isEmpty {
            title = "Apple ID Pool"
            sub = "Not signed in"
        } else if model.accounts.count == 1, let first = model.activeAccount {
            title = first.displayName
            sub = first.subtitle
        } else {
            title = "Apple ID Pool"
            let quotaText = s.unlimited ? "Paid team" : "\(s.totalLeft)/\(s.totalMax) App IDs free"
            sub = "\(s.accountCount) accounts · \(quotaText)\(s.needsAuth > 0 ? " · \(s.needsAuth) need auth" : "")"
        }

        return NavigationLink(destination: AccountPoolView()) {
            HStack(spacing: 14) {
                Circle()
                    .fill(LinearGradient(colors: [.polyAccent, Color(hex: "0EA5E9")], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 54, height: 54)
                    .overlay {
                        if model.accounts.isEmpty {
                            Image(systemName: "person.fill").foregroundStyle(Color.polyButtonInk).font(.system(size: 22, weight: .bold))
                        } else {
                            Text(String(title.prefix(2)).uppercased())
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(Color.polyButtonInk)
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(sub).font(.system(size: 13)).foregroundStyle(Color.polyMuted).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.polyMuted)
            }
            .padding(14)
            .oledCard()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private var rowDivider: some View {
        Divider().background(Color.polyLine).padding(.leading, 56)
    }

    private func optionsRow<Dest: View>(
        _ icon: String,
        _ color: Color,
        _ title: String,
        value: String = "",
        @ViewBuilder destination: () -> Dest
    ) -> some View {
        NavigationLink(destination: destination()) {
            HStack(spacing: 12) {
                IconBadge(systemName: icon, color: color)
                Text(title).font(.system(size: 16)).foregroundStyle(.white)
                Spacer()
                if !value.isEmpty {
                    Text(value).font(.system(size: 14.5)).foregroundStyle(Color.polyMuted)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.polyMuted.opacity(0.75))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
    }
}
