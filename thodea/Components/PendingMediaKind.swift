//
//  PendingMediaKind.swift
//  thodea
//
//  Created by Nikolay Pevnev on 12/27/26.
//

import Foundation
import SwiftUI
import UIKit
import AVFoundation
import Network
import FirebaseAuth
import FirebaseFirestore
import FirebaseDatabase

enum PendingMediaKind: String, Codable, Sendable {
    case image
    case video
}

struct PendingPostJob: Codable, Identifiable, Sendable {
    let id: String
    let username: String
    let email: String
    let message: String
    let mediaKind: PendingMediaKind
    let mediaFilename: String
    let mimeType: String
    let assetWidth: Int?
    let assetHeight: Int?
    var reservedPostId: Int?
    var pendingAssetUrl: String?
    var pendingBunnyVideoId: String?
    var pendingPosterUrl: String?
    var uploadedAssetUrl: String?
    let createdAt: Date
}

struct ActivePostUploadUI: Identifiable, Sendable {
    let id: String
    var messageSnippet: String
    var thumbnailData: Data?
    var progress: Double
    var statusText: String
    var isFailed: Bool
}

@MainActor
final class BackgroundPostUploadManager: NSObject, ObservableObject, URLSessionTaskDelegate, URLSessionDelegate {
    static let shared = BackgroundPostUploadManager()
    static let sessionIdentifier = "com.thodea.postBackgroundUpload"

    @Published var activeUploads: [ActivePostUploadUI] = []
    var backgroundSessionCompletionHandler: (() -> Void)?

    private let pathMonitor = NWPathMonitor()
    private var isNetworkAvailable = true
    private var hasInitialNetworkStatus = false
    private var isResumingPending = false
    private var startingJobIDs = Set<String>()
    private var activeTaskIDByJob: [String: Int] = [:]

    private lazy var backgroundSession: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.waitsForConnectivity = true
        config.shouldUseExtendedBackgroundIdleMode = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private override init() {
        super.init()
        _ = backgroundSession // Reconnect any background URLSession tasks on launch
        startNetworkMonitor()
        Task {
            await restorePendingJobs()
        }
    }

    // MARK: - Enqueue New Media Post

    func enqueueMediaPost(
        username: String,
        email: String,
        message: String,
        image: UIImage?,
        videoURL: URL?,
        videoDimensions: (width: Int, height: Int)?
    ) async throws {
        let jobId = UUID().uuidString
        let jobDir = directory(for: jobId)
        try FileManager.default.createDirectory(at: jobDir, withIntermediateDirectories: true)

        let mediaKind: PendingMediaKind
        let filename: String
        let mimeType: String
        var width: Int?
        var height: Int?
        var thumbData: Data?

        if let uiImage = image {
            guard let compressed = uiImage.jpegData(compressionQuality: 0.80) else {
                throw UploadError.compressionFailed
            }
            guard compressed.count <= 5 * 1024 * 1024 else {
                throw NSError(domain: "PostError", code: 413, userInfo: [NSLocalizedDescriptionKey: "Image size exceeds 5MB, try smaller size."])
            }
            mediaKind = .image
            filename = "asset.jpg"
            mimeType = "image/jpeg"
            width = Int((uiImage.size.width * uiImage.scale).rounded())
            height = Int((uiImage.size.height * uiImage.scale).rounded())
            try compressed.write(to: jobDir.appendingPathComponent(filename), options: .atomic)
            thumbData = uiImage.preparingThumbnail(of: CGSize(width: 100, height: 100))?.jpegData(compressionQuality: 0.7) ?? compressed
        } else if let videoURL = videoURL {
            if let size = (try? videoURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
               size > 125 * 1024 * 1024 {
                throw NSError(domain: "PostError", code: 413, userInfo: [NSLocalizedDescriptionKey: "Video size exceeds 125MB, try smaller size."])
            }
            let ext = videoURL.pathExtension.isEmpty ? "mp4" : videoURL.pathExtension.lowercased()
            mediaKind = .video
            filename = "asset.\(ext)"
            mimeType = "video/\(ext == "mov" ? "mp4" : ext)"
            width = videoDimensions?.width
            height = videoDimensions?.height

            let destURL = jobDir.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: videoURL, to: destURL)
            thumbData = await Self.generateVideoThumbnail(from: destURL)
        } else {
            return
        }

        if let thumbData {
            try? thumbData.write(to: jobDir.appendingPathComponent("thumb.jpg"), options: .atomic)
        }

        let job = PendingPostJob(
            id: jobId,
            username: username,
            email: email,
            message: message,
            mediaKind: mediaKind,
            mediaFilename: filename,
            mimeType: mimeType,
            assetWidth: width,
            assetHeight: height,
            reservedPostId: nil,
            pendingAssetUrl: nil,
            pendingBunnyVideoId: nil,
            pendingPosterUrl: nil,
            uploadedAssetUrl: nil,
            createdAt: Date()
        )
        try saveJob(job)

        let snippet = message.trimmingCharacters(in: .whitespacesAndNewlines)
        activeUploads.insert(
            ActivePostUploadUI(
                id: jobId,
                messageSnippet: snippet.isEmpty ? (mediaKind == .video ? "Video post" : "Photo post") : snippet,
                thumbnailData: thumbData,
                progress: 0.0,
                statusText: "Preparing...",
                isFailed: false
            ),
            at: 0
        )

        Task {
            await startOrResumeJob(jobId: jobId)
        }
    }

    // MARK: - Retry / Cancel / Restore

    func retryJob(_ jobId: String) {
        updateUI(jobId: jobId) {
            $0.isFailed = false
            $0.progress = 0.0
            $0.statusText = "Retrying..."
        }
        Task {
            await startOrResumeJob(jobId: jobId)
        }
    }

    func cancelJob(_ jobId: String) {
        Task {
            activeTaskIDByJob.removeValue(forKey: jobId)
            startingJobIDs.remove(jobId)
            let tasks = await backgroundSession.allTasks
            for task in tasks where task.taskDescription == jobId {
                task.cancel()
            }
            removeJobArtifacts(jobId: jobId)
            activeUploads.removeAll { $0.id == jobId }
        }
    }

    func restorePendingJobs() async {
        guard !isResumingPending else { return }
        isResumingPending = true
        defer { isResumingPending = false }

        let jobs = loadAllSavedJobs().sorted { $0.createdAt > $1.createdAt }
        guard !jobs.isEmpty else { return }

        let existingTasks = await backgroundSession.allTasks
        var runningTaskByJob: [String: URLSessionTask] = [:]
        for task in existingTasks {
            guard let desc = task.taskDescription else { continue }
            if task.state == .running || task.state == .suspended {
                if runningTaskByJob[desc] == nil {
                    runningTaskByJob[desc] = task
                } else {
                    task.cancel() // Deduplicate any extra stale task
                }
            }
        }

        for job in jobs {
            let existingTask = runningTaskByJob[job.id]
            if let existingTask {
                activeTaskIDByJob[job.id] = existingTask.taskIdentifier
            }

            let initialProgress: Double
            let initialText: String
            if job.uploadedAssetUrl != nil {
                initialProgress = 1.0
                initialText = "Finalizing..."
            } else if let existingTask, existingTask.countOfBytesExpectedToSend > 0 {
                let ratio = min(Double(existingTask.countOfBytesSent) / Double(existingTask.countOfBytesExpectedToSend), 0.99)
                initialProgress = ratio
                initialText = "Uploading: \(Int(ratio * 100))%"
            } else {
                initialProgress = 0.0
                initialText = isNetworkAvailable ? "Resuming..." : "Waiting for network..."
            }

            if !activeUploads.contains(where: { $0.id == job.id }) {
                let thumbData = try? Data(contentsOf: directory(for: job.id).appendingPathComponent("thumb.jpg"))
                let snippet = job.message.trimmingCharacters(in: .whitespacesAndNewlines)
                activeUploads.append(
                    ActivePostUploadUI(
                        id: job.id,
                        messageSnippet: snippet.isEmpty ? (job.mediaKind == .video ? "Video post" : "Photo post") : snippet,
                        thumbnailData: thumbData,
                        progress: initialProgress,
                        statusText: initialText,
                        isFailed: false
                    )
                )
            }

            if job.uploadedAssetUrl != nil {
                await finalizeFirebaseAndMongoDB(jobId: job.id)
            } else if existingTask == nil, isNetworkAvailable {
                await startOrResumeJob(jobId: job.id)
            }
        }
    }

    // MARK: - Execution Pipeline

    private func startOrResumeJob(jobId: String) async {
        guard !startingJobIDs.contains(jobId) else { return }
        startingJobIDs.insert(jobId)
        defer { startingJobIDs.remove(jobId) }

        guard var job = loadJob(jobId: jobId) else { return }

        if job.uploadedAssetUrl != nil {
            await finalizeFirebaseAndMongoDB(jobId: jobId)
            return
        }

        // Cancel any lingering tasks for this jobId before launching a fresh upload task
        let existingTasks = await backgroundSession.allTasks
        for oldTask in existingTasks where oldTask.taskDescription == jobId {
            oldTask.cancel()
        }

        guard let firebaseUser = Auth.auth().currentUser else {
            markFailed(jobId: jobId, text: "Sign in required to resume")
            return
        }

        do {
            let token = try await firebaseUser.getIDToken()

            // Reserve postId once and persist so retries never burn extra IDs
            let postId: Int
            if let existingId = job.reservedPostId {
                postId = existingId
            } else {
                postId = try await Self.incrementThoughtID()
                job.reservedPostId = postId
                try saveJob(job)
            }

            let fileURL = directory(for: jobId).appendingPathComponent(job.mediaFilename)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                cancelJob(jobId)
                return
            }

            let uploadRequest: URLRequest
            switch job.mediaKind {
            case .image:
                let timestamp = Int(Date().timeIntervalSince1970 * 1000)
                let storagePath = "thoughts/-\(postId)/asset\(timestamp).jpg"
                let sign = try await Self.signImageUpload(path: storagePath, email: job.email, token: token)
                job.pendingAssetUrl = sign.cdnUrl
                try saveJob(job)

                guard let url = URL(string: sign.uploadUrl) else { throw URLError(.badURL) }
                var req = URLRequest(url: url)
                req.httpMethod = "PUT"
                req.setValue(sign.accessKey, forHTTPHeaderField: "AccessKey")
                req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                uploadRequest = req

            case .video:
                let timestamp = Int(Date().timeIntervalSince1970 * 1000)
                let ext = fileURL.pathExtension.lowercased()
                let sign = try await Self.signVideoUpload(title: "\(timestamp).\(ext)", collectionName: "thoughts", email: job.email, token: token)
                job.pendingAssetUrl = sign.cdnUrl
                job.pendingBunnyVideoId = sign.videoId
                job.pendingPosterUrl = "https://\(AppConfig.streamPullZone)/\(sign.videoId)/thumbnail.jpg"
                try saveJob(job)

                guard let url = URL(string: "https://video.bunnycdn.com/library/\(sign.libraryId)/videos/\(sign.videoId)") else {
                    throw URLError(.badURL)
                }
                var req = URLRequest(url: url)
                req.httpMethod = "PUT"
                req.setValue(sign.accessKey, forHTTPHeaderField: "AccessKey")
                req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                uploadRequest = req
            }

            let task = backgroundSession.uploadTask(with: uploadRequest, fromFile: fileURL)
            task.taskDescription = jobId
            activeTaskIDByJob[jobId] = task.taskIdentifier

            updateUI(jobId: jobId) {
                $0.isFailed = false
                $0.progress = 0.0
                $0.statusText = "Uploading: 0%"
            }

            task.resume()
        } catch {
            if Self.isTransientNetworkError(error) {
                updateUI(jobId: jobId) {
                    $0.isFailed = false
                    $0.statusText = "Waiting for network..."
                }
            } else {
                markFailed(jobId: jobId, text: "Upload failed")
            }
        }
    }

    private func finalizeFirebaseAndMongoDB(jobId: String) async {
        guard let job = loadJob(jobId: jobId),
              let postId = job.reservedPostId,
              let assetUrl = job.uploadedAssetUrl,
              let firebaseUser = Auth.auth().currentUser else {
            return
        }

        updateUI(jobId: jobId) {
            $0.progress = 1.0
            $0.isFailed = false
            $0.statusText = "Finalizing..."
        }

        do {
            let token = try await firebaseUser.getIDToken()
            let postPathId = "-\(postId)"
            let mentionNames = Self.extractMentionUsernames(from: job.message)
            let mentionIDs = try await Self.resolveMentionUserIDs(for: mentionNames)
            let firstUrl = Self.extractFirstURL(from: job.message)

            async let rtdbTask: Void = Self.writeRTDBPost(postId: postId, postPathId: postPathId, username: job.username)
            async let firestoreTask: Void = Self.writeFirestorePost(
                postId: postId,
                postPathId: postPathId,
                job: job,
                assetUrl: assetUrl,
                mentions: mentionIDs,
                firstUrl: firstUrl
            )
            _ = try await (rtdbTask, firestoreTask)

            try await Self.syncPostToMongoDB(postId: postId, email: job.email, token: token)

            activeTaskIDByJob.removeValue(forKey: jobId)
            removeJobArtifacts(jobId: jobId)
            activeUploads.removeAll { $0.id == jobId }
            ThoughtsCache.shared.invalidate(username: job.username)
            NotificationCenter.default.post(
                name: .thoughtCreated,
                object: nil,
                userInfo: ["username": job.username, "incrementThoughtsCount": true]
            )
        } catch {
            if Self.isTransientNetworkError(error) {
                updateUI(jobId: jobId) {
                    $0.isFailed = false
                    $0.statusText = "Waiting for network..."
                }
            } else {
                markFailed(jobId: jobId, text: "Upload failed")
            }
        }
    }

    // MARK: - URLSession Background Delegates

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard let jobId = task.taskDescription, totalBytesExpectedToSend > 0 else { return }
        let taskID = task.taskIdentifier
        let ratio = min(Double(totalBytesSent) / Double(totalBytesExpectedToSend), 0.99)

        Task { @MainActor in
            if let activeID = self.activeTaskIDByJob[jobId], activeID != taskID {
                return // Ignore callbacks from superseded/cancelled tasks
            }
            self.activeTaskIDByJob[jobId] = taskID

            self.updateUI(jobId: jobId) {
                let monotonic = max($0.progress, ratio)
                let oldPct = Int($0.progress * 100)
                let newPct = Int(monotonic * 100)
                guard newPct != oldPct || monotonic - $0.progress >= 0.01 || $0.isFailed else { return }
                $0.isFailed = false
                $0.progress = monotonic
                $0.statusText = "Uploading: \(newPct)%"
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        guard let jobId = task.taskDescription else { return }
        let taskID = task.taskIdentifier
        Task { @MainActor in
            if let activeID = self.activeTaskIDByJob[jobId], activeID != taskID { return }
            self.updateUI(jobId: jobId) {
                $0.isFailed = false
                $0.statusText = "Waiting for network..."
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let jobId = task.taskDescription else { return }
        let taskID = task.taskIdentifier
        let statusCode = (task.response as? HTTPURLResponse)?.statusCode ?? -1
        let isSuccess = (error == nil) && (200...299).contains(statusCode)
        let isCancelled = (error as NSError?)?.code == NSURLErrorCancelled
        let isTransient = error.map(Self.isTransientNetworkError) ?? false

        Task { @MainActor in
            if isCancelled { return }
            if let activeID = self.activeTaskIDByJob[jobId], activeID != taskID { return }
            self.activeTaskIDByJob.removeValue(forKey: jobId)

            guard var job = self.loadJob(jobId: jobId) else { return }

            if isSuccess, let cdnUrl = job.pendingAssetUrl {
                job.uploadedAssetUrl = cdnUrl
                try? self.saveJob(job)
                await self.finalizeFirebaseAndMongoDB(jobId: jobId)
            } else if isTransient {
                self.updateUI(jobId: jobId) {
                    $0.isFailed = false
                    $0.statusText = "Waiting for network..."
                }
            } else {
                self.markFailed(jobId: jobId, text: "Upload failed")
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            self.backgroundSessionCompletionHandler?()
            self.backgroundSessionCompletionHandler = nil
        }
    }

    // MARK: - Network Monitor

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let available = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.hasInitialNetworkStatus {
                    self.hasInitialNetworkStatus = true
                    self.isNetworkAvailable = available
                    return
                }
                let recovered = !self.isNetworkAvailable && available
                self.isNetworkAvailable = available
                if recovered {
                    await self.retryPendingAfterReconnect()
                }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.thodea.uploadNetworkMonitor"))
    }

    private func retryPendingAfterReconnect() async {
        let jobs = loadAllSavedJobs()
        guard !jobs.isEmpty else { return }
        let runningIDs = Set(await backgroundSession.allTasks.filter { $0.state == .running }.compactMap(\.taskDescription))

        for job in jobs {
            if job.uploadedAssetUrl != nil {
                await finalizeFirebaseAndMongoDB(jobId: job.id)
            } else if !runningIDs.contains(job.id),
                      let ui = activeUploads.first(where: { $0.id == job.id }),
                      !ui.isFailed {
                await startOrResumeJob(jobId: job.id)
            }
        }
    }

    // MARK: - Disk Persistence & UI Helpers

    private var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("PendingPostUploads", isDirectory: true)
    }

    private func directory(for jobId: String) -> URL {
        rootDirectory.appendingPathComponent(jobId, isDirectory: true)
    }

    private func saveJob(_ job: PendingPostJob) throws {
        let dir = directory(for: job.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(job)
        try data.write(to: dir.appendingPathComponent("job.json"), options: .atomic)
    }

    private func loadJob(jobId: String) -> PendingPostJob? {
        let url = directory(for: jobId).appendingPathComponent("job.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PendingPostJob.self, from: data)
    }

    private func loadAllSavedJobs() -> [PendingPostJob] {
        guard let dirs = try? FileManager.default.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: nil) else {
            return []
        }
        return dirs.compactMap { dir in
            let url = dir.appendingPathComponent("job.json")
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(PendingPostJob.self, from: data)
        }
    }

    private func removeJobArtifacts(jobId: String) {
        try? FileManager.default.removeItem(at: directory(for: jobId))
    }

    private func updateUI(jobId: String, mutate: (inout ActivePostUploadUI) -> Void) {
        guard let idx = activeUploads.firstIndex(where: { $0.id == jobId }) else { return }
        mutate(&activeUploads[idx])
    }

    private func markFailed(jobId: String, text: String) {
        updateUI(jobId: jobId) {
            $0.isFailed = true
            $0.statusText = text
        }
    }

    // MARK: - Static Network & Firebase Helpers

    nonisolated private static func isTransientNetworkError(_ error: Error) -> Bool {
        let code = (error as NSError).code
        return [
            NSURLErrorNotConnectedToInternet,
            NSURLErrorNetworkConnectionLost,
            NSURLErrorTimedOut,
            NSURLErrorCannotConnectToHost,
            NSURLErrorDataNotAllowed
        ].contains(code)
    }

    nonisolated private static func generateVideoThumbnail(from url: URL) async -> Data? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 120, height: 120)
        if let cgImage = try? await generator.image(at: CMTime(seconds: 0, preferredTimescale: 60)).image {
            return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.7)
        }
        return nil
    }

    nonisolated private static func signImageUpload(path: String, email: String, token: String) async throws -> BunnyAuthResponse {
        guard let url = URL(string: "https://www.thodea.com/api/upload/sign") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["path": path, "email": email])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(BunnyAuthResponse.self, from: data)
    }

    nonisolated private static func signVideoUpload(
        title: String,
        collectionName: String,
        email: String,
        token: String
    ) async throws -> BunnyUploadService.BunnyVideoAuthResponse {
        guard let url = URL(string: "https://www.thodea.com/api/upload/video-sign") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "title": title,
            "collectionName": collectionName,
            "email": email
        ])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(BunnyUploadService.BunnyVideoAuthResponse.self, from: data)
    }

    nonisolated private static func incrementThoughtID() async throws -> Int {
        let ref = Database.database().reference().child("thoughtID")
        return try await withCheckedThrowingContinuation { continuation in
            ref.runTransactionBlock({ currentData in
                let current = (currentData.value as? NSNumber)?.intValue ?? 0
                currentData.value = current + 1
                return TransactionResult.success(withValue: currentData)
            }) { error, committed, snapshot in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if committed, let postId = (snapshot?.value as? NSNumber)?.intValue {
                    continuation.resume(returning: postId)
                } else {
                    continuation.resume(throwing: NSError(domain: "PostError", code: -1, userInfo: [NSLocalizedDescriptionKey: "Transaction failed"]))
                }
            }
        }
    }

    nonisolated private static func writeRTDBPost(postId: Int, postPathId: String, username: String) async throws {
        let updates: [String: Any] = [
            "user/\(username)/thoughts": ServerValue.increment(1),
            "totalThoughts": ServerValue.increment(1),
            "thoughts/\(postPathId)": [
                "postId": -postId,
                "createdAt": ServerValue.timestamp(),
                "createdBy": username,
                "loves": 0,
                "comments": 0,
                "seen": 0,
                "clicked": 0
            ]
        ]
        try await Database.database().reference().updateChildValues(updates)
    }

    nonisolated private static func writeFirestorePost(
        postId: Int,
        postPathId: String,
        job: PendingPostJob,
        assetUrl: String,
        mentions: [String],
        firstUrl: String?
    ) async throws {
        var data: [String: Any] = [
            "message": job.message,
            "createdBy": job.username,
            "createdAt": Timestamp(date: Date()),
            "postId": -postId,
            "mentions": mentions,
            "firstUrl": firstUrl ?? NSNull(),
            "assetUrl": assetUrl,
            "assetType": job.mimeType
        ]
        if let videoId = job.pendingBunnyVideoId {
            data["bunnyVideoId"] = videoId
        }
        if let posterUrl = job.pendingPosterUrl {
            data["posterUrl"] = posterUrl
        }
        if let w = job.assetWidth, let h = job.assetHeight,
           (1...10000).contains(w), (1...10000).contains(h) {
            data["assetWidth"] = w
            data["assetHeight"] = h
        }
        try await Firestore.firestore()
            .collection("user")
            .document(job.username)
            .collection("thoughts")
            .document(postPathId)
            .setData(data)
    }

    nonisolated private static func syncPostToMongoDB(postId: Int, email: String, token: String) async throws {
        guard let url = URL(string: "https://www.thodea.com/api/mdb") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["postId": -postId, "email": email])
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }

    nonisolated private static func extractMentionUsernames(from text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for word in text.components(separatedBy: .whitespacesAndNewlines) where word.hasPrefix("@") {
            let raw = String(word.dropFirst())
            if let range = raw.range(of: "[a-zA-Z0-9]+", options: .regularExpression) {
                let cleaned = String(raw[range])
                if !cleaned.isEmpty && seen.insert(cleaned).inserted {
                    result.append(cleaned)
                }
            }
        }
        return result
    }

    nonisolated private static func resolveMentionUserIDs(for usernames: [String]) async throws -> [String] {
        guard !usernames.isEmpty else { return [] }
        let db = Firestore.firestore()
        var ids: [String] = []
        for start in stride(from: 0, to: usernames.count, by: 30) {
            let slice = Array(usernames[start..<min(start + 30, usernames.count)])
            let snap = try await db.collection("user").whereField("username", in: slice).getDocuments()
            ids.append(contentsOf: snap.documents.map(\.documentID))
        }
        return ids
    }

    nonisolated private static func extractFirstURL(from text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, options: [], range: range)
            .compactMap(\.url)
            .first {
                let scheme = $0.scheme?.lowercased()
                return scheme == "http" || scheme == "https"
            }?.absoluteString
    }
}
