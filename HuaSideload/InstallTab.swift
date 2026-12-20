import PhotosUI
import SwiftUI
import UIKit

// The Install tab: watch apps (ready to install and on the watch) and watch faces.
// Every row has one clear action; a status card on top of each section follows what is running.
struct InstallTab: View {
    @ObservedObject var link: WatchLink
    let filmMode: Bool
    // Apps a feature hides while filming (WatchFeature.filmModeHiddenApps)
    let hiddenApps: Set<String>

    @AppStorage(WatchFaceUploadMethod.storageKey) private var faceUploadMethod = WatchFaceUploadMethod.auto.rawValue
    @State private var pickingApp = false
    @State private var pickingFace = false
    @State private var photoItem: PhotosPickerItem?
    @State private var editingPhoto: EditablePhoto?
    @State private var appToRemove: WatchApps.Installed?
    @State private var removingByName = false
    @State private var packageToRemove = ""
    @AppStorage(WatchLink.replaceModeKey) private var replaceMode = false
    @State private var faceToOverwrite: WatchFaceService.Installed?

    private static let developerGuide = URL(string: "https://github.com/burak4arslan/huawei-watch-sideload-ios/blob/main/docs/DEVELOPMENT.md#3-things-to-know-when-writing-watch-apps")!

    var body: some View {
        Group {
            photoFaceSection
            facesSection
            appsSection
            installedSection
        }
        .onAppear { link.scanDocuments() }
    }

    // MARK: - Watch apps ready to install

    private var readyApps: [BundledWatchApp] {
        (WatchAppCatalog.all + link.importedApps).filter { !filmMode || !hiddenApps.contains($0.name) }
    }

    private var appsSection: some View {
        Section {
            if let status = link.appInstallStatus {
                StatusCard(state: StatusCard.State(status.ok), title: status.text, detail: status.hint,
                           progress: link.installingPackage != nil ? link.watchAppProgress : nil,
                           help: status.ok == false && status.hint != nil && !filmMode ? Self.developerGuide : nil)
            }
            ForEach(readyApps) { app in
                ReadyAppRow(app: app,
                            onWatch: link.installedAppsLoaded ? link.installedApps.first { $0.package == app.package } : nil,
                            installing: link.installingPackage == app.package,
                            progress: link.watchAppProgress,
                            disabled: link.busy != nil) {
                    link.installWatchApp(app)
                }
                .swipeActions {
                    if app.imported && !filmMode {
                        Button(L("Remove from list", "Listeden çıkar"), role: .destructive) { link.forgetImportedApp(app) }
                    }
                }
            }
            if !filmMode {
                Button { pickingApp = true } label: {
                    Label(L("Install from Files (.bin)…", "Dosyalardan kur (.bin)…"), systemImage: "doc.badge.plus")
                }
                .disabled(link.busy != nil)
            }
        } header: {
            Text(L("Watch apps", "Saat uygulamaları"))
        } footer: {
            if !filmMode {
                Text(readyApps.isEmpty
                     ? L("Pick a signed watch app (.bin, built with tools/build-watch-app.sh). It stays in this list for later installs; swipe left to take it off.",
                         "İmzalı bir saat uygulaması seç (.bin, tools/build-watch-app.sh ile derlenir). Sonraki kurulumlar için bu listede kalır; çıkarmak için sola kaydır.")
                     : L("Apps added from Files stay in this list; swipe left to take one off.",
                         "Dosyalardan eklenen uygulamalar bu listede kalır; çıkarmak için sola kaydır."))
            }
        }
        .fileImporter(isPresented: $pickingApp, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result { link.importWatchApp(url) }
        }
    }

    // MARK: - Apps on the watch

    private var installedSection: some View {
        Section {
            if !link.installedAppsLoaded {
                Button { link.loadInstalledApps() } label: {
                    Label(L("Read the list from the watch", "Listeyi saatten oku"), systemImage: "arrow.down.circle")
                }
                .disabled(link.busy != nil)
            } else if link.installedApps.isEmpty {
                Text(L("No apps installed from a phone", "Telefondan kurulmuş uygulama yok"))
                    .foregroundStyle(.secondary)
            }
            ForEach(link.installedApps) { app in
                InstalledAppRow(app: app, icon: WatchAppIcons.image(forPackage: app.package, in: WatchAppCatalog.all + link.importedApps),
                                removing: link.removingPackage == app.package, disabled: link.busy != nil) {
                    appToRemove = app
                }
                .swipeActions {
                    Button(L("Remove", "Kaldır"), role: .destructive) { appToRemove = app }
                }
            }
            if !filmMode {
                Button { packageToRemove = ""; removingByName = true } label: {
                    Label(L("Remove by package name…", "Paket adıyla kaldır…"), systemImage: "minus.circle")
                }
                .disabled(link.busy != nil)
            }
        } header: {
            HStack {
                Text(L("On the watch", "Saatte kurulu"))
                Spacer()
                Button { link.loadInstalledApps() } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(link.busy != nil)
                    .accessibilityLabel(L("Refresh", "Yenile"))
            }
        } footer: {
            if !filmMode {
                Text(L("If an app doesn't show up here, remove it by its package name (bundleName in its config.json).",
                       "Bir uygulama burada görünmüyorsa paket adıyla kaldır (config.json'daki bundleName)."))
            }
        }
        .task(id: link.isPaired) { link.loadInstalledAppsOnce() }
        .confirmationDialog(L("Remove this app from the watch?", "Bu uygulama saatten kaldırılsın mı?"),
                            isPresented: Binding(get: { appToRemove != nil }, set: { if !$0 { appToRemove = nil } }),
                            titleVisibility: .visible, presenting: appToRemove) { app in
            Button(L("Remove \(app.displayName)", "\(app.displayName) uygulamasını kaldır"), role: .destructive) {
                link.deleteWatchApp(package: app.package, name: app.name)
            }
            Button(L("Cancel", "Vazgeç"), role: .cancel) {}
        } message: { app in
            Text(L("\(app.package) and its data are deleted from the watch.", "\(app.package) ve verileri saatten silinir."))
        }
        .alert(L("Remove by package name", "Paket adıyla kaldır"), isPresented: $removingByName) {
            TextField("com.example.myapp", text: $packageToRemove)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button(L("Remove", "Kaldır"), role: .destructive) { link.deleteWatchApp(package: packageToRemove) }
            Button(L("Cancel", "Vazgeç"), role: .cancel) {}
        } message: {
            Text(L("The watch app's package name, e.g. com.yourname.myapp. Its data on the watch is deleted too.",
                   "Saat uygulamasının paket adı, ör. com.adin.uygulaman. Saatteki verileri de silinir."))
        }
    }

    // MARK: - Photo watch face

    private var photoFaceSection: some View {
        Section {
            PhotosPicker(selection: $photoItem, matching: .images) {
                HStack(spacing: 14) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(LinearGradient(colors: [.purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Photo watch face", "Fotoğraftan kadran")).font(.headline).foregroundStyle(.primary)
                        Text(L("Pick a photo, it goes on the watch face", "Fotoğraf seç, saatin kadranı olsun"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 4)
            }
            .disabled(link.busy != nil)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        editingPhoto = EditablePhoto(image: image)
                    }
                    photoItem = nil
                }
            }
            NavigationLink {
                PhotoFaceSettingsView(link: link)
            } label: {
                Label(L("Face layout", "Kadran düzeni"), systemImage: "slider.horizontal.3")
            }
            .disabled(link.busy != nil)
            if let status = link.photoFaceStatus {
                HStack(spacing: 10) {
                    if link.busy != nil && !link.photoFaceDone { ProgressView() }
                    Text(status).font(.footnote).foregroundStyle(link.photoFaceDone ? .green : .secondary)
                }
                if let progress = link.watchAppProgress, link.busy != nil {
                    HStack(spacing: 10) {
                        ProgressView(value: progress)
                        Text("%\(Int(progress * 100))")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                }
            }
        } footer: {
            if !filmMode {
                Text(L("Uses the watch's own Gallery face; no debug profile needed. Where the time sits and what shows under it stay as set on the watch.",
                       "Saatin kendi Galeri kadranını kullanır; geliştirici profili gerekmez. Saatin yeri ve altında ne göründüğü saatteki ayar gibi kalır."))
            }
        }
        .sheet(item: $editingPhoto) { item in
            PhotoFaceEditor(photo: item.image, screen: link.photoFaceScreen) { link.sendPhotoFace($0) }
        }
    }

    // MARK: - Watch faces

    private var compatibleFaces: [URL] {
        guard let params = link.watchFaceParams else { return [] }
        return WatchFaceCatalog.all.filter {
            if case .compatible = WatchFaceCompatibility.evaluate(screenCode: WatchFaceCatalog.screens[$0] ?? "?", device: params) { return true }
            return false
        }
    }

    private var faceState: StatusCard.State {
        switch link.watchFaceStage {
        case .failed: return .failed
        case .installed, .active: return .done
        default: return .working
        }
    }

    private var facesSection: some View {
        Section {
            if link.watchFaceStage != .idle, let status = link.watchFaceStatus {
                StatusCard(state: faceState, title: status,
                           detail: link.watchFaceCompatibility?.label,
                           progress: isTransferring ? link.watchAppProgress : nil)
            }
            if !filmMode {
                InstallModeCards(replaceMode: $replaceMode, recommendReplace: link.deviceName == nil ? nil : link.prefersReplace,
                                 disabled: link.busy != nil)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    // On this one row, not on the Section: a Section hands its modifiers to every row, so the sheet
                    // lived on the face rows and closed itself when the watch list refreshed (first open after launch)
                    .sheet(item: $faceToOverwrite) { target in
                        ReplaceSourcePicker(link: link, target: target, targetCover: watchFaceCovers[link.watchFaceTitle(target)],
                                            bundled: compatibleFaces) { url in
                            faceToOverwrite = nil
                            link.installWatchFace(url, title: url.deletingPathExtension().lastPathComponent, replacing: target)
                        } onCancel: { faceToOverwrite = nil }
                    }
                    .onChange(of: replaceMode) { _, on in if on && !link.watchFacesLoaded { link.loadWatchFacesOnWatch() } }
                    // Both modes use the list: replace mode lists it, the normal list marks faces already on the watch
                    .task(id: link.isPaired) {
                        // Right after pairing the watch info is still being read (busy): wait for it, up to 20 s
                        for _ in 0..<40 where link.isPaired && !link.watchFacesLoaded {
                            if link.busy == nil { link.loadWatchFacesOnWatch(); break }
                            try? await Task.sleep(for: .milliseconds(500))
                        }
                    }
            }
            if replaceMode && !filmMode {
                replaceList
            } else {
            // Only the bundled faces made for this watch's screen
            ForEach(compatibleFaces, id: \.self) { url in
                FaceRow(name: url.deletingPathExtension().lastPathComponent,
                        cover: WatchFaceCatalog.cover(url),
                        screen: WatchFaceCatalog.screens[url].flatMap { WatchFaceScreen.resolutions[$0] },
                        compatibility: WatchFaceCompatibility.evaluate(screenCode: WatchFaceCatalog.screens[url] ?? "?", device: link.watchFaceParams),
                        onWatch: isOnWatch(WatchFaceCatalog.titles[url]),
                        disabled: link.busy != nil) {
                    link.installWatchFace(url, title: url.deletingPathExtension().lastPathComponent)
                }
            }
            ForEach(link.documentFaces, id: \.url) { face in
                let url = face.url
                FaceRow(name: url.deletingPathExtension().lastPathComponent,
                        cover: face.cover,
                        screen: face.screen.flatMap { WatchFaceScreen.resolutions[$0] },
                        compatibility: link.watchFaceParams == nil ? nil
                            : WatchFaceCompatibility.evaluate(screenCode: face.screen ?? "?", device: link.watchFaceParams),
                        onWatch: isOnWatch(face.title),
                        disabled: link.busy != nil) {
                    link.installWatchFace(url, title: url.deletingPathExtension().lastPathComponent)
                }
            }
            }
            if !filmMode && !replaceMode {
                Button { pickingFace = true } label: {
                    Label(L("Install from Files (.hwt)…", "Dosyalardan kur (.hwt)…"), systemImage: "doc.badge.plus")
                }
                .disabled(link.busy != nil)
                NavigationLink {
                    WatchFacesOnWatchView(link: link)
                } label: {
                    Label(L("Watch faces on the watch", "Saatteki kadranlar"), systemImage: "square.stack")
                }
                .disabled(link.busy != nil)
                NavigationLink {
                    UploadMethodPicker(selection: $faceUploadMethod)
                } label: {
                    LabeledContent(L("Upload method", "Yükleme yöntemi"),
                                   value: (WatchFaceUploadMethod(rawValue: faceUploadMethod) ?? .auto).shortTitle)
                }
                .disabled(link.busy != nil)
            }
        } header: {
            Text(L("Watch faces", "Kadranlar"))
        } footer: {
            if !filmMode {
                Text(replaceMode
                     ? L("Pick the face on the watch to write over, then the face to put there. Method by Escosis/WristMirror.",
                         "Önce saatteki hangi kadranın gideceğini, sonra yerine ne geleceğini seç. Yöntem: Escosis/WristMirror.")
                     : L("After installing a .hwt, touch and hold the watch face on the watch and pick the new one.",
                         ".hwt kurduktan sonra saatte kadrana basılı tutup yenisini seç."))
            }
        }
        .fileImporter(isPresented: $pickingFace, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result { link.installWatchFace(url, title: url.deletingPathExtension().lastPathComponent) }
        }
    }

    // Replace mode, step 1: the faces on the watch. Store faces can be written over; the rest are shown greyed with why.
    @ViewBuilder private var replaceList: some View {
        if !link.watchFacesLoaded {
            HStack { ProgressView(); Text(L("Reading the watch faces…", "Kadranlar okunuyor…")).foregroundStyle(.secondary) }
        } else {
            if !link.watchFacesOnWatch.contains(where: \.isReplaceable) {
                Label {
                    Text(L("No face on the watch can be written over. Download a free face in Huawei Health first, then come back.",
                           "Saatte üstüne yazılabilecek kadran yok. Önce Huawei Health'ten ücretsiz bir kadran indir, sonra geri gel."))
                        .font(.subheadline)
                } icon: {
                    Image(systemName: "arrow.down.circle").foregroundStyle(.orange)
                }
            }
            ForEach(link.watchFacesOnWatch.filter(\.isReplaceable) + link.watchFacesOnWatch.filter { !$0.isReplaceable }) { face in
                WatchFaceTargetRow(title: link.watchFaceTitle(face), cover: watchFaceCovers[link.watchFaceTitle(face)],
                                   face: face, disabled: link.busy != nil) { faceToOverwrite = face }
            }
            Button { link.loadWatchFacesOnWatch() } label: {
                Label(L("Read the watch again", "Saati tekrar oku"), systemImage: "arrow.clockwise")
            }
            .disabled(link.busy != nil)
        }
    }

    // Covers of faces the phone has (bundled and in the HuaSideload folder), by the title the watch uses
    private var watchFaceCovers: [String: UIImage] {
        var map = WatchFaceCatalog.coversByTitle
        for face in link.documentFaces { if let title = face.title, let cover = face.cover { map[title] = cover } }
        return map
    }

    private func isOnWatch(_ title: String?) -> Bool {
        guard let title, link.watchFacesLoaded else { return false }
        return link.watchFacesOnWatch.contains { link.watchFaceTitle($0) == title }
    }

    private var isTransferring: Bool {
        if case .transferring = link.watchFaceStage { return true }
        return false
    }
}

// A picked photo waiting in the crop editor
struct EditablePhoto: Identifiable {
    let id = UUID()
    let image: UIImage
}

// MARK: - Rows

private struct ReadyAppRow: View {
    let app: BundledWatchApp
    let onWatch: WatchApps.Installed?
    let installing: Bool
    let progress: Double?
    let disabled: Bool
    let install: () -> Void

    // The watch refuses the same or a lower version (103), so only a newer build gets a button
    private enum Comparison { case notInstalled, same, newer, older }
    private var comparison: Comparison {
        guard let onWatch else { return .notInstalled }
        switch app.version.compare(onWatch.version, options: .numeric) {
        case .orderedSame: return .same
        case .orderedDescending: return .newer
        case .orderedAscending: return .older
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            AppBadge(name: app.name, seed: app.package, image: WatchAppIcons.image(for: app))
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.body.weight(.semibold)).lineLimit(1)
                Text([app.version.isEmpty ? nil : app.version, "\(max(app.data.count / 1024, 1)) KB",
                      app.imported ? L("from Files", "dosyadan") : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                switch comparison {
                case .same:
                    note(L("On the watch", "Saatte kurulu"), icon: "checkmark.circle.fill", color: .green)
                case .newer:
                    note(L("On the watch: \(onWatch?.version ?? "")", "Saatteki: \(onWatch?.version ?? "")"), icon: "arrow.up.circle.fill", color: .orange)
                case .older:
                    note(L("Newer on the watch: \(onWatch?.version ?? "")", "Saattekisi daha yeni: \(onWatch?.version ?? "")"), icon: "checkmark.circle", color: .secondary)
                case .notInstalled:
                    EmptyView()
                }
            }
            Spacer(minLength: 8)
            if installing {
                ProgressRing(value: progress ?? 0)
            } else {
                switch comparison {
                case .notInstalled, .newer:
                    Button(comparison == .newer ? L("Update", "Güncelle") : L("Install", "Kur"), action: install)
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .disabled(disabled)
                case .same, .older:
                    EmptyView()
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func note(_ text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(color)
    }
}

private struct InstalledAppRow: View {
    let app: WatchApps.Installed
    let icon: UIImage?
    let removing: Bool
    let disabled: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AppBadge(name: app.displayName, seed: app.package, image: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.displayName).lineLimit(1)
                Text([app.package, app.version].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if removing {
                ProgressView()
            } else {
                Button(role: .destructive, action: remove) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .disabled(disabled)
                    .accessibilityLabel(L("Remove", "Kaldır"))
            }
        }
        .padding(.vertical, 2)
    }
}

private struct FaceRow: View {
    let name: String
    let cover: UIImage?
    let screen: String?
    let compatibility: WatchFaceCompatibility?
    var onWatch = false
    let disabled: Bool
    let install: () -> Void

    private var caption: (text: String, color: Color) {
        let size = screen.map { $0.replacingOccurrences(of: "*", with: "×") }
        switch compatibility {
        case .compatible: return (L("Fits this watch", "Bu saate uygun") + (size.map { " · \($0)" } ?? ""), .green)
        case .incompatible: return (L("Made for \(size ?? "?"), not this watch", "\(size ?? "?") için, bu saate uygun değil"), .red)
        case .unknown, nil: return (size.map { L("Made for \($0)", "\($0) için") } ?? L("Screen unknown", "Ekran bilinmiyor"), .secondary)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFill()
                } else {
                    Image(systemName: "applewatch.watchface").font(.title3).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.secondarySystemFill))
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.quaternary, lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold)).lineLimit(1)
                if onWatch {
                    Label(L("On the watch", "Saatte kurulu"), systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.green)
                } else {
                    Text(caption.text).font(.caption).foregroundStyle(caption.color)
                }
            }
            Spacer(minLength: 8)
            Button(L("Install", "Kur"), action: install)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .disabled(disabled)
        }
        .padding(.vertical, 2)
    }
}

// The app's own launcher icon; without one, a round badge with its initial in a color derived from its package
private struct AppBadge: View {
    let name: String
    let seed: String
    let image: UIImage?

    private var hue: Double {
        let hash = seed.unicodeScalars.reduce(UInt32(2166136261)) { ($0 ^ $1.value) &* 16777619 }
        return Double(hash % 360) / 360
    }

    var body: some View {
        Group {
            if let image {
                // Watch launcher icons are round; clip so a square one looks the same as on the watch
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit().clipShape(Circle())
            } else {
                Circle()
                    .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.95),
                                                  Color(hue: hue, saturation: 0.8, brightness: 0.7)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Text(String(name.first ?? "?").uppercased()).font(.headline.weight(.bold)).foregroundStyle(.white))
            }
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

private struct ProgressRing: View {
    let value: Double

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 3)
            Circle().trim(from: 0, to: max(0.02, min(value, 1)))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: value)
        }
        .frame(width: 26, height: 26)
        .accessibilityLabel(L("\(Int(value * 100)) percent", "Yüzde \(Int(value * 100))"))
    }
}

// What is running in a section, or how it ended
struct StatusCard: View {
    enum State {
        case working, done, failed

        init(_ ok: Bool?) { self = ok == nil ? .working : (ok! ? .done : .failed) }
    }

    let state: State
    let title: String
    var detail: String? = nil
    var progress: Double? = nil
    var help: URL? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                switch state {
                case .working: ProgressView()
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
            .font(.title3)
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold))
                if let progress {
                    HStack(spacing: 8) {
                        ProgressView(value: min(max(progress, 0), 1))
                        Text("\(Int(progress * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                if let help {
                    Link(L("Developer guide: install errors", "Geliştirici kılavuzu: kurulum hataları"), destination: help)
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// The four ways to send a watch face; only worth changing when a face transfers but never shows up
private struct UploadMethodPicker: View {
    @Binding var selection: String

    var body: some View {
        List {
            Section {
                ForEach(WatchFaceUploadMethod.allCases) { method in
                    Button { selection = method.rawValue } label: {
                        HStack {
                            Text(method.label).foregroundStyle(.primary)
                            Spacer()
                            if selection == method.rawValue {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor).fontWeight(.semibold)
                            }
                        }
                    }
                }
            } footer: {
                Text(L("Automatic sends the whole package (C) to WATCH series watches (WATCH 4/5, Ultimate) and watchface.bin (A) to the others. Pick one by hand only if a face transfers but never shows up on the watch.",
                       "Otomatik, WATCH serisine (WATCH 4/5, Ultimate) bütün paketi (C), diğerlerine watchface.bin'i (A) gönderir. Elle seçmeyi sadece kadran aktarıldığı hâlde saatte hiç görünmüyorsa dene."))
            }
        }
        .navigationTitle(L("Upload method", "Yükleme yöntemi"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension WatchApps.Installed {
    var displayName: String { name.isEmpty ? package : name }
}

extension WatchFaceUploadMethod {
    var shortTitle: String { shortLabel }
}

extension WatchFaceCatalog {
    // preview/cover.jpg of each bundled face, read once
    private static let covers: [URL: UIImage] = Dictionary(uniqueKeysWithValues: all.compactMap { url in
        guard let data = try? Data(contentsOf: url), let zip = try? ZipArchive([UInt8](data)),
              let jpeg = zip.file("preview/cover.jpg"), let image = UIImage(data: Data(jpeg)) else { return nil }
        return (url, image)
    })

    static func cover(_ url: URL) -> UIImage? { covers[url] }

    // Title (description.xml) of each bundled face: the name the watch lists it under
    static let titles: [URL: String] = Dictionary(uniqueKeysWithValues: all.compactMap { url in
        guard let data = try? Data(contentsOf: url), let package = try? WatchFacePackage(hwt: data) else { return nil }
        return (url, package.title)
    })

    // Same covers keyed by the face's title (description.xml), which is how the watch names it
    static let coversByTitle: [String: UIImage] = Dictionary(all.compactMap { url -> (String, UIImage)? in
        guard let cover = covers[url], let title = titles[url] else { return nil }
        return (title, cover)
    }, uniquingKeysWith: { first, _ in first })

    // Cover and screen code of any .hwt (faces in the HuaSideload folder)
    static func details(_ url: URL) -> (cover: UIImage?, screen: String?, title: String?) {
        guard let data = try? Data(contentsOf: url) else { return (nil, nil, nil) }
        let cover = (try? ZipArchive([UInt8](data)))?.file("preview/cover.jpg").flatMap { UIImage(data: Data($0)) }
        let package = try? WatchFacePackage(hwt: data)
        return (cover, package?.screen, package?.title)
    }
}

// Launcher icons of watch apps (BundledWatchApp.icon), decoded once per package build
enum WatchAppIcons {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for app: BundledWatchApp) -> UIImage? {
        guard let bytes = app.icon else { return nil }
        let key = "\(app.id)|\(app.version)|\(app.data.count)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = decode(bytes) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    // An app on the watch shows the icon of the same package when the phone has it (built in or from Files)
    static func image(forPackage package: String, in apps: [BundledWatchApp]) -> UIImage? {
        apps.last { $0.package == package && $0.icon != nil }.flatMap(image(for:))
    }

    private static func decode(_ bytes: [UInt8]) -> UIImage? {
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return UIImage(data: Data(bytes)) }
        // Converted image (icon.bin): 4-byte header, width and height as LE16, then BGRA pixels
        guard bytes.count > 8 else { return nil }
        let width = Int(bytes[4]) | Int(bytes[5]) << 8, height = Int(bytes[6]) | Int(bytes[7]) << 8
        guard width > 0, height > 0, bytes.count == 8 + width * height * 4,
              let provider = CGDataProvider(data: Data(bytes[8...]) as CFData),
              let cgImage = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.first.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

// How a tapped face goes to the watch: added as a new face, or written over a store face already on it (6.1 watches)
private struct InstallModeCards: View {
    @Binding var replaceMode: Bool
    let recommendReplace: Bool?     // nil until the watch's firmware is known
    let disabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                card(selected: !replaceMode, icon: "plus.circle.fill", color: .blue,
                     title: L("Add as new", "Yeni kadran"),
                     subtitle: recommendReplace == false ? L("Suits this watch", "Bu saate uygun") : L("Most watches", "Çoğu saat")) { replaceMode = false }
                card(selected: replaceMode, icon: "arrow.triangle.2.circlepath.circle.fill", color: .orange,
                     title: L("Write over one", "Yerine yaz"),
                     subtitle: recommendReplace == true ? L("Suits this watch", "Bu saate uygun") : L("HarmonyOS 6.1 and newer", "HarmonyOS 6.1 ve yenisi")) { replaceMode = true }
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(replaceMode
                 ? L("New watches refuse unsigned faces. This writes the face you pick over a store face already on the watch. That face is replaced; you can download it again from Huawei Health.",
                     "Yeni saatler imzasız kadranı kabul etmiyor. Bu yol, seçtiğin kadranı saatte zaten olan bir mağaza kadranının üstüne yazar. O kadran gider; Huawei Health'ten tekrar indirebilirsin.")
                 : L("The face is added next to the ones on the watch. If the watch says it's installed but it never appears, try \"Write over one\".",
                     "Kadran saattekilerin yanına eklenir. Saat kurdu deyip kadran hiç görünmüyorsa \"Yerine yaz\"ı dene."))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeInOut(duration: 0.2), value: replaceMode)
        }
        .disabled(disabled)
    }

    private func card(selected: Bool, icon: String, color: Color, title: String, subtitle: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.spring(duration: 0.3)) { action() } }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon).font(.title2).foregroundStyle(selected ? color : .secondary)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? color : Color(.tertiaryLabel))
                }
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? color.opacity(0.12) : Color(.secondarySystemFill)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? color : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension WatchFaceService.Installed: Identifiable {
    var id: String { fileName }

    // Why the replace method can't write over this face; nil when it can
    var replaceBlockReason: String? {
        if isReplaceable { return nil }
        if isFactory { return L("Built-in face", "Yerleşik kadran") }
        if type & 0x20 != 0 || expandType == 2 { return L("Photo face", "Fotoğraf kadranı") }
        if type & 0x10 != 0 || expandType == 1 { return L("Video face", "Video kadranı") }
        if type & 0x40 != 0 { return L("Trial face", "Deneme kadranı") }
        return L("Can't be written over", "Üstüne yazılamaz")
    }
}

// Replace mode, step 1: one face on the watch. Store faces get a button; the others say why they can't be used.
private struct WatchFaceTargetRow: View {
    let title: String
    let cover: UIImage?
    let face: WatchFaceService.Installed
    let disabled: Bool
    let pick: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            FaceCircle(image: cover, symbol: "clock", size: 48)
                .overlay(Circle().strokeBorder(face.isCurrent ? Color.accentColor : .clear, lineWidth: 3))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).lineLimit(1)
                Text([face.isCurrent ? L("In use", "Kullanılıyor") : nil, face.replaceBlockReason ?? L("Store face", "Mağaza kadranı")]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if face.isReplaceable {
                Button(L("Replace", "Değiştir"), action: pick)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(.orange)
                    .disabled(disabled)
            }
        }
        .opacity(face.isReplaceable ? 1 : 0.45)
        .padding(.vertical, 2)
    }
}

// Replace mode, step 2: the face that goes in place of the chosen face on the watch
private struct ReplaceSourcePicker: View {
    @ObservedObject var link: WatchLink
    let target: WatchFaceService.Installed
    let targetCover: UIImage?
    let bundled: [URL]
    let onPick: (URL) -> Void
    let onCancel: () -> Void
    @State private var pickingFile = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Spacer()
                        VStack(spacing: 6) {
                            FaceCircle(image: targetCover, symbol: "clock", size: 64)
                            Text(link.watchFaceTitle(target)).font(.caption.weight(.semibold)).lineLimit(1)
                        }
                        .frame(maxWidth: 110)
                        Image(systemName: "arrow.right").font(.title2.weight(.semibold)).foregroundStyle(.orange)
                        VStack(spacing: 6) {
                            FaceCircle(image: nil, symbol: "questionmark", size: 64)
                            Text(L("New face", "Yeni kadran")).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: 110)
                        Spacer()
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(bundled, id: \.self) { url in
                        row(url.deletingPathExtension().lastPathComponent, cover: WatchFaceCatalog.cover(url)) { onPick(url) }
                    }
                    ForEach(link.documentFaces, id: \.url) { face in
                        row(face.url.deletingPathExtension().lastPathComponent, cover: face.cover) { onPick(face.url) }
                    }
                    Button { pickingFile = true } label: {
                        Label(L("Choose from Files (.hwt)…", "Dosyalardan seç (.hwt)…"), systemImage: "doc.badge.plus")
                    }
                } header: {
                    Text(L("Put this in its place", "Yerine gelecek kadran"))
                } footer: {
                    Text(L("\(link.watchFaceTitle(target)) is replaced; you can download it again from Huawei Health.",
                           "\(link.watchFaceTitle(target)) gider; istersen Huawei Health'ten tekrar indirirsin."))
                }
            }
            .navigationTitle(L("Write over a face", "Yerine yaz"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel", "Vazgeç")) { onCancel() }
                }
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result { onPick(url) }
            }
        }
    }

    private func row(_ name: String, cover: UIImage?, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                FaceCircle(image: cover, symbol: "applewatch.watchface", size: 44)
                Text(name).foregroundStyle(.primary).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
    }
}

private struct FaceCircle: View {
    let image: UIImage?
    let symbol: String
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: symbol).font(.system(size: size * 0.4)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.secondarySystemFill))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.quaternary, lineWidth: 1))
    }
}
