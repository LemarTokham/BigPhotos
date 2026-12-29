import SwiftUI
import Photos
import AVKit

nonisolated struct MediaItem: Identifiable {
    let id: String
    let name: String
    let bytes: Int
}

@concurrent nonisolated func scanLibrary(onProgress: @MainActor @Sendable (Double) -> Void) async -> [MediaItem] {
    let assets = PHAsset.fetchAssets(with: PHAssetMediaType.video, options: nil)
    var items: [MediaItem] = []
    
    for index in 0..<assets.count {
        let asset = assets.object(at: index)
        let resources = PHAssetResource.assetResources(for: asset)
        let total = resources.compactMap { $0.dataSize }.reduce(0, +)
        let name = resources.first?.filename ?? "Unknown"
        items.append(MediaItem(id: asset.localIdentifier, name: name, bytes: total))
        if index % 50 == 0 {
            await onProgress(Double(index + 1) / Double(assets.count))
        }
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
    
    @State private var message = ""
    @State private var items: [MediaItem] = []
    @State private var selected: Set<String> = []
    @State private var previewing: MediaItem?
    @State private var isScanning = true
    @State private var progress = 0.0
    var selectedBytes: Int {
        items
            .filter {selected.contains($0.id)}
            .reduce(0) {sum, item in sum + item.bytes}
    }
    
    var body: some View {
        NavigationStack {
            List(items, selection: $selected) {item in
                HStack {
                    Button {
                        previewing = item
                    } label: {
                        Thumbnail(id: item.id)
                            .overlay {
                                Image(systemName: "play.circle.fill").foregroundStyle(.white)
                            }
                    }
                    .buttonStyle(.borderless)
                    
                    Button {
                        if selected.contains(item.id) {
                            selected.remove(item.id)
                        }else {
                            selected.insert(item.id)
                        }
                    } label: {
                        HStack {
                            Text(item.name)
                            Spacer()
                            Text(Int64(item.bytes).formatted(.byteCount(style: .file)))
                            Image(systemName: selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.primary)
                }
            }
            .navigationTitle(message)
            .overlay {
                if isScanning { ScanningView(progress: progress)}
            }
            .sheet(item: $previewing) { item in
                VideoPreview(id: item.id)
            }
            .toolbar {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Delete \(selected.count) ( \(Int64(selectedBytes).formatted(.byteCount(style: .file))))", role: .destructive) {
                        Task { await deleteSelected() }
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        
            .task{
                let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                if status == .authorized || status == .limited {
                    items = await scanLibrary { value in progress = value}
                    isScanning = false
                    print("Scan finished")
                    message = "You have \(items.count) items "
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


@concurrent nonisolated func loadVideo(id: String) async -> AVAsset? {
    let found = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
    guard let asset = found.firstObject else { return nil }

    let options = PHVideoRequestOptions()
    options.isNetworkAccessAllowed = true

    return await withCheckedContinuation { continuation in
        PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
            continuation.resume(returning: video)
        }
    }
}


struct VideoPreview: View {
    
    let id: String
    @State private var player: AVPlayer?
    
    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView("Loading video...")
            }
        }
        .task(id: id) {
            if let video = await loadVideo(id: id){
                player = AVPlayer(playerItem:  AVPlayerItem(asset: video))
                player?.play()
            }
        }
        .onDisappear { player?.pause() }
    }
    
}


struct ScanningView: View {
    let progress: Double
    
    let phrases = [
        "Rummaging...",
        "Weighing pixels...",
        "Hunting chonky videos...",
        "Counting blurry selfies...",
        "Sniffing out screenshots..."
    ]
    @State private var phrase = "Rummaging..."
    
    var body: some View {
        ProgressView(phrase, value: progress)
            .padding()
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.5))
                    phrase = phrases.randomElement() ?? phrase
                }
            }
    }
}
