import SwiftUI
import UniformTypeIdentifiers
import PolyCore

struct FeaturedView: View {
    @EnvironmentObject private var model: StoreModel
    @State private var showSearch = false
    @State private var showNews = false
    @State private var showIPAPicker = false

    private var heroApps: [CatalogApp] {
        let recs = model.catalogApps.filter(\.recommended)
        return recs.isEmpty ? Array(model.catalogApps.prefix(5)) : recs
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    header
                    if model.catalogApps.isEmpty {
                        emptyState
                    } else {
                        if !heroApps.isEmpty { heroCarousel }
                        ForEach(AppCategory.allCases) { category in
                            let apps = model.catalogApps.filter { $0.category == category }
                            if !apps.isEmpty {
                                categoryShelf(category, apps: apps)
                            }
                        }
                    }
                    Spacer(minLength: 96)
                }
            }
            .background(Color.polyBG.ignoresSafeArea())
            .refreshable {
                await model.refreshCatalog()
            }
            .sheet(isPresented: $showSearch) { SearchView() }
            .sheet(isPresented: $showNews) { NewsView() }
            .fileImporter(
                isPresented: $showIPAPicker,
                allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    inspectPickedIPA(url)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Featured")
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(.white)
            Spacer()
            circleButton("magnifyingglass") { showSearch = true }
            circleButton("newspaper") { showNews = true }
            circleButton("plus.circle") { showIPAPicker = true }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    private func circleButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.polyAccent)
                .frame(width: 38, height: 38)
                .background(Color.polyChip)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.polyLine, lineWidth: 0.5))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image("PolyLogo")
                .resizable()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(model.isRefreshingCatalog ? "Loading sources…" : "No apps loaded")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Text("Pull down to refresh your sources or add one in Options.")
                .font(.system(size: 14))
                .foregroundStyle(Color.polyMuted)
                .multilineTextAlignment(.center)
            Button("Refresh Sources") {
                Task { await model.refreshCatalog() }
            }
            .buttonStyle(PolyButtonStyle(variant: .secondary))
            .frame(maxWidth: 200)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .padding(.horizontal, 28)
    }

    private var heroCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(heroApps) { app in
                    NavigationLink(destination: AppDetailView(app: app)) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("RECOMMENDED")
                                .font(.system(size: 10.5, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(.white.opacity(0.72))
                            Text(app.name)
                                .font(.system(size: 24, weight: .bold))
                                .tracking(-0.4)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(app.subtitle.isEmpty ? app.developer : app.subtitle)
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.82))
                                .lineLimit(2)
                            Spacer()
                            HStack {
                                AppIconView(urlString: app.iconURL, fallbackName: app.name, size: 42, tintHex: app.tintHex)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                        .padding(18)
                        .frame(width: 310, height: 196, alignment: .leading)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: app.tintHex).opacity(0.65), Color(hex: "09090B")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func categoryShelf(_ category: AppCategory, apps: [CatalogApp]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(category.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(apps.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.polyMuted)
            }
            .padding(.horizontal, 18)

            VStack(spacing: 0) {
                ForEach(Array(apps.prefix(5).enumerated()), id: \.element.id) { idx, app in
                    NavigationLink(destination: AppDetailView(app: app)) {
                        HStack(spacing: 12) {
                            AppIconView(urlString: app.iconURL, fallbackName: app.name, size: 50, tintHex: app.tintHex)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(app.subtitle.isEmpty ? app.developer : app.subtitle)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.polyMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if model.installed.contains(where: { $0.originalID == app.bundleID }) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.polyGood)
                            } else {
                                Text("GET")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(Color.polyAccent)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(Color.polySoft)
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    if idx < min(apps.count, 5) - 1 {
                        Divider()
                            .background(Color.polyLine)
                            .padding(.leading, 76)
                    }
                }
            }
            .oledCard()
            .padding(.horizontal, 16)
        }
    }

    private func inspectPickedIPA(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let info = try AppSigner.inspectIPA(at: url)
            model.showToast("Ready: \(info.displayName) \(info.version)")
            model.log("Inspected IPA: \(info.displayName) (\(info.bundleID)) exts=\(info.extensionCount) jit=\(info.detectedJITProfile)")
        } catch {
            model.showToast(error.localizedDescription, isError: true)
        }
    }
}

struct SearchView: View {
    @EnvironmentObject private var model: StoreModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var results: [CatalogApp] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return model.catalogApps }
        return model.catalogApps.filter {
            $0.name.lowercased().contains(q) ||
            $0.developer.lowercased().contains(q) ||
            $0.bundleID.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List(results) { app in
                NavigationLink(destination: AppDetailView(app: app)) {
                    HStack(spacing: 12) {
                        AppIconView(urlString: app.iconURL, fallbackName: app.name, size: 44, tintHex: app.tintHex)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                            Text(app.bundleID).font(.system(size: 12)).foregroundStyle(Color.polyMuted).lineLimit(1)
                        }
                    }
                }
                .listRowBackground(Color.polyCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.polyBG)
            .searchable(text: $query, prompt: "Search apps")
            .navigationTitle("Search")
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
