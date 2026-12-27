import SwiftUI
import PolyCore

struct AppDetailView: View {
    @EnvironmentObject private var model: StoreModel
    @Environment(\.openURL) private var openURL
    let app: CatalogApp

    @State private var options = InstallOptions()
    @State private var showAdvanced = false
    @State private var showSignerSheet = false
    @State private var expandDescription = false

    private var version: AppVersion? { app.latestVersion }
    private var existing: InstalledApp? { model.installed.first(where: { $0.originalID == app.bundleID }) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                factsStrip
                if !app.screenshots.isEmpty { screenshots }
                if !app.description.isEmpty { descriptionCard }
                advancedCard
                Spacer(minLength: 96)
            }
            .padding(.top, 8)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            options.removeExtensions = model.settings.removeExtensions
            options.useMainProfile = model.settings.useMainProfile
            options.increasedMemory = model.settings.increasedMemory
            options.keepOriginalID = model.settings.keepOriginalID
        }
        .confirmationDialog("Install with", isPresented: $showSignerSheet, titleVisibility: .visible) {
            if let picked = model.pickInstallAccount(replacing: existing) {
                Button(poolButtonLabel(picked)) {
                    queueInstall(with: picked)
                }
            }
            ForEach(model.certificates) { cert in
                Button("\(cert.teamName) (\(cert.name))") {
                    model.showToast("Queued \(app.name) with \(cert.name).")
                }
            }
            if let dl = version?.downloadURL, let lcURL = AppSigner.liveContainerInstallURL(for: dl) {
                Button("Open in LiveContainer") { openURL(lcURL) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func poolButtonLabel(_ acct: AppleAccount) -> String {
        if existing != nil {
            return "Update via \(acct.displayName) (keeps Team ID)"
        }
        if model.settings.poolAuto && model.accounts.count > 1 {
            return "Auto Pool → \(acct.displayName)"
        }
        return "Apple ID: \(acct.displayName)"
    }

    private var hero: some View {
        HStack(spacing: 16) {
            AppIconView(urlString: app.iconURL, fallbackName: app.name, size: 96, tintHex: app.tintHex)
            VStack(alignment: .leading, spacing: 6) {
                Text(app.name)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(app.developer.isEmpty ? app.bundleID : app.developer)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.polyMuted)
                    .lineLimit(1)
                Button {
                    if model.accounts.isEmpty && model.certificates.isEmpty {
                        model.showToast("Add an Apple ID or certificate in Options first.", isError: true)
                    } else {
                        showSignerSheet = true
                    }
                } label: {
                    Text(existing == nil ? "Install" : "Update")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.polyButtonInk)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 9)
                        .background(LinearGradient(colors: [.polyButtonHi, .polyButton], startPoint: .top, endPoint: .bottom))
                        .clipShape(Capsule())
                }
                .padding(.top, 2)
            }
            Spacer()
        }
        .padding(.horizontal, 18)
    }

    private var factsStrip: some View {
        HStack(spacing: 0) {
            fact("VERSION", version?.version ?? "—")
            Divider().frame(height: 28).background(Color.polyLine)
            fact("SIZE", version.flatMap { $0.size > 0 ? "\($0.size / 1_000_000) MB" : nil } ?? "—")
            Divider().frame(height: 28).background(Color.polyLine)
            fact("SOURCE", version?.sourceName ?? "—")
        }
        .padding(.vertical, 12)
        .oledCard()
        .padding(.horizontal, 16)
    }

    private func fact(_ key: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(key)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(Color.polyMuted)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
    }

    private var screenshots: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(app.screenshots, id: \.self) { shot in
                    if let url = URL(string: shot) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            default:
                                Color.polyChip
                            }
                        }
                        .frame(width: 190, height: 390)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.polyLine, lineWidth: 0.5)
                        )
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var descriptionCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(app.description)
                .font(.system(size: 14.5))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(expandDescription ? nil : 4)
            Button(expandDescription ? "less" : "more") {
                withAnimation(.easeInOut(duration: 0.2)) { expandDescription.toggle() }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.polyAccent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .oledCard()
        .padding(.horizontal, 16)
    }

    private var advancedCard: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showAdvanced.toggle() }
            } label: {
                HStack {
                    IconBadge(systemName: "slider.horizontal.3", color: Color(hex: "4F6D8A"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Advanced").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        Text(model.settings.poolAuto ? "Auto Pool failover enabled" : "Manual account selection")
                            .font(.system(size: 12.5)).foregroundStyle(Color.polyMuted)
                    }
                    Spacer()
                    Image(systemName: showAdvanced ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.polyMuted)
                }
                .padding(14)
            }
            if showAdvanced {
                Divider().background(Color.polyLine)
                VStack(spacing: 12) {
                    Toggle("Remove extensions", isOn: $options.removeExtensions)
                    Toggle("Use main profile", isOn: $options.useMainProfile)
                        .disabled(options.removeExtensions)
                    Toggle("Increased memory limit", isOn: $options.increasedMemory)
                    TextField("Custom Bundle ID (optional)", text: $options.customBundleID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(Color.polyChip)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    TextField("Rename app (optional)", text: $options.rename)
                        .padding(10)
                        .background(Color.polyChip)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .tint(Color.polyButton)
                .font(.system(size: 14.5))
                .foregroundStyle(.white)
                .padding(14)
            }
        }
        .oledCard()
        .padding(.horizontal, 16)
    }

    private func queueInstall(with account: AppleAccount) {
        let entry = InstalledApp(
            bundleID: existing?.bundleID ?? (options.customBundleID.isEmpty ? "\(app.bundleID).\(account.teamID)" : options.customBundleID),
            originalID: app.bundleID,
            name: options.rename.isEmpty ? app.name : options.rename,
            version: version?.version ?? "1.0",
            team: account.teamID,
            expires: Date().addingTimeInterval(7 * 86_400),
            iconURL: app.iconURL,
            sourceURL: version?.sourceURL ?? "",
            storeKey: app.key,
            increasedMemory: options.increasedMemory,
            options: options
        )
        if let idx = model.installed.firstIndex(where: { $0.bundleID == entry.bundleID }) {
            model.installed[idx] = entry
        } else {
            model.installed.append(entry)
        }
        try? model.storage.saveInstalled(model.installed)
        model.showToast("Assigned \(entry.name) to \(account.displayName).")
        model.log("Pool routed \(entry.name) to team \(account.teamID).")
    }
}
