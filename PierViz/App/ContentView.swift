import ServiceManagement
import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case tides = "Tides"
    case weather = "Weather"
    case cam = "Pier Cam"
    var id: String { rawValue }

    @ViewBuilder var icon: some View {
        switch self {
        case .tides: Image(nsImage: WaveIcon.image(height: 11))
        case .weather: Image(systemName: "cloud.sun.fill")
        case .cam: Image(systemName: "video.fill")
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: TideStore
    @EnvironmentObject var weather: WeatherStore
    @AppStorage("selectedTab") private var tab: Tab = .tides
    @AppStorage("unitsMetric") private var unitsMetric = false
    @AppStorage(VisibilityNotifier.thresholdKey) private var visibilityAlertFeet = 0
    @AppStorage(FeedCapture.folderKey) private var saveImagesFolder = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Environment(\.colorScheme) private var systemScheme

    /// The Weather tab sits on a condition-tinted sky with frosted-glass chrome.
    private var isSky: Bool { tab == .weather }

    var body: some View {
        VStack(spacing: 0) {
            TabSwitcher(selection: $tab, glassy: isSky)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            Group {
                switch tab {
                case .tides:
                    TideView()
                case .weather:
                    WeatherView()
                case .cam:
                    if store.popoverVisible {
                        PierCamView()
                    } else {
                        Color.black.frame(height: PierCamView.videoHeight)
                    }
                }
            }

            if isSky {
                Rectangle().fill(Color.white.opacity(0.18)).frame(height: 0.5)
            } else {
                Divider()
            }
            footer
                .background(isSky ? Color.black.opacity(0.14) : Color.clear)
                .foregroundStyle(isSky ? Color.white.opacity(0.85) : Color.primary)
        }
        .frame(width: 460)
        .background {
            if isSky {
                SkyBackground(sky: weather.snapshot.map { Sky.from($0.current) } ?? .clearDay)
            }
        }
        .environment(\.colorScheme, isSky ? .dark : systemScheme)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if tab == .tides {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.phase == .loading)

                if let st = store.station,
                   let url = URL(string: "https://tidesandcurrents.noaa.gov/noaatidepredictions.html?id=\(st.id)") {
                    Link(destination: url) { Label("NOAA", systemImage: "safari") }
                }
            } else if tab == .weather {
                Button {
                    Task { await weather.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(weather.loading)

                if let s = weather.snapshot {
                    Link(destination: s.moreInfoURL) { Label("Forecast", systemImage: "safari") }
                    Spacer()
                    if weather.loading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("Updated \(s.fetched, style: .relative) ago")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                }
            } else {
                Link(destination: URL(string: "https://coollab.ucsd.edu/pierviz/")!) {
                    Label("Open in Browser", systemImage: "safari")
                }
            }

            Spacer()

            Menu {
                Picker("Units", selection: $unitsMetric) {
                    Text("Imperial (ft, °F, mph)").tag(false)
                    Text("Metric (m, °C, km/h)").tag(true)
                }
                Picker("Visibility Notification", selection: $visibilityAlertFeet) {
                    ForEach(VisibilityNotifier.options, id: \.feet) { o in
                        Text(o.label).tag(o.feet)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: visibilityAlertFeet) { _, feet in
                    if feet > 0 { VisibilityNotifier.requestAuthorization() }
                }
                Menu("Save Images To") {
                    Toggle("Downloads", isOn: Binding(get: { saveImagesFolder.isEmpty },
                                                      set: { if $0 { saveImagesFolder = "" } }))
                    if !saveImagesFolder.isEmpty {
                        Toggle(URL(fileURLWithPath: saveImagesFolder).lastPathComponent, isOn: .constant(true))
                            .help(saveImagesFolder)
                    }
                    Divider()
                    Button("Choose Folder…") {
                        DispatchQueue.main.async { FeedCapture.chooseFolder() }
                    }
                }
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Divider()
                Button("About PierVis") {
                    DispatchQueue.main.async { About.show() }
                }
                Button("Quit PierVis") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
