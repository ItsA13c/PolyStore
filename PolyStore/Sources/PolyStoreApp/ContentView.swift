import SwiftUI

enum PolyTab: String, CaseIterable, Identifiable {
    case featured, apps, options
    var id: String { rawValue }
    var title: String {
        switch self {
        case .featured: return "Featured"
        case .apps: return "My Apps"
        case .options: return "Options"
        }
    }
    var icon: String {
        switch self {
        case .featured: return "star.fill"
        case .apps: return "square.grid.2x2.fill"
        case .options: return "slider.horizontal.3"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: StoreModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selectedTab: PolyTab = .featured

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.polyBG.ignoresSafeArea()

            if sizeClass == .regular {
                iPadLayout
            } else {
                iPhoneLayout
            }

            if model.isWorking {
                TaskOverlayView(title: model.workingTitle, message: model.workingMessage)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if let toast = model.toastMessage {
                VStack {
                    ToastBanner(message: toast, isError: model.toastIsError)
                        .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: model.toastMessage)
        .animation(.easeOut(duration: 0.2), value: model.isWorking)
    }

    private var iPhoneLayout: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .featured: FeaturedView()
                case .apps: MyAppsView()
                case .options: OptionsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            floatingTabBar
                .padding(.bottom, 8)
        }
    }

    private var iPadLayout: some View {
        NavigationSplitView {
            List {
                HStack(spacing: 10) {
                    Image("PolyLogo")
                        .resizable()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("PolyStore")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                }
                .listRowBackground(Color.polyBG)
                .padding(.vertical, 6)

                ForEach(PolyTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: tab.icon)
                                .foregroundStyle(selectedTab == tab ? Color.polyAccent : Color.polyMuted)
                            Text(tab.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(selectedTab == tab ? Color.polyAccent : Color.white)
                            Spacer()
                            if tab == .apps && !model.availableUpdates.isEmpty {
                                QuotaPill(text: "\(model.availableUpdates.count)", tone: .bad)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(selectedTab == tab ? Color.polySoft : Color.clear)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background(Color.polyBG)
            .navigationSplitViewColumnWidth(min: 240, ideal: 260)
        } detail: {
            switch selectedTab {
            case .featured: FeaturedView()
            case .apps: MyAppsView()
            case .options: OptionsView()
            }
        }
    }

    private var floatingTabBar: some View {
        HStack(spacing: 0) {
            ForEach(PolyTab.allCases) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        ZStack(alignment: .topTrailing) {
                            if tab == .options {
                                Image("PolyLogo")
                                    .resizable()
                                    .frame(width: 22, height: 22)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .opacity(active ? 1.0 : 0.72)
                            } else {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 20, weight: .semibold))
                            }
                            if tab == .apps && !model.availableUpdates.isEmpty {
                                Circle()
                                    .fill(Color.polyBad)
                                    .frame(width: 8, height: 8)
                                    .offset(x: 5, y: -2)
                            }
                        }
                        Text(tab.title)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(active ? Color.polyAccent : Color.polyMuted)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(active ? Color.polySoft : Color.clear)
                    .clipShape(Capsule())
                }
            }
        }
        .padding(5)
        .frame(maxWidth: 340)
        .background(Color(hex: "070709"))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.polyAccent.opacity(0.22), lineWidth: 0.5))
    }
}
