import AppKit
import OrderMyFinderCore
import SwiftUI

/// The look of the app comes from its icon: ink on paper, small square pixels, and one
/// orange that is kept for what you are about to do.
enum Theme {
    static let accent = Color(red: 1.0, green: 0.584, blue: 0.0)
    static let ink = Color(nsColor: .labelColor)
    static let muted = Color(nsColor: .secondaryLabelColor)
    static let faint = Color(nsColor: .tertiaryLabelColor)
    static let line = Color(nsColor: .separatorColor)
    static let paper = Color(nsColor: .textBackgroundColor)
    static let side = Color(nsColor: .windowBackgroundColor)
}

/// One cell of the icon's grid.
struct Pixel: View {
    var color: Color
    var size: CGFloat = 7

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.2)
            .fill(color)
            .frame(width: size, height: size)
    }
}

/// How sure the model is, as one to three filled pixels.
struct ConfidencePixels: View {
    let confidence: Confidence

    private var filled: Int {
        switch confidence {
        case .high: return 3
        case .medium: return 2
        case .low: return 1
        }
    }

    private var label: String {
        switch confidence {
        case .high: return "Sure"
        case .medium: return "Fairly sure"
        case .low: return "Not sure"
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Pixel(color: index < filled ? Theme.ink : Theme.line)
            }
        }
        .help(label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

struct Checkmark: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 3.5)
            .fill(isOn ? Theme.accent : Color.clear)
            .overlay {
                RoundedRectangle(cornerRadius: 3.5)
                    .strokeBorder(isOn ? Theme.accent : Theme.faint, lineWidth: 1.5)
            }
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundColor(Color.black)
                }
            }
            .frame(width: 15, height: 15)
            .contentShape(Rectangle())
    }
}

struct FileIcon: View {
    let path: String
    var size: CGFloat = 18

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// The one orange button on a screen: the thing that changes files.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration)
    }

    private struct PrimaryButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.black.opacity(isEnabled ? 1 : 0.45))
                .padding(.horizontal, 14)
                .padding(.vertical, 6.5)
                .background {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Theme.accent.opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1) : 0.3))
                }
        }
    }
}

struct QuietButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .foregroundColor(Theme.ink)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : (selected ? 0.09 : 0)))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(selected ? Theme.ink.opacity(0.55) : Theme.line, lineWidth: 1)
            }
            .contentShape(Rectangle())
    }
}

struct Rule: View {
    var body: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }
}

/// Title, one line saying where things stand, and the actions for the screen.
struct ScreenHeader<Actions: View>: View {
    let title: String
    let summary: String
    let actions: Actions

    init(title: String, summary: String, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.summary = summary
        self.actions = actions()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                Text(summary)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            actions
        }
        .padding(.horizontal, 28)
        .padding(.top, 28)
        .padding(.bottom, 18)
    }
}

/// What just happened, said once under the header.
struct NoticeBar: View {
    @EnvironmentObject var model: AppModel
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Pixel(color: Theme.accent)
            Text(text).font(.system(size: 13))
            Spacer()
            Button("Dismiss") { model.notice = nil }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .background(Theme.accent.opacity(0.12))
    }
}

struct EmptyMessage: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 15, weight: .medium))
            Text(detail)
                .font(.system(size: 13))
                .foregroundColor(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 460, alignment: .leading)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A destination: its folder icon, the path, how many items go there.
struct FolderHeading: View {
    @EnvironmentObject var model: AppModel
    let folder: String
    let count: Int

    private var exists: Bool { FileManager.default.fileExists(atPath: folder) }

    /// "Desktop/Bocconi/" for the folder Desktop/Bocconi/Exams: where it is, said quietly.
    private var parentPath: String {
        let shown = model.show(folder)
        guard let slash = shown.lastIndex(of: "/") else { return "" }
        return String(shown[...slash])
    }

    var body: some View {
        HStack(spacing: 8) {
            if exists {
                FileIcon(path: folder, size: 20)
            } else {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.muted)
                    .frame(width: 20, height: 20)
            }
            HStack(spacing: 0) {
                Text(parentPath)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.head)
                Text(Paths.name(folder))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            if !exists {
                Text("new folder")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.muted)
            }
            Spacer()
            Text("\(count)")
                .font(Font.system(size: 12).monospacedDigit())
                .foregroundColor(Theme.muted)
        }
        .padding(.top, 16)
        .padding(.bottom, 6)
    }
}

/// One proposal: tick it or not, see why, send it somewhere else.
struct ProposalRow: View {
    @EnvironmentObject var model: AppModel
    let proposal: Proposal
    var offersOtherPlaces = true
    /// Show where the item is, not only its name: for copies, the place is the point.
    var showsPath = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.toggle(proposal.item)
            } label: {
                Checkmark(isOn: model.isIncluded(proposal.item))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isIncluded(proposal.item) ? "Included" : "Left out")

            FileIcon(path: proposal.item)
            Text(showsPath ? model.show(proposal.item) : Paths.name(proposal.item))
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            Spacer(minLength: 16)
            Text(model.explain(proposal.reason))
                .font(.system(size: 12))
                .foregroundColor(Theme.muted)
                .lineLimit(1)
                .truncationMode(.middle)
            ConfidencePixels(confidence: proposal.confidence)
                .frame(width: 30, alignment: .trailing)
            if offersOtherPlaces {
                OtherPlacesMenu(proposal: proposal)
            }
        }
        .padding(.vertical, 5)
        .padding(.leading, 28)
        .opacity(model.isIncluded(proposal.item) ? 1 : 0.5)
    }
}

struct OtherPlacesMenu: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.isStill) private var isStill
    let proposal: Proposal

    var body: some View {
        if isStill {
            Image(systemName: "ellipsis").foregroundColor(Theme.muted)
        } else {
            menu
        }
    }

    private var menu: some View {
        Menu {
            ForEach(proposal.alternatives, id: \.self) { folder in
                Button(model.show(folder)) { model.choose(folder, for: proposal.item) }
            }
            if !proposal.alternatives.isEmpty { Divider() }
            Button("Choose a folder…") { model.chooseFolder(for: proposal.item) }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundColor(Theme.muted)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Send it somewhere else")
    }
}

/// True while a screen is being drawn to a picture instead of a window. Scroll views and
/// menus are system controls that cannot be drawn that way, so they step aside.
private struct StillKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isStill: Bool {
        get { self[StillKey.self] }
        set { self[StillKey.self] = newValue }
    }
}

struct Scrolling<Content: View>: View {
    @Environment(\.isStill) private var isStill
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if isStill {
            VStack(spacing: 0) {
                content
                Spacer(minLength: 0)
            }
            // A minimum of zero lets the frame be shorter than its content, which is then cut off
            // at the bottom, the way a scroll view shows only its first screenful.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        } else {
            ScrollView { content }
        }
    }
}
