import PhotosUI
import SwiftUI

/// Filter chips plus a grid of backdrop tiles, led by an Import tile. Tapping a tile adds it to
/// (or removes it from) the set guests pick from; each chosen tile shows its place in that set.
/// Long-press an imported backdrop to delete it (with confirmation).
struct BackdropPickerView: View {
    @Bindable var model: SetupModel

    @State private var pickerItem: PhotosPickerItem?
    @State private var isImporting = false
    @State private var pendingDelete: Backdrop?

    private let columns = [GridItem(.adaptive(minimum: Constants.Setup.backdropTileMinWidth),
                                    spacing: Constants.Setup.backdropTileSpacing, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: Constants.Setup.fieldSpacing) {
            BackdropFilterChips(selection: $model.filter)
            LazyVGrid(columns: columns, spacing: Constants.Setup.backdropTileSpacing) {
                importTile
                ForEach(model.backdrops) { backdrop in
                    BackdropTile(
                        backdrop: backdrop,
                        url: model.dependencies.backdropLibrary.imageURL(for: backdrop.id),
                        selectionNumber: model.selectionNumber(for: backdrop.id),
                        onSelect: { model.toggleBackdrop(id: backdrop.id) },
                        onDelete: backdrop.isDeletable ? { pendingDelete = backdrop } : nil
                    )
                }
            }
            if model.filter == .mine, model.backdrops.isEmpty {
                Text("Photos you import appear here. Tap Import to add one from your library.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await importPhoto(item) }
        }
        .alert(deleteTitle, isPresented: isConfirmingDelete, presenting: pendingDelete) { backdrop in
            Button("Delete", role: .destructive) { delete(backdrop) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes it from this iPad. Photos already taken are not affected.")
        }
    }

    private var importTile: some View {
        PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
            VStack(spacing: AdminStyle.Spacing.medium) {
                if isImporting {
                    ProgressView()
                } else {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: AdminStyle.Size.importIcon))
                }
                Text(isImporting ? "Importing…" : "Import")
                    .font(.headline)
            }
            .foregroundStyle(Color.accentColor)
            .frame(maxWidth: .infinity)
            .aspectRatio(Constants.Compositing.photoAspectRatio, contentMode: .fit)
            .background(
                RoundedRectangle(cornerRadius: Constants.Setup.backdropTileCornerRadius)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: AdminStyle.Size.emphasisBorderWidth, dash: AdminStyle.Size.importTileDash)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isImporting)
        .accessibilityLabel("Import a strip background from Photos")
    }

    private var deleteTitle: String {
        "Delete “\(pendingDelete?.name ?? "background")”?"
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func delete(_ backdrop: Backdrop) {
        model.deleteBackdrop(id: backdrop.id)
        BackdropThumbnailLoader.shared.evict(id: backdrop.id)
        pendingDelete = nil
    }

    /// Loads the picked photo, downsizes it off the main thread, then hands the small JPEG to the model.
    private func importPhoto(_ item: PhotosPickerItem) async {
        isImporting = true
        defer {
            isImporting = false
            pickerItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                model.errorMessage = BackdropLibraryError.unreadableImage.userMessage
                return
            }
            try CustomBackdropStore.validateImportSize(byteCount: data.count)   // Before decoding anything.
            let jpeg = await Task.detached(priority: .userInitiated) {
                CustomBackdropStore.downscaledJPEG(from: data)
            }.value
            guard let jpeg else {
                model.errorMessage = BackdropLibraryError.unreadableImage.userMessage
                return
            }
            model.importBackdrop(jpegData: jpeg)
        } catch let error as BackdropLibraryError {
            model.errorMessage = error.userMessage
        } catch {
            AppLog.backdrops.error("Photo load failed: \(error.localizedDescription, privacy: .public)")
            model.errorMessage = "That photo could not be loaded. If it's in iCloud, check the connection and try again."
        }
    }
}

/// One backdrop in the grid: thumbnail, name, and (when chosen) a ring and its number in the set.
struct BackdropTile: View {
    let backdrop: Backdrop
    let url: URL?
    /// 1-based place in the guests' set; `nil` when not chosen. Number 1 is the default.
    let selectionNumber: Int?
    private var isSelected: Bool { selectionNumber != nil }
    let onSelect: () -> Void
    /// Non-nil for imported backdrops.
    let onDelete: (() -> Void)?

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: AdminStyle.Spacing.small) {
                BackdropThumbnailView(backdropID: backdrop.id, url: url)
                    .clipShape(RoundedRectangle(cornerRadius: Constants.Setup.backdropTileCornerRadius))
                    .overlay { selectionRing }
                    .overlay(alignment: .topTrailing) { numberBadge }
                Text(backdrop.name)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .lineLimit(AdminStyle.Text.tileNameLineLimit)
                    .foregroundStyle(.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let onDelete {
                Button("Delete Background…", systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
        .accessibilityLabel(backdrop.name)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityActions {
            if let onDelete { Button("Delete", action: onDelete) }
        }
    }

    private var selectionRing: some View {
        RoundedRectangle(cornerRadius: Constants.Setup.backdropTileCornerRadius)
            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(AdminStyle.Opacity.tileBorder),
                          lineWidth: isSelected ? Constants.Setup.selectionRingWidth : AdminStyle.Size.borderWidth)
    }

    @ViewBuilder private var numberBadge: some View {
        if let selectionNumber {
            Text("\(selectionNumber)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: AdminStyle.Size.selectionBadge, minHeight: AdminStyle.Size.selectionBadge)
                .background(Circle().fill(Color.accentColor))
                .overlay(Circle().strokeBorder(.white, lineWidth: AdminStyle.Size.borderWidth))
                .padding(AdminStyle.Spacing.small)
                .accessibilityHidden(true)
        }
    }

    private var accessibilityValue: String {
        let kind = backdrop.isDeletable ? "Imported" : backdrop.category.displayName
        guard let selectionNumber else { return kind }
        return selectionNumber == 1 ? "\(kind), number 1, the default" : "\(kind), number \(selectionNumber)"
    }
}

#Preview("Backdrop picker") {
    let services = AppServices.fakes()
    ScrollView {
        BackdropPickerView(model: SetupModel(dependencies: .live(services))).padding()
    }
}
