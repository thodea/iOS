//
//  PostView.swift
//  thodea
//
//  Created by Nikolay Pevnev on 12/22/24.
//

import SwiftUI
import Combine
import AVKit
import PhotosUI
import FirebaseAuth
import FirebaseFirestore
import FirebaseDatabase

struct PostView: View {
    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var viewModel: AuthViewModel
    @EnvironmentObject var bunnyService: BunnyUploadService
    @Binding var selectedNavItem: String

    @State private var message: String = ""
    @State private var postIsUploading: Bool = false
    @State private var postErrorMessage: String? = nil
    @State private var canPost: Bool = false
    @State private var image: UIImage? = nil
    @State private var videoURL: URL? = nil
    @State private var videoThumb: UIImage? = nil
    @State private var dropDownUsers: [User] = [] // Replace `User` with your model
    @State private var selectedOption: Int? = nil
    @State private var isLengthExceeded: Bool = false
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var videoAspectRatio: CGFloat = 16 / 9
    @State private var videoDimensions: (width: Int, height: Int)? = nil
    @State private var player: AVPlayer? = nil

    var body: some View {

        // 📍 1. Fixed Top Bar (Always visible)

        ScrollView(showsIndicators: false) {
            VStack(spacing: 4) {
                HStack {
                    if !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil || videoURL != nil {
                        Button(action: resetComposer) {
                            Image(systemName: "trash")
                                .resizable()
                                .scaledToFit()
                                .frame(height: 17.5)
                                .foregroundColor(Color.gray.opacity(0.8))
                                .contentShape(Rectangle())
                        }
                        .disabled(postIsUploading)
                    }

                    Spacer()

                    Button(action: {
                        selectedNavItem = "feed"
                    }) {
                        BarIcon()
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 20)

                MultilineTextField("Thought", text: $message)
                                   .padding(.top, 8)

                VStack {
                    HStack {
                        PhotosPicker(selection: $selectedItem, matching: .any(of: [.images, .videos])) {
                                    AssetSVGView()
                                        .scaleEffect(0.80)
                                        .frame(width: 19, height: 14)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .disabled(postIsUploading)
                                .onChange(of: selectedItem) { _, newItem in
                            Task {
                                await handleMediaSelection(newItem)
                            }
                        }

                        if message.count >= 750 {
                            Text("750 char limit")
                                .frame(maxWidth: .infinity, alignment: .center)
                                .foregroundColor(Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255))
                        }

                        Color.clear
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: 25, alignment: .trailing)
                    .padding(.top, 2)
                    .padding(.bottom, 2)
                }
                .padding(.top, 5)
                .frame(maxWidth: .infinity, maxHeight: 30)

                if !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil || videoURL != nil {
                    VStack {
                        Button(action: handlePost) {
                            Group {
                                if postIsUploading && image == nil && videoURL == nil {
                                    HStack(spacing: 8) {
                                        Text("POSTING")
                                        ProgressView()
                                            .tint(.white)
                                    }
                                } else {
                                    Text("POST")
                                }
                            }
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.top, 5)
                            .padding(.bottom, 5)
                            .frame(maxWidth: .infinity)
                            .background(
                                LinearGradient(
                                    colors: colorScheme == .dark
                                    ? [Color(red: 59/255, green: 130/255, blue: 246/255), Color(red: 30/255, green: 64/255, blue: 175/255)]
                                    : [Color(red: 59/255, green: 130/255, blue: 246/255), Color.blue],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .cornerRadius(8)
                            .shadow(
                                color: colorScheme == .dark
                                ? Color.black.opacity(0.8)
                                : Color(red: 203/255, green: 213/255, blue: 225/255),
                                radius: 4,
                                x: 0,
                                y: 2
                            )
                        }
                        .disabled(postIsUploading)
                        .opacity(postIsUploading ? 0.7 : 1.0)
                    }
                    .padding(.top, 10)
                }

                // Preview Section
                if image != nil || videoURL != nil {
                    ZStack(alignment: .topTrailing) {
                        if let image = image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .cornerRadius(10)
                        }

                        if let player = player {
                            VideoPlayer(player: player)
                                .aspectRatio(videoAspectRatio, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .cornerRadius(10)
                                .disabled(true)
                        }

                        Button(action: clearMedia) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white, .gray)
                                .background(Circle().fill(Color.black))
                                .font(.system(size: 24))
                        }
                        .disabled(postIsUploading)
                        .padding(8)
                    }
                    .padding(.vertical, 8)
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .scrollDismissesKeyboard(.interactively)
        .alert("Notice", isPresented: Binding(
            get: { postErrorMessage != nil },
            set: { if !$0 { postErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(postErrorMessage ?? "Upload error. Try again.")
        }
    }

    // MARK: - Composer Reset Helpers

    private func resetComposer() {
        message = ""
        clearMedia()
    }

    private func clearMedia() {
        image = nil
        videoURL = nil
        selectedItem = nil
        player?.pause()
        player = nil
        videoAspectRatio = 16 / 9
        videoDimensions = nil
    }

    // MARK: - Post Flow (Next.js post.ts + /api/mdb Parity)

    func handlePost() {
        guard !postIsUploading else { return }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || image != nil || videoURL != nil else { return }

        guard let firebaseUser = Auth.auth().currentUser,
              let email = firebaseUser.email, !email.isEmpty,
              let username = viewModel.currentUser?.username,
              !username.isEmpty, username != "@" else {
            postErrorMessage = "You must be signed in to post."
            return
        }

        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        let postMessage = message
        let selectedImage = image
        let selectedVideoURL = videoURL
        let selectedVideoDims = videoDimensions
        let hasMedia = selectedImage != nil || selectedVideoURL != nil

        postIsUploading = true
        if hasMedia {
            viewModel.isUploading = true
        }

        Task {
            do {
                let token = try await firebaseUser.getIDToken()
                let postId = try await incrementThoughtID()
                let postPathId = "-\(postId)"

                // 1. Parse mentions & firstUrl concurrently with optional Bunny upload
                let mentionNames = extractMentionUsernames(from: postMessage)
                async let mentionIDsTask = resolveMentionUserIDs(for: mentionNames)
                let firstUrl = extractFirstURL(from: postMessage)

                var finalAssetUrl: String? = nil
                var assetFileType: String? = nil
                var bunnyVideoId: String? = nil
                var posterUrl: String? = nil
                var assetWidth: Int? = nil
                var assetHeight: Int? = nil

                if let uiImage = selectedImage {
                    guard let compressedData = uiImage.jpegData(compressionQuality: 0.80) else {
                        throw UploadError.compressionFailed
                    }
                    guard compressedData.count <= 5 * 1024 * 1024 else {
                        throw NSError(
                            domain: "PostError",
                            code: 413,
                            userInfo: [NSLocalizedDescriptionKey: "Image size exceeds 5MB, try smaller size."]
                        )
                    }

                    let ext = "jpg"
                    let storagePath = "thoughts/\(postPathId)/asset.\(ext)"
                    guard let uploadedUrl = try await bunnyService.uploadImage(
                        data: compressedData,
                        username: username,
                        fileExtension: ext,
                        path: storagePath
                    ) else {
                        throw UploadError.uploadFailed
                    }

                    finalAssetUrl = uploadedUrl
                    assetFileType = "image/jpeg"
                    assetWidth = Int((uiImage.size.width * uiImage.scale).rounded())
                    assetHeight = Int((uiImage.size.height * uiImage.scale).rounded())
                } else if let videoURL = selectedVideoURL {
                    if let fileSize = (try? videoURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
                       fileSize > 125 * 1024 * 1024 {
                        throw NSError(
                            domain: "PostError",
                            code: 413,
                            userInfo: [NSLocalizedDescriptionKey: "Video size exceeds 125MB, try smaller size."]
                        )
                    }

                    guard let videoMeta = try await bunnyService.uploadVideo(
                        fileURL: videoURL,
                        collectionName: "thoughts"
                    ) else {
                        throw UploadError.uploadFailed
                    }

                    finalAssetUrl = videoMeta.cdnUrl
                    let ext = videoURL.pathExtension.lowercased()
                    assetFileType = "video/\(ext == "mov" ? "mp4" : ext)"
                    bunnyVideoId = videoMeta.videoId
                    posterUrl = "https://\(AppConfig.streamPullZone)/\(videoMeta.videoId)/thumbnail.jpg"
                    if let dims = selectedVideoDims {
                        assetWidth = dims.width
                        assetHeight = dims.height
                    }
                }

                let mentionIDs = try await mentionIDsTask
                let resolvedAssetUrl = finalAssetUrl
                let resolvedAssetType = assetFileType
                let resolvedBunnyVideoId = bunnyVideoId
                let resolvedPosterUrl = posterUrl
                let resolvedAssetWidth = assetWidth
                let resolvedAssetHeight = assetHeight

                // 2. Write RTDB & Firestore in parallel
                async let rtdbTask: Void = writeRTDBPost(postId: postId, postPathId: postPathId, username: username)
                async let firestoreTask: Void = writeFirestorePost(
                    postId: postId,
                    postPathId: postPathId,
                    username: username,
                    message: postMessage,
                    mentions: mentionIDs,
                    firstUrl: firstUrl,
                    assetUrl: resolvedAssetUrl,
                    assetType: resolvedAssetType,
                    bunnyVideoId: resolvedBunnyVideoId,
                    posterUrl: resolvedPosterUrl,
                    assetWidth: resolvedAssetWidth,
                    assetHeight: resolvedAssetHeight
                )
                _ = try await (rtdbTask, firestoreTask)

                // 3. Sync to MongoDB (/api/mdb) after Firebase succeeds
                try await syncPostToMongoDB(postId: postId, email: email, token: token)

                // 4. Update local state, reset UI & navigate to feed
                await MainActor.run {
                    viewModel.currentUser?.thoughts = (viewModel.currentUser?.thoughts ?? 0) + 1
                    bunnyService.progress = 0.0
                    bunnyService.isUploading = false
                    viewModel.isUploading = false
                    postIsUploading = false
                    resetComposer()
                    ThoughtsCache.shared.invalidate(username: username)
                    NotificationCenter.default.post(
                        name: .thoughtCreated,
                        object: nil,
                        userInfo: ["username": username]
                    )
                    selectedNavItem = "feed"
                }
            } catch {
                await MainActor.run {
                    bunnyService.progress = 0.0
                    bunnyService.isUploading = false
                    viewModel.isUploading = false
                    postIsUploading = false
                    postErrorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Firebase & MongoDB Helpers

    private func incrementThoughtID() async throws -> Int {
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
                    continuation.resume(throwing: NSError(
                        domain: "PostError",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "Transaction could not be committed."]
                    ))
                }
            }
        }
    }

    private func writeRTDBPost(postId: Int, postPathId: String, username: String) async throws {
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

    private func writeFirestorePost(
        postId: Int,
        postPathId: String,
        username: String,
        message: String,
        mentions: [String],
        firstUrl: String?,
        assetUrl: String?,
        assetType: String?,
        bunnyVideoId: String?,
        posterUrl: String?,
        assetWidth: Int?,
        assetHeight: Int?
    ) async throws {
        var data: [String: Any] = [
            "message": message,
            "createdBy": username,
            "createdAt": Timestamp(date: Date()),
            "postId": -postId,
            "mentions": mentions,
            "firstUrl": firstUrl ?? NSNull()
        ]

        if let assetUrl = assetUrl, let assetType = assetType {
            data["assetUrl"] = assetUrl
            data["assetType"] = assetType
            if let bunnyVideoId = bunnyVideoId { data["bunnyVideoId"] = bunnyVideoId }
            if let posterUrl = posterUrl { data["posterUrl"] = posterUrl }
            if let w = assetWidth, let h = assetHeight,
               (1...10000).contains(w), (1...10000).contains(h) {
                data["assetWidth"] = w
                data["assetHeight"] = h
            }
        }

        try await Firestore.firestore()
            .collection("user")
            .document(username)
            .collection("thoughts")
            .document(postPathId)
            .setData(data)
    }

    private func syncPostToMongoDB(postId: Int, email: String, token: String) async throws {
        guard let url = URL(string: "https://www.thodea.com/api/mdb") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "postId": -postId,
            "email": email
        ])

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(
                domain: "MongoDBSync",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to create post in feed database."]
            )
        }
    }

    private func extractMentionUsernames(from text: String) -> [String] {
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

    private func resolveMentionUserIDs(for usernames: [String]) async throws -> [String] {
        guard !usernames.isEmpty else { return [] }
        let db = Firestore.firestore()
        var ids: [String] = []
        for start in stride(from: 0, to: usernames.count, by: 30) {
            let slice = Array(usernames[start..<min(start + 30, usernames.count)])
            let snap = try await db.collection("user")
                .whereField("username", in: slice)
                .getDocuments()
            ids.append(contentsOf: snap.documents.map(\.documentID))
        }
        return ids
    }

    private func extractFirstURL(from text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, options: [], range: range)
            .compactMap(\.url)
            .first {
                let scheme = $0.scheme?.lowercased()
                return scheme == "http" || scheme == "https"
            }?.absoluteString
    }

    // MARK: - Media Selection

    private func handleMediaSelection(_ item: PhotosPickerItem?) async {
        guard let item = item else { return }

        if item.supportedContentTypes.contains(.movie) || item.supportedContentTypes.contains(.video) || item.supportedContentTypes.contains(.quickTimeMovie) {
            do {
                if let movie = try await item.loadTransferable(type: VideoPickerTransferable.self) {
                    await checkAndTrimVideo(url: movie.url)
                }
            } catch {
                print("Failed to load video: \(error.localizedDescription)")
            }
        } else if let data = try? await item.loadTransferable(type: Data.self),
                  let uiImage = UIImage(data: data) {
            await MainActor.run {
                self.player?.pause()
                self.player = nil
                self.videoDimensions = nil
                self.image = uiImage
                self.videoURL = nil
            }
        }
    }

    private func checkAndTrimVideo(url: URL) async {
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(duration)

            if seconds > 60 {
                await MainActor.run {
                    postErrorMessage = "Videos longer than 60 seconds cannot be uploaded."
                    clearMedia()
                }
                return
            }

            var calculatedRatio: CGFloat = 16 / 9
            var dims: (Int, Int)? = nil
            if let track = try? await asset.loadTracks(withMediaType: .video).first {
                let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
                let rect = size.applying(transform)
                let width = abs(rect.width)
                let height = abs(rect.height)
                if width.isFinite, height.isFinite, width >= 1, height >= 1 {
                    calculatedRatio = width / height
                    dims = (Int(width.rounded()), Int(height.rounded()))
                }
            }

            await MainActor.run {
                self.player?.pause()
                self.videoAspectRatio = calculatedRatio
                self.videoDimensions = dims
                self.videoURL = url
                self.image = nil
                self.player = AVPlayer(url: url)
            }
        } catch {
            print("Failed to load video duration: \(error)")
        }
    }
}

struct PostView_Previews: PreviewProvider {
    @State static var previewNavItem = "feed"
    static var previews: some View {
        PostView(selectedNavItem: $previewNavItem)
            .environmentObject(AuthViewModel())
            .environmentObject(BunnyUploadService())
    }
}

struct BarIcon: View {
    var body: some View {
        HStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 3.5)
                .frame(width: 3.5, height: 14)
                .foregroundColor(Color.gray.opacity(0.8))

            RoundedRectangle(cornerRadius: 3.5)
                .frame(width: 3.5, height: 17.5)
                .foregroundColor(Color.gray.opacity(0.8))

            RoundedRectangle(cornerRadius: 3.5)
                .frame(width: 3.5, height: 14)
                .foregroundColor(Color.gray.opacity(0.8))
        }
        .frame(width: 15, height: 18, alignment: .center)
        .contentShape(Rectangle())
        .background(.clear)
    }
}

struct AssetSVGView: View {
    var body: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 7, y: 7))
                path.addArc(center: CGPoint(x: 7, y: 7), radius: 3, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
            }
            .fill(Color(red: 59/255, green: 130/255, blue: 246/255))

            Path { path in
                path.move(to: CGPoint(x: 7, y: 7))
                path.addArc(center: CGPoint(x: 7, y: 7), radius: 1, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
            }
            .fill(Color(red: 17/255, green: 24/255, blue: 39/255))

            Path { path in
                path.move(to: CGPoint(x: 3, y: 3))
                path.addRoundedRect(in: CGRect(x: 0, y: 0, width: 24, height: 24), cornerSize: CGSize(width: 0, height: 0))
                path.addRect(CGRect(x: 3, y: 3, width: 18, height: 18))
            }
            .fill(Color.clear)

            RoundedRectangle(cornerRadius: 2)
                .frame(width: 28, height: 18)
                .rotationEffect(.degrees(45))
                .offset(x: 10, y: 14)
                .foregroundColor(Color(red: 59/255, green: 130/255, blue: 246/255))

            RoundedRectangle(cornerRadius: 2)
                .frame(width: 25, height: 15.5)
                .rotationEffect(.degrees(45))
                .offset(x: 10, y: 15)
                .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
        }
        .border(Color(red: 59/255, green: 130/255, blue: 246/255), width: 2.5)
        .frame(width: 27, height: 20)
        .cornerRadius(2)
    }
}
