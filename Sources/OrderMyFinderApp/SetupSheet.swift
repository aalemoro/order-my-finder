import AppKit
import OrderMyFinderCore
import SwiftUI

/// First launch, and "Change places and folders": which places are messy, and which
/// folders are the person's own structure.
struct SetupSheet: View {
    @EnvironmentObject var model: AppModel
    @State private var step = 0
    @State private var places: [String] = []
    @State private var chosenPlaces: Set<String> = []
    @State private var folders: [String] = []
    @State private var chosenFolders: Set<String> = []

    private static func standard(_ directory: FileManager.SearchPathDirectory) -> String? {
        FileManager.default.urls(for: directory, in: .userDomainMask).first.map { Paths.normalize($0.path) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(step == 0 ? "Which places should be tidied?" : "Which folders are yours to keep?")
                    .font(.system(size: 20, weight: .semibold))
                Text(step == 0
                    ? "Loose files and folders lying in these places are what gets sorted. Nothing moves until you say so."
                    : "These are the folders you already organise things into. Everything loose is sorted into them and their subfolders; the ones left unticked are treated as loose.")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if step == 0 {
                        ForEach(places, id: \.self) { place in
                            row(path: place, isOn: chosenPlaces.contains(place)) { toggle(&chosenPlaces, place) }
                        }
                    } else {
                        if folders.isEmpty {
                            Text("No folders in those places yet. Add the folder you keep your things in.")
                                .font(.system(size: 13))
                                .foregroundColor(Theme.muted)
                                .padding(.vertical, 12)
                        }
                        ForEach(folders, id: \.self) { folder in
                            row(path: folder, isOn: chosenFolders.contains(folder)) { toggle(&chosenFolders, folder) }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Rule()
            HStack(spacing: 8) {
                Button(step == 0 ? "Add another place…" : "Add another folder…") { add() }
                    .buttonStyle(QuietButtonStyle())
                Spacer()
                if step == 1 {
                    Button("Back") { step = 0 }
                        .buttonStyle(QuietButtonStyle())
                }
                if !model.settings.inboxes.isEmpty {
                    Button("Cancel") { model.showsSetup = false }
                        .buttonStyle(QuietButtonStyle())
                }
                Button(step == 0 ? "Continue" : "Start") { advance() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(step == 0 ? chosenPlaces.isEmpty : chosenFolders.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 560, height: 520)
        .background(Theme.paper)
        .onAppear { start() }
    }

    private func row(path: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Checkmark(isOn: isOn)
                FileIcon(path: path)
                Text(model.show(path))
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ set: inout Set<String>, _ value: String) {
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
    }

    private func start() {
        let standard = [SetupSheet.standard(.desktopDirectory), SetupSheet.standard(.downloadsDirectory), SetupSheet.standard(.documentDirectory)]
            .compactMap { $0 }
        var all = standard
        for inbox in model.settings.inboxes where !all.contains(inbox) { all.append(inbox) }
        places = all
        chosenPlaces = model.settings.inboxes.isEmpty ? Set(standard.prefix(2)) : Set(model.settings.inboxes)
    }

    private func add() {
        guard let folder = AppModel.pickFolder(message: step == 0 ? "Choose a place to tidy" : "Choose one of your main folders") else { return }
        if step == 0 {
            if !places.contains(folder) { places.append(folder) }
            chosenPlaces.insert(folder)
        } else {
            if !folders.contains(folder) { folders.append(folder) }
            chosenFolders.insert(folder)
        }
    }

    private func advance() {
        if step == 0 {
            let inboxes = places.filter { chosenPlaces.contains($0) }
            let offered = AppModel.foldersToOffer(in: inboxes)
            var all = offered.map { $0.path }
            for anchor in model.settings.anchors where !all.contains(anchor) { all.append(anchor) }
            folders = all
            chosenFolders = model.settings.anchors.isEmpty
                ? Set(offered.filter { $0.suggested }.map { $0.path })
                : Set(model.settings.anchors)
            step = 1
        } else {
            model.finishSetup(
                inboxes: places.filter { chosenPlaces.contains($0) },
                anchors: folders.filter { chosenFolders.contains($0) })
        }
    }
}
