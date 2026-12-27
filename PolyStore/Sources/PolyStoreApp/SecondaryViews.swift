import SwiftUI
import UniformTypeIdentifiers
import PolyCore
import PolyObjC

// MARK: - Sources

struct SourcesView: View {
    @EnvironmentObject private var model: StoreModel
    @State private var newURL = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    TextField("https://example.com/apps.json", text: $newURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .oledCard(cornerRadius: 14)
                    Button("Add") {
                        let url = newURL; newURL = ""
                        Task { await model.addSource(urlString: url) }
                    }
                    .buttonStyle(PolyButtonStyle(variant: .primary))
                    .frame(width: 80)
                }
                .padding(.horizontal, 16)

                VStack(spacing: 0) {
                    ForEach(Array(model.sources.enumerated()), id: \.element.id) { idx, src in
                        HStack(spacing: 12) {
                            IconBadge(systemName: "square.stack.3d.up.fill", color: Color(hex: src.tintHex))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(src.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(src.lastError ?? src.url)
                                    .font(.system(size: 12))
                                    .foregroundStyle(src.lastError != nil ? Color.polyBad : Color.polyMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button { model.removeSource(src) } label: {
                                Image(systemName: "trash").foregroundStyle(Color.polyBad)
                            }
                        }
                        .padding(14)
                        if idx < model.sources.count - 1 {
                            Divider().background(Color.polyLine).padding(.leading, 56)
                        }
                    }
                }
                .oledCard()
                .padding(.horizontal, 16)
            }
            .padding(.top, 8)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationTitle("Sources")
    }
}

// MARK: - Pairing

struct PairingView: View {
    @EnvironmentObject private var model: StoreModel
    @State private var showPicker = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    IconBadge(systemName: "iphone", color: model.pairingRecord != nil ? .polyGood : Color(hex: "52525B"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.pairingRecord != nil ? "Paired" : "Not paired")
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        Text(model.pairingRecord?.deviceName ?? "Import a pairing file from BariStore or SideStore.")
                            .font(.system(size: 12.5)).foregroundStyle(Color.polyMuted)
                    }
                    Spacer()
                    QuotaPill(text: model.loopbackActive ? "VPN On" : "VPN Off", tone: model.loopbackActive ? .good : .warn)
                }
                .padding(14)
                .oledCard()
                .padding(.horizontal, 16)

                Button("Check Loopback VPN") {
                    model.checkLoopback()
                    model.showToast(model.loopbackActive ? "Loopback VPN connected." : "Loopback VPN not detected.", isError: !model.loopbackActive)
                }
                .buttonStyle(PolyButtonStyle(variant: .secondary))
                .padding(.horizontal, 16)

                Button("Import Pairing File (.plist)") { showPicker = true }
                    .buttonStyle(PolyButtonStyle(variant: .primary))
                    .padding(.horizontal, 16)
            }
            .padding(.top, 10)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationTitle("Pairing")
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.propertyList, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                model.importPairingFile(url: url)
            }
        }
    }
}

// MARK: - Certificates

struct CertificatesView: View {
    @EnvironmentObject private var model: StoreModel

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if model.certificates.isEmpty {
                    Text("No certificates added. Sign with an Apple ID or import a .p12 and .mobileprovision.")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.polyMuted)
                        .multilineTextAlignment(.center)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .oledCard()
                        .padding(.horizontal, 16)
                } else {
                    VStack(spacing: 0) {
                        ForEach(model.certificates) { cert in
                            HStack(spacing: 12) {
                                IconBadge(systemName: "checkmark.seal.fill", color: Color(hex: "A855F7"))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cert.teamName).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                                    Text(cert.name).font(.system(size: 12.5)).foregroundStyle(Color.polyMuted)
                                }
                                Spacer()
                            }
                            .padding(14)
                        }
                    }
                    .oledCard()
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 10)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationTitle("Certificates")
    }
}

// MARK: - Install Options

struct InstallOptionsView: View {
    @EnvironmentObject private var model: StoreModel

    var body: some View {
        Form {
            Section {
                Toggle("Remove extensions", isOn: $model.settings.removeExtensions)
                Toggle("Use main profile", isOn: $model.settings.useMainProfile)
                Toggle("Install Watch app", isOn: $model.settings.installWatchApp)
                Toggle("Increased memory limit", isOn: $model.settings.increasedMemory)
                Toggle("Keep original Bundle ID", isOn: $model.settings.keepOriginalID)
            } footer: {
                Text("Defaults for new installs.")
            }
            .listRowBackground(Color.polyCard)
        }
        .scrollContentBackground(.hidden)
        .background(Color.polyBG)
        .tint(Color.polyButton)
        .navigationTitle("Install Options")
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
    }
}

// MARK: - Appearance

struct AppearanceView: View {
    @EnvironmentObject private var model: StoreModel

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: $model.settings.theme) {
                    ForEach(PolyThemeMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("Pure Black (OLED)", isOn: $model.settings.oledBlack)
            } footer: {
                Text("True #000000 black background with hairline cards and zero blur.")
            }
            .listRowBackground(Color.polyCard)
        }
        .scrollContentBackground(.hidden)
        .background(Color.polyBG)
        .tint(Color.polyButton)
        .navigationTitle("Appearance")
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
    }
}

// MARK: - Zero-Resign Import from BariStore

struct ImportBariStoreView: View {
    @EnvironmentObject private var model: StoreModel
    @State private var showFolderPicker = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Zero-resign import")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Pick your existing BariStore data folder (.baristore). PolyStore copies your Apple ID sessions, Team IDs, anisette identities, certificates, pairing record, sources, and installed app list non-destructively so nothing needs to be re-signed.")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.polyMuted)
                }
                .padding(16)
                .oledCard()
                .padding(.horizontal, 16)

                Button("Select BariStore Folder") {
                    showFolderPicker = true
                }
                .buttonStyle(PolyButtonStyle(variant: .primary))
                .padding(.horizontal, 16)
            }
            .padding(.top, 10)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationTitle("Import from BariStore")
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                model.importBariStoreFolder(url: url)
            }
        }
    }
}

// MARK: - Storage

struct StorageView: View {
    @EnvironmentObject private var model: StoreModel

    var body: some View {
        List {
            Button {
                model.storage.clearDirectory(relativePath: "cache")
                model.showToast("Cache cleared.")
            } label: {
                HStack {
                    Text("Clear cache").foregroundStyle(.white)
                    Spacer()
                    Text("\(model.cacheBytes / 1_000_000) MB").foregroundStyle(Color.polyMuted).monospacedDigit()
                }
            }
            .listRowBackground(Color.polyCard)

            Button(role: .destructive) {
                model.storage.clearDirectory(relativePath: "ipas")
                model.showToast("Stored IPAs cleared.")
            } label: {
                HStack {
                    Text("Clear stored IPAs")
                    Spacer()
                    Text("\(model.ipaBytes / 1_000_000) MB").foregroundStyle(Color.polyMuted).monospacedDigit()
                }
            }
            .listRowBackground(Color.polyCard)
        }
        .scrollContentBackground(.hidden)
        .background(Color.polyBG)
        .navigationTitle("Storage")
    }
}

// MARK: - Log

struct LogView: View {
    @EnvironmentObject private var model: StoreModel

    var body: some View {
        ScrollView {
            Text(model.sanitizedLog.isEmpty ? "No log entries yet." : model.sanitizedLog)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.white.opacity(0.88))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .oledCard()
                .padding(16)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationTitle("Diagnostic Log")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Copy") {
                    #if canImport(UIKit)
                    UIPasteboard.general.string = model.sanitizedLog
                    #endif
                    model.showToast("Copied sanitized log.")
                }
                .foregroundStyle(Color.polyAccent)
            }
        }
    }
}

// MARK: - About

struct AboutView: View {
    @EnvironmentObject private var model: StoreModel
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    Image("PolyLogo")
                        .resizable()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PolyStore").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                        Text("2.0.0 · Native Swift & ObjC").font(.system(size: 13)).foregroundStyle(Color.polyMuted)
                        Text("Based on BariStore (MIT)").font(.system(size: 12)).foregroundStyle(Color.polyAccent)
                    }
                    Spacer()
                }
                .padding(16)
                .oledCard()
                .padding(.horizontal, 16)

                HStack {
                    Text("Device")
                    Spacer()
                    Text("\(PSDeviceInfo.modelIdentifier()) · iOS \(PSDeviceInfo.osVersion())")
                        .foregroundStyle(Color.polyMuted)
                        .monospacedDigit()
                }
                .font(.system(size: 14.5))
                .foregroundStyle(.white)
                .padding(16)
                .oledCard()
                .padding(.horizontal, 16)

                Button("Reset PolyStore") { confirmReset = true }
                    .buttonStyle(PolyButtonStyle(variant: .destructive))
                    .padding(.horizontal, 16)
            }
            .padding(.top, 10)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationTitle("About")
        .confirmationDialog("Reset PolyStore?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Everything", role: .destructive) { model.resetAll() }
            Button("Cancel", role: .cancel) {}
        }
    }
}

// MARK: - News

struct NewsView: View {
    @EnvironmentObject private var model: StoreModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.newsItems.isEmpty {
                    Text("No news yet.")
                        .foregroundStyle(Color.polyMuted)
                        .listRowBackground(Color.polyBG)
                } else {
                    ForEach(model.newsItems) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.sourceName.uppercased())
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Color.polyAccent)
                            Text(item.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                            if !item.caption.isEmpty {
                                Text(item.caption)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(Color.polyMuted)
                                    .lineLimit(3)
                            }
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Color.polyCard)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.polyBG)
            .navigationTitle("News")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.foregroundStyle(Color.polyAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Task HUD

struct TaskOverlayView: View {
    let title: String
    let message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.76).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(Color.polyAccent)
                    .scaleEffect(1.35)
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.polyMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(width: 240)
            .oledCard(cornerRadius: 26, fill: Color(hex: "0B0B0F"), border: Color.polyAccent.opacity(0.28))
        }
    }
}
