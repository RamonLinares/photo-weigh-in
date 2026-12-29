import SwiftUI
import Photos
import UniformTypeIdentifiers

enum DownloadError: LocalizedError {
    case active, unavailable, incomplete
    var errorDescription: String? {
        switch self {
        case .active: return "Finish reviewing the download in the library window before deleting."
        case .unavailable: return "Photos could not provide all original resources."
        case .incomplete: return "The downloaded file was empty or its size did not match the original."
        }
    }
}

struct OriginalFile {
    let name: String
    let size: Int?
    let write: (URL) async throws -> Void

    static func copy(_ files: [OriginalFile], to folder: URL) async throws -> [URL] {
        guard !files.isEmpty else { throw DownloadError.unavailable }
        let fm = FileManager.default
        let staging = folder.appendingPathComponent(".PhotoWeighIn-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }

        // Verify every component before making any part of a Live Photo visible.
        var staged = [URL]()
        for (index, file) in files.enumerated() {
            let url = staging.appendingPathComponent(String(index))
            try await file.write(url)
            let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard bytes > 0, (file.size ?? 0) <= 0 || bytes == file.size else {
                throw DownloadError.incomplete
            }
            staged.append(url)
        }

        // Apply the same suffix to companion files if any of their names collide.
        var suffix = 1
        while true {
            var targets = [URL]()
            var used = Set<String>()
            for file in files {
                let safe = file.name.replacingOccurrences(of: "/", with: "_")
                    .replacingOccurrences(of: ":", with: "_").drop(while: { $0 == "." })
                let name = safe.isEmpty ? "Original" : String(safe)
                let ext = (name as NSString).pathExtension
                let stem = (name as NSString).deletingPathExtension
                var number = suffix
                while true {
                    let candidate = stem + (number == 1 ? "" : " (\(number))") + (ext.isEmpty ? "" : "." + ext)
                    let url = folder.appendingPathComponent(candidate)
                    if !used.contains(candidate.lowercased()) {
                        used.insert(candidate.lowercased())
                        targets.append(url)
                        break
                    }
                    number += 1
                }
            }
            if targets.contains(where: { fm.fileExists(atPath: $0.path) }) {
                suffix += 1
                continue
            }
            for (source, target) in zip(staged, targets) {
                try fm.moveItem(at: source, to: target)
            }
            return targets
        }
    }
}

struct Download: Identifiable {
    let id = UUID()
    let items: [Item]
    let folder: URL

    func copy(_ item: Item, progress: @escaping @Sendable (Double) -> Void) async throws -> [URL] {
        let options = PHFetchOptions()
        options.includeAllBurstAssets = true
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: options).firstObject
        else { throw DownloadError.unavailable }
        let resources = Item.originals(in: PHAssetResource.assetResources(for: asset))
        guard resources.contains(where: { $0.type == (item.video ? .video : .photo) }),
              !(item.kind == "Live Photo" || asset.mediaSubtypes.contains(.photoLive)) ||
              resources.contains(where: { $0.type == .pairedVideo })
        else { throw DownloadError.unavailable }
        let count = Double(resources.count)
        let files = resources.enumerated().map { index, resource in
            let fallback = "Original." + (resource.contentType.preferredFilenameExtension ?? "bin")
            return OriginalFile(name: resource.filename ?? fallback, size: resource.dataSize) { url in
                let request = PHAssetResourceRequestOptions()
                request.isNetworkAccessAllowed = true
                request.progressHandler = { fraction in progress((Double(index) + fraction) / count) }
                try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: request)
                progress(Double(index + 1) / count)
            }
        }
        return try await OriginalFile.copy(files, to: folder)
    }
}

struct DownloadSheet: View {
    let job: Download
    @Environment(\.dismiss) private var dismiss
    @State private var copied = 0
    @State private var fileCount = 0
    @State private var failures = [String]()
    @State private var progress = 0.0
    @State private var stopping = false
    @State private var finished = false
    private var processed: Int { copied + failures.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(finished ? (copied == job.items.count ? "Download complete" : "Download incomplete") : "Downloading originals…")
                .font(.title2.bold())
            Text(job.folder.path).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3).truncationMode(.middle)
            if !finished, processed < job.items.count {
                Text("Item \(processed + 1) of \(job.items.count) · \(job.items[processed].name)").lineLimit(1).truncationMode(.middle)
                ProgressView(value: progress, total: Double(job.items.count))
            }
            Text("Copied \(copied) of \(job.items.count) items · \(fileCount) files")
            if finished && processed < job.items.count {
                Text("\(job.items.count - processed) items were not started.")
            }
            if !failures.isEmpty {
                Text("Couldn’t fully copy \(failures.count) items").foregroundStyle(.orange)
                ScrollView {
                    Text(failures.joined(separator: "\n")).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 115)
            }
            HStack {
                if finished {
                    Button("Show in Finder") { NSWorkspace.shared.open(job.folder) }
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Spacer()
                    Button(stopping ? "Stopping…" : "Stop After Current Item") { stopping = true }.disabled(stopping)
                }
            }
        }
        .padding(24).frame(width: 470).interactiveDismissDisabled(!finished)
        .task {
            for (index, item) in job.items.enumerated() {
                if stopping || Task.isCancelled { break }
                do {
                    let urls = try await job.copy(item) { fraction in
                        Task { @MainActor in
                            progress = max(progress, Double(index) + min(1, fraction))
                        }
                    }
                    copied += 1
                    fileCount += urls.count
                } catch {
                    failures.append("\(item.name) — \(error.localizedDescription)")
                }
                progress = Double(index + 1)
            }
            finished = true
        }
    }
}
