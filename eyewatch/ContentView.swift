import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var library: MediaLibrary
    @State private var tab = 0
    @State private var showVideoImporter = false
    @State private var showURLSheet = false
    @State private var urlText = ""
    @State private var titleText = ""
    @State private var urlError: String?
    @State private var serverTestResult: String?
    @State private var isTestingServer = false
    @State private var searchText = ""

    private var accent: Color { library.accentChoice.color }
    /// Dark navy in dark mode, the system grouped background in light mode.
    private var background: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.045, green: 0.055, blue: 0.075, alpha: 1)
                : .systemGroupedBackground
        })
    }

    private var filteredItems: [MediaItem] {
        searchText.isEmpty ? library.items : library.items.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    private var offlineItems: [MediaItem] { library.items.filter { $0.isOffline } }

    private var continueWatching: [MediaItem] {
        library.items
            .filter { $0.watchedFraction != nil }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationView { home }
                .tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            NavigationView { libraryScreen }
                .tabItem { Label("Library", systemImage: "square.grid.2x2.fill") }.tag(1)
            NavigationView { downloadsScreen }
                .tabItem { Label("Offline", systemImage: "arrow.down.circle.fill") }.tag(2)
            NavigationView { cloudScreen }
                .tabItem { Label("Cloud", systemImage: "cloud.fill") }.tag(3)
            NavigationView { settingsScreen }
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }.tag(4)
        }
        .tint(accent)
        .preferredColorScheme(library.theme.colorScheme)
        .fileImporter(isPresented: $showVideoImporter,
                      allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await library.importVideos(from: urls) }
            case .failure(let error): library.reportPickerFailure(error)
            }
        }
        .sheet(isPresented: $showURLSheet) { urlSheet }
        .alert("eyewatch", isPresented: Binding(get: { library.statusMessage != nil },
                                                set: { if !$0 { library.statusMessage = nil } })) {
            Button("OK") { library.statusMessage = nil }
        } message: { Text(library.statusMessage ?? "") }
    }

    // MARK: - Add stream sheet

    private var urlSheet: some View {
        NavigationView {
            Form {
                Section {
                    TextField("https://…/video.mp4", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Title (optional)", text: $titleText)
                } header: {
                    Text("Video link")
                } footer: {
                    Text("Paste a direct video link, or a link from your streaming server such as http://127.0.0.1:11470/… . Plain http:// works on your local network only.")
                }
                if let urlError {
                    Text(urlError).font(.footnote).foregroundColor(.red)
                }
                streamingServerSection
                Button("Add stream") {
                    do {
                        try library.addRemoteStream(from: urlText, title: titleText)
                        urlText = ""
                        titleText = ""
                        urlError = nil
                        showURLSheet = false
                    } catch {
                        urlError = error.localizedDescription
                    }
                }
            }
            .navigationTitle("Add online video")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { showURLSheet = false }
                }
            }
        }
    }

    /// Address of the PC that runs the streaming server. Shared by the add-link sheet and Settings.
    private var streamingServerSection: some View {
        Section {
            TextField("192.168.1.50:11470", text: $library.streamingServerText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button {
                Task { await runServerTest() }
            } label: {
                HStack {
                    Text("Test connection")
                    if isTestingServer {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(isTestingServer || library.streamingServerBase == nil)
            if let serverTestResult {
                Text(serverTestResult).font(.footnote).foregroundColor(.secondary)
            }
        } header: {
            Text("Streaming server on your PC")
        } footer: {
            Text("Links that start with 127.0.0.1 or localhost only work on the PC itself. Enter the PC's local address here (on the PC run ipconfig and look for IPv4 Address) and eyewatch uses it automatically for those links. The iPhone and the PC must be on the same Wi-Fi.")
        }
    }

    private func runServerTest() async {
        guard let base = library.streamingServerBase else { return }
        isTestingServer = true
        serverTestResult = nil
        serverTestResult = await StreamingServerTester.test(base: base)
        isTestingServer = false
    }

    // MARK: - Screens

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("eyewatch").font(.system(size: 32, weight: .bold, design: .rounded))
                        Text("YOUR PERSONAL CINEMA").font(.system(size: 10, weight: .bold)).tracking(2).foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: "eye.circle.fill").font(.system(size: 34)).foregroundColor(accent)
                }
                if library.showHero {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Color(red: 0.12, green: 0.28, blue: 0.30), Color(red: 0.10, green: 0.12, blue: 0.18)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    VStack(alignment: .leading, spacing: 10) {
                        Text("YOUR LIBRARY.").font(.system(size: 12, weight: .bold)).tracking(2).foregroundColor(.white.opacity(0.65))
                        Text("Every story,\none place.").font(.system(size: 29, weight: .bold, design: .rounded))
                        Button { showVideoImporter = true } label: {
                            Label("Add a movie", systemImage: "plus")
                                .font(.subheadline.bold()).padding(.horizontal, 15).padding(.vertical, 10)
                                .background(Color.white).foregroundColor(.black).clipShape(Capsule())
                        }.padding(.top, 4)
                    }.padding(22).foregroundColor(.white)
                }.frame(height: 190)
                }

                if library.showContinueWatching && !continueWatching.isEmpty {
                    Text("Continue watching").font(.title3.bold())
                    ForEach(continueWatching.prefix(3)) { item in mediaRow(item) }
                }

                HStack {
                    Text("Recently added").font(.title3.bold())
                    Spacer()
                    Button("See all") { tab = 1 }.font(.subheadline)
                }
                if library.items.isEmpty {
                    emptyState
                } else {
                    ForEach(library.items.prefix(5)) { item in mediaRow(item) }
                }
                HStack(spacing: 12) {
                    quickAction("Import video", icon: "folder", color: .teal) { showVideoImporter = true }
                    quickAction("Add URL", icon: "link", color: .indigo) { showURLSheet = true }
                }
            }.padding(18)
        }.background(background).navigationBarHidden(true)
    }

    private var libraryScreen: some View {
        List {
            Section {
                ForEach(filteredItems) { item in mediaRow(item) }
                    .onDelete { offsets in
                        let targets = offsets.map { filteredItems[$0] }
                        for item in targets { library.delete(item) }
                    }
            } header: { Text("YOUR COLLECTION") }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Library")
        .searchable(text: $searchText, prompt: "Search your library")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showVideoImporter = true } label: { Label("Import from Files", systemImage: "folder") }
                    Button { showURLSheet = true } label: { Label("Add online video", systemImage: "link") }
                } label: { Image(systemName: "plus") }
            }
        }
        .overlay { if library.items.isEmpty { emptyState } }
    }

    private var downloadsScreen: some View {
        List {
            ForEach(offlineItems) { item in mediaRow(item) }
                .onDelete { offsets in
                    let targets = offsets.map { offlineItems[$0] }
                    for item in targets { library.removeDownload(item) }
                }
        }
        .navigationTitle("Offline")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showVideoImporter = true } label: { Image(systemName: "plus") }
            }
        }
        .overlay {
            if offlineItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle").font(.system(size: 38)).foregroundColor(.secondary)
                    Text("No offline videos").font(.headline)
                    Text("Import a video from Files to watch it without internet.")
                        .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
                }
            }
        }
    }

    private var cloudScreen: some View {
        VStack(spacing: 16) {
            Image(systemName: "cloud.fill").font(.system(size: 48)).foregroundColor(.teal)
            Text("Google Drive").font(.title2.bold())
            Text("Drive sign-in is not set up yet. You can already import videos you downloaded from Google Drive using the Files app.")
                .multilineTextAlignment(.center).foregroundColor(.secondary).padding(.horizontal)
            Button { showVideoImporter = true } label: { Label("Import from Files", systemImage: "folder") }
                .buttonStyle(.borderedProminent)
            Link("Open Google Drive", destination: URL(string: "https://drive.google.com/")!)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        .navigationTitle("Cloud")
    }

    private var settingsScreen: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $library.theme) {
                    ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                }
                Picker("Accent color", selection: $library.accentChoice) {
                    ForEach(AccentChoice.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Banner on Home", isOn: $library.showHero)
                Toggle("Continue watching on Home", isOn: $library.showContinueWatching)
                Toggle("Progress bars", isOn: $library.showProgressBars)
                Toggle("Compact list rows", isOn: $library.compactRows)
            }
            Section("Playback") {
                NavigationLink("Subtitle appearance") { SubtitleSettingsView(showsImport: false) }
                Text("Direct HTTP(S) video links and files from the Files app are supported. MKV, AVI and WebM files usually cannot be played by the built-in iOS player. Torrentio needs a separate compatible streaming server and is not built in.")
                    .font(.caption).foregroundColor(.secondary)
            }
            streamingServerSection
            Section {
                Toggle("Convert video on the PC (HLS)", isOn: $library.convertOnServer)
            } header: {
                Text("Compatibility")
            } footer: {
                Text("For MKV files and AC3/DTS sound from the streaming server: the PC converts the video to H.264/AAC while you watch, so the built-in player can open it. Needs the server address above. Downloads are not converted.")
            }
            Section("Storage") {
                Text("Offline videos are stored inside the app and are not included in iCloud backups.")
                Text("Deleting the app removes its local media.")
            }
            Section("About") {
                HStack { Text("App"); Spacer(); Text("eyewatch").foregroundColor(.secondary) }
                HStack { Text("Minimum iOS"); Spacer(); Text("16.0").foregroundColor(.secondary) }
            }
        }.navigationTitle("Settings")
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "film.stack").font(.system(size: 38)).foregroundColor(.secondary)
            Text("Your cinema starts here").font(.headline)
            Text("Import a video from Files or add a direct stream URL.")
                .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(25)
    }

    // MARK: - Pieces

    private func mediaRow(_ item: MediaItem) -> some View {
        NavigationLink {
            PlayerView(item: item, url: library.playbackURL(for: item))
        } label: {
            HStack(spacing: 13) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [.teal.opacity(0.45), .indigo.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: library.compactRows ? 40 : 58, height: library.compactRows ? 50 : 72)
                    .overlay(Image(systemName: "play.fill").foregroundColor(.white))
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).font(.headline).lineLimit(2)
                    Text(item.isOffline ? "AVAILABLE OFFLINE" : "ONLINE STREAM")
                        .font(.system(size: 9, weight: .bold)).tracking(1.2)
                        .foregroundColor(item.isOffline ? .green : .cyan)
                    if library.showProgressBars, let fraction = item.watchedFraction {
                        ProgressView(value: fraction).tint(accent)
                    }
                }
                Spacer()
                if library.downloading.contains(item.id) {
                    ProgressView()
                } else if item.remoteURL != nil && !item.isOffline {
                    Button { Task { await library.download(item) } } label: {
                        Image(systemName: "arrow.down.circle").font(.title2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Download for offline viewing")
                }
            }.padding(.vertical, library.compactRows ? 0 : 4)
        }.buttonStyle(.plain)
    }

    private func quickAction(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.bold())
                .frame(maxWidth: .infinity).padding(14)
                .background(Color.white.opacity(0.07)).foregroundColor(color).clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
}
