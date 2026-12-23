import FolioCore
import QuickLook
import SwiftUI

struct ContentView: View {
    @Environment(WorkspaceModel.self) private var model
    @State private var sidebarWidth: CGFloat = 248
    @State private var linkAddress = ""

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            case .welcome: WelcomeView()
            case .opening: ProgressView(L("Workspace wird geöffnet …"))
            case .ready: workspace
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert(
            L("Das hat nicht geklappt"),
            isPresented: Binding { model.errorMessage != nil } set: { if !$0 { model.errorMessage = nil } }
        ) {
            Button(L("OK")) {}
        } message: {
            Text(verbatim: model.errorMessage ?? "")
        }
        .alert(L("Link"), isPresented: Binding { model.linkRequest != nil } set: { if !$0 { model.linkRequest = nil } }, presenting: model.linkRequest) { request in
            TextField(L("Adresse, etwa https://example.org"), text: $linkAddress)
            Button(L("Übernehmen")) { model.finishLink(request, address: linkAddress) }
            Button(L("Abbrechen"), role: .cancel) {}
        } message: { _ in
            Text(verbatim: L("Ein leeres Feld entfernt den Link."))
        }
        .onChange(of: model.linkRequest) { _, request in
            if let request { linkAddress = model.currentLink(for: request) ?? "" }
        }
        .alert(
            L("Auch in der Zieldatenbank anzeigen?"),
            isPresented: Binding { model.reverseOffer != nil } set: { if !$0 { model.reverseOffer = nil } },
            presenting: model.reverseOffer
        ) { offer in
            Button(L("Gegenspalte anzeigen")) { model.addReverse(offer) }
            Button(L("Nein"), role: .cancel) {}
        } message: { offer in
            Text(verbatim: L("In „\(displayTitle(model.page(offer.targetID)?.title ?? ""))“ erscheint dann eine Spalte mit den Einträgen, die dorthin verknüpft sind."))
        }
        .quickLookPreview($model.previewURL)
        .sheet(isPresented: Binding { model.importPhase != nil } set: { _ in }) { ImportView() }
        .sheet(isPresented: Binding { model.storagePhase != nil } set: { _ in }) { StorageView() }
        .sheet(isPresented: Binding { model.versionHistory != nil } set: { if !$0 { model.versionHistory = nil } }) {
            if let history = model.versionHistory { VersionHistoryView(history: history) }
        }
        .sheet(isPresented: $model.isSearchPresented) { SearchView() }
    }

    private var workspace: some View {
        HStack(spacing: 0) {
            if model.isSidebarVisible {
                SidebarView()
                    // Room for the window buttons.
                    .padding(.top, 38)
                    .background(.theme(Theme.sidebar))
                    .frame(width: sidebarWidth)
                    .overlay(alignment: .trailing) { resizer }
            }
            VStack(spacing: 0) {
                TopBar()
                if let find = model.pageFind { FindBar(find: find) }
                if let id = model.selectedPageID, let page = model.page(id) {
                    if page.database != nil {
                        DatabaseScreen(page: page).id(page.id)
                    } else {
                        EditorView(page: page)
                    }
                } else {
                    OtherPageNotices(pageID: nil).padding(.horizontal, 24)
                    EmptyPageView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(.theme(Theme.page))
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var resizer: some View {
        Rectangle()
            .fill(.theme(Theme.line))
            .frame(width: 1)
            .padding(.horizontal, 3)
            .contentShape(.rect)
            .offset(x: 3)
            .pointerStyle(.columnResize)
            .gesture(DragGesture(coordinateSpace: .global).onChanged { sidebarWidth = min(max($0.location.x, 220), 320) })
            .accessibilityHidden(true)
    }
}

/// Breadcrumbs, save status and page actions.
private struct TopBar: View {
    @Environment(WorkspaceModel.self) private var model

    var body: some View {
        HStack(spacing: 4) {
            if !model.isSidebarVisible { SidebarToggle() }
            if let id = model.selectedPageID, let page = model.page(id) {
                breadcrumbs(page)
                Spacer(minLength: 12)
                if model.filesBeingAdded > 0 {
                    ProgressView().controlSize(.small)
                    Text(verbatim: L("Dateien werden kopiert …")).font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).fixedSize()
                }
                if model.isDuplicating {
                    ProgressView().controlSize(.small)
                    Text(verbatim: L("Seite wird dupliziert …")).font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).fixedSize()
                }
                SaveStatusView(pageID: id)
                Button { model.toggleFavorite(id) } label: {
                    Image(systemName: page.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(page.isFavorite ? .theme(Theme.text(.yellow)) : .theme(Theme.text))
                        .frame(width: 20, height: 18)
                }
                .buttonStyle(HoverButtonStyle())
                .help(L("Favorit"))
                .accessibilityLabel(L("Favorit"))
                .accessibilityAddTraits(page.isFavorite ? .isSelected : [])
                Menu { PageActions(pageID: id) } label: { Image(systemName: "ellipsis").frame(width: 20, height: 18) }
                    .menuStyle(.button).buttonStyle(HoverButtonStyle()).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(L("Seitenaktionen"))
            } else {
                Spacer()
                if model.overallStatus(of: nil) != .saved { SaveStatusView(pageID: nil) }
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(.theme(Theme.text))
        .padding(.leading, model.isSidebarVisible ? 12 : 84)
        .padding(.trailing, 12)
        .frame(height: 44)
        .background(.theme(Theme.page))
    }

    private func breadcrumbs(_ page: Page) -> some View {
        let ancestors = model.ancestors(of: page.id)
        // Shorten long paths in the middle.
        let shown = ancestors.count > 3 ? [ancestors[0]] + ancestors.suffix(2) : ancestors
        return HStack(spacing: 2) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, ancestor in
                crumb(ancestor)
                separator
                if index == 0, shown.count < ancestors.count {
                    Text(verbatim: "…")
                    separator
                }
            }
            crumb(page).accessibilityAddTraits(.isSelected)
        }
        .lineLimit(1)
    }

    private var separator: some View {
        Text(verbatim: "/").foregroundStyle(.theme(Theme.placeholder)).accessibilityHidden(true)
    }

    private func crumb(_ page: Page) -> some View {
        Button { model.select(page.id) } label: {
            HStack(spacing: 4) {
                if page.icon != nil || page.database != nil { PageIcon(icon: page.icon, isDatabase: page.database != nil, size: 14) }
                Text(verbatim: displayTitle(page.title)).truncationMode(.tail)
            }
        }
        .buttonStyle(HoverButtonStyle())
    }
}

struct WelcomeView: View {
    @Environment(WorkspaceModel.self) private var model

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(verbatim: L("Wo sollen deine Notizen liegen?")).font(.title.bold())
            Text(verbatim: L("Wähle einen leeren Ordner oder einen vorhandenen Folio-Workspace. Der Ordner kann lokal auf diesem Mac oder in iCloud Drive liegen. Folio schreibt nur in den Ordner, den du auswählst."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 440)
            Button(L("Ordner auswählen")) { Panels.chooseWorkspace(for: model) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(40)
    }
}

struct EmptyPageView: View {
    @Environment(WorkspaceModel.self) private var model

    var body: some View {
        if model.tree == .init() {
            ContentUnavailableView {
                Label(L("Noch keine Seiten"), systemImage: "doc.text")
            } actions: {
                Button(L("Erste Seite anlegen")) { Task { await model.createPage() } }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView(L("Keine Seite ausgewählt"), systemImage: "doc.text")
        }
    }
}

struct SaveStatusView: View {
    @Environment(WorkspaceModel.self) private var model
    /// nil while no page is open.
    let pageID: UUID?

    var body: some View {
        let (text, symbol): (String, String) = switch model.overallStatus(of: pageID) {
        case .saving: (L("Speichert …"), "arrow.trianglehead.2.clockwise")
        case .saved: (L("Lokal gespeichert"), "checkmark.circle")
        case .conflict: (L("Konflikt"), "exclamationmark.triangle")
        case .failed: (L("Speichern fehlgeschlagen"), "xmark.octagon")
        }
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.system(size: 12))
            .foregroundStyle(.theme(Theme.secondaryText))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(L("Speicherstatus: \(text)"))
            // "Saving" and "saved" alternate constantly while typing; only a problem is announced.
            .onChange(of: model.overallStatus(of: pageID)) { _, status in
                switch status {
                case .conflict, .failed: Announcement.post(L("Speicherstatus: \(text)"))
                case .saved, .saving: break
                }
            }
    }
}
