import SwiftUI
import Photos

nonisolated struct MediaItem: Identifiable {
    let id: String
    let name: String
    let bytes: Int
}

@concurrent nonisolated func scanLibrary() async -> [MediaItem] {
    let assets = PHAsset.fetchAssets(with: nil)
    var items: [MediaItem] = []
    
    for index in 0..<assets.count {
        let asset = assets.object(at: index)
        let resources = PHAssetResource.assetResources(for: asset)
        let total = resources.compactMap { $0.dataSize }.reduce(0, +)
        let name = resources.first?.filename ?? "Unknown"
        items.append(MediaItem(id: asset.localIdentifier, name: name, bytes: total))
    }
    
    return items.sorted { $0.bytes > $1.bytes}
}


@concurrent nonisolated func deleteItems(ids: [String]) async throws {
    try await PHPhotoLibrary.shared().performChanges {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        PHAssetChangeRequest.deleteAssets(assets)
    }
}


struct ContentView: View {
    
    @State private var message = "Scanning..."
    @State private var items: [MediaItem] = []
    @State private var selected: Set<String> = []
    
    var body: some View {
        NavigationStack {
            List(items, selection: $selected) {item in
                HStack {
                    Thumbnail(id: item.id)
                    Text(item.name)
                    Spacer()
                    Text(Int64(item.bytes).formatted(.byteCount(style: .file)))
                }
            }
            .navigationTitle(message)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
                    ToolbarItem(placement: .bottomBar) {
                    Button("Delete \(selected.count)", role: .destructive) {
                        Task { await deleteSelected() }
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        
            .task{
                let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                if status == .authorized || status == .limited {
                    items = await scanLibrary()
                    message = "You have \(items.count) items"
                } else {
                    message = "No access. Enable in settings."
                }
            }
    }
    
    func deleteSelected() async {
        do {
            try await deleteItems(ids: Array(selected))
            items.removeAll {selected.contains($0.id)}
            selected = []
            message = "\(items.count) items"
        } catch {
            print("Not deleted: \(error)")
        }
    }
}

struct Thumbnail: View {
    let id: String
    @State private var image: UIImage?
    
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.gray.opacity(0.2)
            }
        }
        .frame(width: 60, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .onAppear(perform: load)
    }
    func load() {
        let found = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let asset = found.firstObject else { return }
        
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: (CGSize(width: 180, height: 180)),
            contentMode: .aspectFill,
            options: options
        ) { result, _ in if let result {image = result}}
    }
}




