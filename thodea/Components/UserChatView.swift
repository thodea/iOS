//
//  UserChatView.swift
//  thodea
//
//  Created by Nikolay Pevnev on 1/25/25.
//

import SwiftUI
import PhotosUI
import AVFoundation
import AVKit // <--- ADD THIS
import FirebaseFirestore
import FirebaseAuth

// 1. Helper Struct to make URL Identifiable for sheets
struct PlayableVideo: Identifiable {
    let id = UUID()
    let url: URL
}

struct UserChatView: View {
    let chat: Chat?
    let chatId: String
    let onMessageUpdated: ((String, Date, String) -> Void)? // Updated signature
    
    @StateObject private var chatViewModel: ChatViewModel // Replaces ChatHelper
    
    @State private var typingMessage: String = ""
    @EnvironmentObject var chatHelper: ChatHelper
    @EnvironmentObject var bunnyService: BunnyUploadService
    @EnvironmentObject var viewModel: AuthViewModel
    @State private var previousMessageCount: Int = 0
    
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var selectedImage: UIImage? = nil
    @State private var selectedVideoURL: URL? = nil
    @State private var isShowingPicker = false
    
    @State private var playableVideo: PlayableVideo? = nil
    @State private var showVideoLengthAlert = false

    @State private var showLimitWarning = false
    @State private var warningTimer: DispatchWorkItem? = nil
    private let charLimit = 1000
    
    // Updated Initializer
    init(chat: Chat?, onMessageUpdated: ((String, Date, String) -> Void)? = nil) {
        self.chat = chat
        self.chatId = chat?.id ?? "" // Keeps existing 'chatId' logic intact
        self.onMessageUpdated = onMessageUpdated
        self._chatViewModel = StateObject(wrappedValue: ChatViewModel(chatId: chat?.id ?? ""))
    }

    var body: some View {
        VStack(spacing: 0) {
            messageScrollView

            messageInputBar
                .frame(minHeight: 50)
                .padding(.horizontal, 16)
        }
        .background(Color(red: 17/255, green: 24/255, blue: 39/255))
        .onAppear {
            let currentUser = viewModel.currentUser?.username ?? ""
            chatViewModel.startConvoListener(currentUsername: currentUser)
        }
        .onChange(of: chatViewModel.realTimeMessages) { _, newMessages in
            if let latestMessage = newMessages.last {
                // Safely extract text, date, and sender data elements
                onMessageUpdated?(
                    latestMessage.message,
                    latestMessage.messagedAt,
                    latestMessage.messagedBy
                )
            }
        }
        .alert("Video Too Long", isPresented: $showVideoLengthAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Videos longer than 60 seconds cannot be uploaded.")
        }
        .padding(0)
    }
    
    private func scrollToBottom(_ proxy: ScrollViewProxy, animate: Bool = true) {
        // Safely unwrap both the last message AND its optional Firestore ID
        if let lastMessage = chatViewModel.realTimeMessages.last, let messageId = lastMessage.id {
            if animate {
                withAnimation {
                    proxy.scrollTo(messageId, anchor: .bottom)
                }
            } else {
                proxy.scrollTo(messageId, anchor: .bottom)
            }
        }
    }

    private var messageScrollView: some View {
        ScrollViewReader { proxy in
            GeometryReader { geometry in // 1. Measure the exact available display height
                ScrollView {
                    VStack {
                        if chatViewModel.isLoading {
                            ProgressView()
                                .controlSize(.large) // Sets it to the crisp, standard small size
                                .tint(.white)
                                .opacity(0.4)
                                .scaleEffect(0.8)
                                .padding(.top, 24)
                        } else {
                            Spacer(minLength: 0) // 2. Acts like an elastic spring, pushing short lists down
                            
                            messageList
                        }
                    }
                    // 3. CRITICAL: Forces the VStack to be at least as tall as the visible screen area
                    .frame(minHeight: geometry.size.height)
                    .onChange(of: chatViewModel.isLoading) { _, isLoading in
                        if !isLoading {
                            DispatchQueue.main.async {
                                scrollToBottom(proxy, animate: false)
                            }
                        }
                    }
                    .onChange(of: chatViewModel.realTimeMessages.count) {  _, newCount in
                        if newCount > previousMessageCount && previousMessageCount != 0 {
                            DispatchQueue.main.async {
                                scrollToBottom(proxy, animate: true)
                            }
                        }
                        previousMessageCount = newCount
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .defaultScrollAnchor(.bottom)
                .onAppear {
                    previousMessageCount = chatViewModel.realTimeMessages.count
                    if !chatViewModel.isLoading {
                        scrollToBottom(proxy, animate: false)
                    }
                }
            }
        }
        //.border(.red, width: 2)
    }

    private var messageList: some View {
        ForEach(chatViewModel.realTimeMessages) { msg in
            // 👇 ADD THIS TEMPORARY LINE HERE
            let isCurrentUser = (viewModel.currentUser?.username ?? "") == msg.messagedBy
            let currentUser = viewModel.currentUser?.username ?? ""
    
            // Pass the new parameters here
            ContentMessageView(
                contentMessage: msg.message,
                isCurrentUser: isCurrentUser,
                createdAt: msg.messagedAt,
                isLiked: Binding(
                    get: { msg.loved },
                    set: { newValue in
                        // Trigger your backend/state update here
                        chatViewModel.toggleLike(id: msg.id ?? "1")
                    }
                ),
                onDelete: {
                    if !chatViewModel.requestPendingError {
                        Task {
                            await chatViewModel.deleteMessage(id: msg.id, userName: currentUser, msg: msg)
                        }
                    }
                },
                attachedImage: (msg.assetType?.hasPrefix("image") ?? false) ? msg.assetUrl : nil,
                attachedVideoURL: (msg.assetType?.hasPrefix("video") ?? false) ? URL(string: msg.assetUrl ?? "") : nil,
                posterLink: msg.posterUrl.flatMap { URL(string: $0) },
                videoAspect: msg.resolvedAspect.map { CGFloat($0) }
            )
            .frame(maxWidth: .infinity, alignment: isCurrentUser ? .trailing : .leading)
            .padding(.horizontal)
            .id(msg.id)
        }
    }
    
    private func handleTextChange(_ newValue: String) {
        if newValue.count > charLimit {
            // 1. Trim the text
            typingMessage = String(newValue.prefix(charLimit))
            
            // 2. Show the warning
            withAnimation(.easeInOut(duration: 0.2)) {
                showLimitWarning = true
            }
            
            // 3. Reset the 2-second timer
            warningTimer?.cancel() // Cancel existing timer if user keeps typing
            
            let workItem = DispatchWorkItem {
                withAnimation {
                    showLimitWarning = false
                }
            }
            warningTimer = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: workItem)
        }
    }
    
    private func videoDimensions(of url: URL) async -> (width: Int, height: Int)? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform)
        else { return nil }
        let r = size.applying(transform)          // respects portrait rotation
        let w = abs(r.width), h = abs(r.height)
        guard w.isFinite, h.isFinite, w >= 1, h >= 1 else { return nil }
        return (Int(w.rounded()), Int(h.rounded()))
    }
    
    private func videoAspectRatio(of url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform)
        else { return nil }
        let r = size.applying(transform)   // respects portrait rotation
        return r.height == 0 ? nil : Double(abs(r.width) / abs(r.height))
    }

    private var messageInputBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Warning Block
            if showLimitWarning {
                Text("1000 char limit")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity) // Ensures it takes the width of the container
                    .padding(.vertical, 8)
                    .background(Color(red: 252/255, green: 165/255, blue: 165/255))
                    .transition(.opacity)
            }
    
            // ---> NEW LOGIC: Lock Input when chat request is pending
            if chatViewModel.requestPendingError {
                Text("Chat request sent")
                    .font(.system(size: 20))
                    .foregroundColor(Color(red: 252/255, green: 165/255, blue: 165/255)) // Next.js text-red-300
                    .frame(maxWidth: .infinity, maxHeight: 20, alignment: .bottom)
                    .padding(.top, 16)   // Space separating it from the chat bubbles above
                    .padding(.bottom, 0) // Explicitly zero bottom padding
                    //.border(.green, width: 2)
            } else {
                // ---> EXISTING INPUT LOGIC (Wrapped in the `else` block)
                mediaPreview

                HStack(alignment: .bottom, spacing: 0) {
                    // Photo/Video Button
                    if selectedImage == nil && selectedVideoURL == nil {
                        PhotosPicker(selection: $selectedItem, matching: .any(of: [.images, .videos])) {
                            Image(systemName: "photo.artframe")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 26, height: 26)
                                .padding(.bottom, 3)
                                .foregroundColor(.blue)
                        }
                        .onChange(of: selectedItem) { _, newItem in
                            Task {
                                await handleMediaSelection(newItem)
                            }
                        }
                        .padding(.trailing, 4)
                    }
                    
                    TextField("Message", text: $typingMessage, prompt: Text("Message").foregroundColor(.gray), axis: .vertical)
                        .lineLimit(1...6)
                        .textFieldStyle(.plain)
                        .frame(minHeight: 32)
                        .foregroundColor(.white)
                        .font(.system(size: 22))
                        .padding(.leading, 4)
                        .overlay(Rectangle().frame(height: 2).foregroundColor(Color(red: 30/255, green: 58/255, blue: 138/255)), alignment: .bottom)
                        .onChange(of: typingMessage) { _, newValue in
                                            handleTextChange(newValue)
                                        }
                    
                    let currentUser = viewModel.currentUser?.username ?? ""
                    
                    Button(action: {
                        // 1. Bridge the synchronous button action to Swift Concurrency
                        Task {
                            do {
                                let messageId = chatViewModel.generateMessageId()
                                var finalAssetUrl: String? = nil
                                var assetFileType: String? = nil
                                var bunnyVideoId: String? = nil // <--- ADD THIS
                                var videoAspect: Double? = nil
                                var assetWidth: Int? = nil
                                var assetHeight: Int? = nil
                                var posterUrl: String? = nil    // <--- ADD THIS
                                
                                // 1. If an image is selected, process and upload it first
                                if let uiImage = selectedImage {
                                    viewModel.isUploading = true
                                    if uiImage.size.height > 0 { videoAspect = Double(uiImage.size.width / uiImage.size.height) }
                                    guard let compressedData = uiImage.jpegData(compressionQuality: 0.80) else {
                                        print("🔥 Image compression failed.")
                                        return
                                    }
                                    let timestamp = Int(Date().timeIntervalSince1970 * 1000)

                                    let ext = "jpg"
                                    let path = "conversation/\(chatId)/messages/\(messageId)/asset\(timestamp).\(ext)"
                                    
                                    // Await the safe background upload thread
                                    finalAssetUrl = try await bunnyService.uploadImage(
                                        data: compressedData,
                                        username: currentUser,
                                        fileExtension: ext,
                                        path: path
                                    )
                                    assetFileType = "image/\(ext)"
                                } else if let videoURL = selectedVideoURL {
                                    // --- NEW VIDEO UPLOAD INTEGRATION ROUTE ---
                                    viewModel.isUploading = true
                                    if let dims = await videoDimensions(of: videoURL) {
                                        assetWidth = dims.width
                                        assetHeight = dims.height
                                        videoAspect = Double(dims.width) / Double(dims.height)   // keep existing field working
                                    }
                                    // Upload utilizing the local sandbox path provided by your Transferable struct
                                    if let videoMeta = try await
                                        bunnyService.uploadVideo(fileURL: videoURL, collectionName: chatId) {
                                        finalAssetUrl = videoMeta.cdnUrl // The direct .m3u8 index stream route
                                        let ext = videoURL.pathExtension.lowercased()
                                        assetFileType = "video/\(ext == "mov" ? "mp4" : ext)"
                                            
                                        // Extracting the identical keys matching your Next.js state structure
                                        bunnyVideoId = videoMeta.videoId
                                        
                                        // Replace string below with your production Bunny Stream Pull Zone configuration domain
                                        let streamPullZone = AppConfig.streamPullZone
                                        posterUrl = "https://\(streamPullZone)/\(videoMeta.videoId)/thumbnail.jpg"
                                    }
                                }
                                
                                // 2. Pass any resolved endpoints into the structural firestore payload
                                try await chatViewModel.sendMessage(
                                    messageId: messageId,
                                    input: typingMessage,
                                    userName: currentUser,
                                    assetUrl: finalAssetUrl,
                                    assetType: assetFileType,
                                    bunnyVideoId: bunnyVideoId, // <--- ADD THIS
                                    posterUrl: posterUrl,
                                    chat: chat,
                                    videoAspect: videoAspect,
                                    assetWidth: assetWidth,
                                    assetHeight: assetHeight
                                )
                                
                                // 3. UI Cleanup on Main Actor upon successful delivery
                                typingMessage = ""
                                selectedImage = nil
                                selectedVideoURL = nil  // <-- ADD THIS TO RESET PREVIEW
                                selectedItem = nil
                                bunnyService.progress = 0.0
                                bunnyService.isUploading = false
                                viewModel.isUploading = false
                                
                            } catch {
                                await MainActor.run {
                                    bunnyService.progress = 0.0
                                    bunnyService.isUploading = false
                                    viewModel.isUploading = false
                                    print("🔥 [Chat View Error] Could not send message: \(error.localizedDescription)")
                                }
                            }
                        }
                    }) {
                        Image(systemName: "paperplane.fill")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                            .foregroundColor(.gray)
                            .padding(.horizontal, 10)
                    }
                    .disabled(isSendDisabled)
                }
            }
        }
    }

    private var mediaPreview: some View {
        Group {
            if selectedImage != nil || selectedVideoURL != nil {
                HStack {
                    ZStack(alignment: .topTrailing) {
                        
                        // --- Image Case ---
                        if let image = selectedImage {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 100, height: 100)
                                .cornerRadius(10)
                                .clipped()
                        }
                        
                        // --- Video Case ---
                        else if let videoURL = selectedVideoURL {
                            VideoPreview(url: videoURL)
                                .frame(width: 100, height: 100)
                                .cornerRadius(10)
                                .clipped()
                                // 3. Make the thumbnail tappable
                                .onTapGesture {
                                    print("[DEBUG] Opening video player for \(videoURL)")
                                    VideoPlaybackCoordinator.shared.activeID = UUID()
                                    playableVideo = PlayableVideo(url: videoURL)
                                }
                        }

                        // --- Remove Button (The "X") ---
                        Button(action: {
                            print("[DEBUG] Clearing media selection")
                            selectedImage = nil
                            selectedVideoURL = nil
                            selectedItem = nil
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white, .gray)
                                .background(Circle().fill(Color.black))
                                .font(.system(size: 22))
                        }
                        .offset(x: 8, y: -8)
                    }
                    Spacer()
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
                // 4. Attach the player to the preview context
                .fullScreenCover(item: $playableVideo) { video in
                    MediaPlayerView(url: video.url)
                }
            }
        }
    }
    
    struct MediaPlayerView: View {
        let url: URL
        @Environment(\.dismiss) private var dismiss
        
        @State private var player: AVPlayer
        @State private var isMuted: Bool = false
        @State private var isPaused: Bool = false
        
        init(url: URL) {
            self.url = url
            _player = State(initialValue: AVPlayer(url: url))
        }
        
        var body: some View {
            ZStack {
                Color.black.ignoresSafeArea()
                
                // 1. Reuses your project's custom controller (hides Apple's native controls)
                PlayerViewController(player: player, isFullScreen: .constant(true))
                    .ignoresSafeArea()
                
                // 2. Center Pause Indicator (matches MessageVideoView)
                if isPaused {
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .offset(x: 1.5)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                        .allowsHitTesting(false)
                }
                
                // 3. Top Navigation Bar: Back ("xmark") on Left, Mute Toggle on Right
                VStack {
                    HStack {
                        controlButton("xmark") {
                            dismiss()
                        }
                        
                        Spacer()
                        
                        controlButton(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                            player.isMuted.toggle()
                            isMuted = player.isMuted
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 50)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                togglePlayback()
            }
            .onAppear {
                // 4. Force audio to play even when device is on silent switch
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                try? AVAudioSession.sharedInstance().setActive(true)
                player.play()
            }
            .onDisappear {
                player.pause()
            }
            // 5. Auto replay loop when reaching the end
            .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
                guard let item = note.object as? AVPlayerItem, item === player.currentItem else { return }
                player.seek(to: .zero)
                player.play()
                isPaused = false
            }
        }
        
        // Circular glass button matching chat message videos
        private func controlButton(_ symbol: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
        
        private func togglePlayback() {
            if player.timeControlStatus == .paused {
                if let item = player.currentItem, item.duration.isNumeric, item.currentTime() >= item.duration {
                    player.seek(to: .zero)
                }
                player.play()
                isPaused = false
            } else {
                player.pause()
                isPaused = true
            }
        }
    }
    
   

    private var isSendDisabled: Bool {
        // 1. Basic validation: empty text and no media
        let isContentEmpty = typingMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             && selectedImage == nil
                             && selectedVideoURL == nil
        
        // 2. User must be logged in
        let noUser = viewModel.currentUser == nil
        
        // 3. YOUR NEW RULE: Disable if the limit warning is currently visible
        return isContentEmpty || noUser || showLimitWarning
    }
    
    /*private func sendMessage() {
        
        guard let user = viewModel.currentUser else {
                print("[DEBUG] No current user found in AuthViewModel")
                return
            }
        // Pass the state variables (selectedImage, selectedVideoURL) to the helper
        chatHelper.sendMessage(
            typingMessage.trimmingCharacters(in: .whitespacesAndNewlines),
            user: user,
            image: selectedImage,
            videoURL: selectedVideoURL,
            id: UUID().uuidString
        )
        
        // Reset UI
        typingMessage = ""
        selectedImage = nil
        selectedVideoURL = nil
        selectedItem = nil
    }*/
    
    private func handleMediaSelection(_ item: PhotosPickerItem?) async {
        guard let item = item else { return }
        print("[DEBUG] Selection started. Supported types: \(item.supportedContentTypes)")
        
        // 1. Check for Video
        if item.supportedContentTypes.contains(.movie) || item.supportedContentTypes.contains(.video) || item.supportedContentTypes.contains(.quickTimeMovie) {
            print("[DEBUG] Item identified as video/movie. Attempting to load Transferable...")
            
            do {
                if let movie = try await item.loadTransferable(type: VideoPickerTransferable.self) {
                    print("[DEBUG] Video loaded successfully at: \(movie.url)")
                    await checkAndTrimVideo(url: movie.url)
                } else {
                    print("[DEBUG] loadTransferable returned nil for video")
                }
            } catch {
                print("[DEBUG] Failed to load video transferable: \(error.localizedDescription)")
            }
            
        // 2. Check for Image
        } else if let data = try? await item.loadTransferable(type: Data.self),
                  let uiImage = UIImage(data: data) {
            print("[DEBUG] Item identified as image.")
            await MainActor.run {
                self.selectedImage = uiImage
                self.selectedVideoURL = nil
            }
        } else {
            print("[DEBUG] Could not match content type to Video or Image.")
        }
    }

    private func checkAndTrimVideo(url: URL) async {
        print("[DEBUG] Checking video duration for: \(url.lastPathComponent)")
        let asset = AVURLAsset(url: url)
        
        do {
            let duration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(duration)
            print("[DEBUG] Video duration: \(seconds) seconds")
            
            if seconds > 60 {
                await MainActor.run {
                    showVideoLengthAlert = true
                    
                    // FULL RESET
                    selectedVideoURL = nil
                    selectedImage = nil
                    selectedItem = nil
                }
                return
            }
            
            await MainActor.run {
                self.selectedVideoURL = url
                self.selectedImage = nil
            }
        } catch {
            print("[DEBUG] Failed to load video duration: \(error)")
        }
    }

    // MARK: - Improved Video Preview
    struct VideoPreview: View {
        let url: URL
        @State private var thumbnail: UIImage? = nil
        
        var body: some View {
            ZStack {
                // Background: Thumbnail or Black Placeholder
                if let thumbnail = thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Color.black
                    ProgressView() // Show loading spinner while generating thumbnail
                }
                
                // Overlay: Play Icon (Standard UI indicator for video)
                Color.black.opacity(0.3) // Slight dimming for contrast
                Image(systemName: "play.fill")
                    .foregroundColor(.white)
                    .font(.title2)
                    .padding(8)
                    .background(.ultraThinMaterial)
                    .clipShape(Circle())
            }
            .task {
                await generateThumbnail()
            }
        }
        
        private func generateThumbnail() async {
            // Re-generate only if URL changes or thumbnail is missing
            print("[DEBUG] Generating thumbnail for \(url)")
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true // Respects portrait/landscape
            
            do {
                // Extract frame at 0 seconds
                let time = CMTime(seconds: 0, preferredTimescale: 60)
                let (cgImage, _) = try await generator.image(at: time)
                await MainActor.run {
                    self.thumbnail = UIImage(cgImage: cgImage)
                }
            } catch {
                print("[DEBUG] Thumbnail generation failed: \(error)")
            }
        }
    }
}


// MARK: - Enhanced Video Transferable
struct VideoPickerTransferable: Transferable {
    let url: URL
    
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            // Create a unique filename to prevent overwrites/conflicts in temp
            let originalName = received.file.lastPathComponent
            let uniqueName = "\(UUID().uuidString)_\(originalName)"
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(uniqueName)
            
            print("[DEBUG] Transferable: Importing file from \(received.file)")
            print("[DEBUG] Transferable: Destination \(copy)")
            
            // Clean up previous file if it exists (unlikely with UUID, but good practice)
            if FileManager.default.fileExists(atPath: copy.path) {
                try? FileManager.default.removeItem(at: copy)
            }
            
            // Copy the file from the picker's secure location to our app's temp folder
            try FileManager.default.copyItem(at: received.file, to: copy)
            print("[DEBUG] Transferable: Copy success")
            
            return .init(url: copy)
        }
    }
}

struct UserChatView_Previews: PreviewProvider {
    static var previews: some View {
        // 1. Pass the mock chat instance here
        UserChatView(chat: mockChat)
            .environmentObject(ChatHelper())
            .environmentObject(mockAuthViewModel)
            .environmentObject(BunnyUploadService()) // Added to prevent runtime environment crashes
            .preferredColorScheme(.dark)
    }
    
    // 2. Create a mock Chat data object
    static var mockChat: Chat {
        Chat(
            id: "test_chat_id",
            chatUsers: ["Me", "SomeoneElse"],
            startedAt: Date(),
            acceptedBy: ["Me", "SomeoneElse"],
            allAccepted: true, // Set to true or false to test your new logic!
            lastMessage: "Hey! How's it going?",
            lastMessagedAt: Date(),
            lastMessagedBy: "SomeoneElse"
        )
    }
    
    static var mockAuthViewModel: AuthViewModel {
        let viewModel = AuthViewModel()
        viewModel.currentUser = User(
            username: "Me",
            followers: 0,
            followings: 0,
            thoughts: 0,
            chatRequest: false,
            newChat: false,
            bio: nil,
            registeredAt: Date(),
            darkMode: true,
            following: [],
            profileUrl: nil,
            profileMiniUrl: nil,
            deleted: false
        )
        return viewModel
    }
}

class ChatViewModel: ObservableObject {
    @Published var requestPendingError: Bool = false
    private var convoListener: ListenerRegistration?
    @Published var realTimeMessages: [Message] = []
    @Published var isLoading: Bool = true
    private var liveAllAccepted: Bool?
    private var liveStartedBy: String?
    private var db = Firestore.firestore()
    private var listener: ListenerRegistration?
    let chatId: String

    init(chatId: String) {
        self.chatId = chatId
        self.startListening()
    }

    /// Generates a unique Firestore Document ID entirely client-side (no network cost).
    func generateMessageId() -> String {
        return db.collection("conversation").document(chatId).collection("messages").document().documentID
    }

    func startListening() {
        //print("🚀 [Firestore] Starting listener for path: conversation/\(chatId)/messages")
        
        listener = db.collection("conversation")
            .document(chatId)
            .collection("messages")
            .order(by: "messagedAt", descending: false)
            .addSnapshotListener { [weak self] snapshot, error in
                if error != nil {
                    //print("❌ [Firestore] Network/Permission Error: \(error.localizedDescription)")
                    DispatchQueue.main.async { self?.isLoading = false }
                    return
                }
                
                guard let documents = snapshot?.documents else {
                    //print("⚠️ [Firestore] Snapshot triggered but documents collection is nil.")
                    DispatchQueue.main.async { self?.isLoading = false }
                    return
                }
                
                // 1. Log the exact number of raw records sitting in your database
                //print("📦 [Firestore] Received \(documents.count) raw documents from server.")
                
                DispatchQueue.main.async {
                    self?.realTimeMessages = documents.compactMap { doc in
                        do {
                            // Attempt to decode cleanly
                            let decodedMessage = try doc.data(as: Message.self)
                            return decodedMessage
                        } catch {
                            // 2. Log exact field-level mapping failures
                            print("🔥 [Decoder Error] Failed parsing document [ID: \(doc.documentID)]. Reason: \(error)")
                            return nil
                        }
                    }
                    
                    // 3. Compare raw counts vs parsed counts
                    //print("✅ [UI Update] Successfully loaded \(self?.realTimeMessages.count ?? 0) / \(documents.count) messages into state.")
                    self?.isLoading = false
                }
            }
    }
    
    func startConvoListener(currentUsername: String) {
        convoListener = db.collection("conversation")
            .document(chatId)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let data = snapshot?.data() else { return }
                let rawAllAccepted = data["allAccepted"] as? Bool
                let rawStartedBy = data["startedBy"] as? String
                let allAccepted = data["allAccepted"] as? Bool ?? true
                let startedBy = data["startedBy"] as? String ?? ""
                
                DispatchQueue.main.async {
                    self?.liveAllAccepted = rawAllAccepted
                    self?.liveStartedBy = rawStartedBy
                    // Next.js equivalent: convoData?.allAccepted == false && convoData?.startedBy == userName!
                    if allAccepted == false && startedBy == currentUsername {
                        self?.requestPendingError = true
                    } else {
                        self?.requestPendingError = false
                    }
                }
            }
    }

    func toggleLike(id: String) {
        // 1. Optimistic UI Update (Immediate response for the user)
        guard let index = realTimeMessages.firstIndex(where: { $0.id == id }) else { return }
        let currentLovedState = realTimeMessages[index].loved
        
        realTimeMessages[index].loved.toggle()
        
        // 2. Exact Firestore Document Path reference
        let messageRef = db.collection("conversation")
            .document(chatId)
            .collection("messages")
            .document(id)
        
        // 3. Remote Server Mutation
        messageRef.updateData(["loved": !currentLovedState]) { error in
            if let error = error {
                print("🔥 [Firestore Error] Failed to toggle like for message \(id): \(error.localizedDescription)")
                
                // 4. Rollback state on Main Thread if the network write fails
                DispatchQueue.main.async { [weak self] in
                    if let rollBackIndex = self?.realTimeMessages.firstIndex(where: { $0.id == id }) {
                        self?.realTimeMessages[rollBackIndex].loved = currentLovedState
                    }
                }
            }
        }
    }

    /*func deleteMessage(id: String?, userName: String) {
        guard let messageId = id else { return }

        // 1. References
        let conversationRef = db.collection("conversation").document(chatId)
        let messageRef = conversationRef.collection("messages").document(messageId)

        // 2. Prepare the Batch
        let batch = db.batch()

        // Step A: Delete the specific message
        batch.deleteDocument(messageRef)

        // Step B: Update the conversation root (matching your Next.js logic)
        let updateData: [String: Any] = [
            "lastMessage": NSNull(), // Bridging null to Firestore
            "lastMessagedAt": Date(),
            "lastMessagedBy": userName
        ]
        batch.updateData(updateData, forDocument: conversationRef)

        // 3. Commit the Batch
        batch.commit { error in
            if let error = error {
                print("🔥 [Firestore Error] Atomic delete failed: \(error.localizedDescription)")
            }
        }
    }*/
    
    /// Deletes a specific message and cleans up its remote CDN media if it exists
    func deleteMessage(id: String?, userName: String, msg: Message) async {
        
        guard let messageId = id else { return }
        guard let user = Auth.auth().currentUser else {
            print("🚫 [Auth Error] No current user found.")
            return
        }
        
        // 1. Locate the message locally to verify if it contains an image asset
        // (Change 'attachedImage' to your actual Message model property name if different)
        let message = msg
                
        let hasImage = message.assetUrl != nil && message.assetType?.starts(with: "image") == true
        let hasVideo = message.assetUrl != nil && message.assetType?.starts(with: "video") == true
        let bunnyVideoId = message.bunnyVideoId // ⚠️ Ensure this matches your Message model property name        
        print("🔍 [Data Trace] MessageId: \(messageId) | hasVideo: \(hasVideo) | bunnyVideoId: \(String(describing: bunnyVideoId))")
        
        // 2. Prepare Firestore atomic changes
        let conversationRef = db.collection("conversation").document(chatId)
        let messageRef = conversationRef.collection("messages").document(messageId)
        
        let batch = db.batch()
        batch.deleteDocument(messageRef)

        let updateData: [String: Any] = [
            "lastMessage": NSNull(),
            "lastMessagedAt": Date(),
            "lastMessagedBy": userName
        ]
        batch.updateData(updateData, forDocument: conversationRef)
        print(hasImage)
        // 3. Execute CDN deletion and Firestore updates concurrently
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                
                // Task A: Bunny CDN Deletion (Only triggers if image exists)
                if hasImage {
                    group.addTask {
                        let token = try await user.getIDToken()
                        
                        guard let url = URL(string: "https://www.thodea.com/api/deleteImageBunny") else {
                            throw URLError(.badURL)
                        }

                        // Payload meticulously structured to map to your Next.js parsing logic
                        let payload: [String: Any] = [
                            "query": [
                                "username": userName,
                                "email": user.email ?? "",
                                "message": [
                                    "convoId": self.chatId,
                                    "messageId": messageId
                                ]
                            ]
                        ]

                        let bodyData = try JSONSerialization.data(withJSONObject: payload)
                        
                        var request = URLRequest(url: url)
                        request.httpMethod = "POST"
                        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                        request.httpBody = bodyData

                        let (data, response) = try await URLSession.shared.data(for: request)
                        
                        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
                            let errorLog = String(data: data, encoding: .utf8) ?? "Unknown Error"
                            print("⚠️ Bunny CDN API Error: \(errorLog)")
                            throw URLError(.badServerResponse)
                        }
                    }
                }
                
                // Task B: Bunny CDN Video Deletion
                if hasVideo, let videoId = bunnyVideoId, !videoId.isEmpty {
                    
                    group.addTask {
                        let token = try await user.getIDToken()
                        guard let url = URL(string: "https://www.thodea.com/api/deleteVideoBunny") else { throw URLError(.badURL) }

                        let payload: [String: Any] = [
                            "videoId": videoId,
                            "username": userName,
                            "email": user.email ?? ""
                        ]

                        let bodyData = try JSONSerialization.data(withJSONObject: payload)
                        var request = URLRequest(url: url)
                        request.httpMethod = "POST"
                        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                        request.httpBody = bodyData

                        let (data, response) = try await URLSession.shared.data(for: request)

                        if let httpResponse = response as? HTTPURLResponse {
                            if !(200...299).contains(httpResponse.statusCode) {
                                throw URLError(.badServerResponse)
                            }
                        }
                        
                        // Check if server sent a 200 OK but embedded a "success: false" in the body
                        if let jsonObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                           let success = jsonObject["success"] as? Bool, !success {
                            print("⚠️ Bunny CDN Video API responded with 200 OK but success was FALSE.")
                        }
                    }
                }

                // Task B: Commit Firestore updates concurrently
                group.addTask {
                    try await batch.commit()
                }

                // Await both actions safely
                try await group.waitForAll()
            }
            print("✅ Successfully deleted message document and associated Bunny CDN media assets.")
            
        } catch {
            print("🔥 [Deletion Error] Process failed: \(error.localizedDescription)")
        }
    }


    deinit {
        // Clean up subscription natively when view leaves memory
        listener?.remove()
        convoListener?.remove()
    }
    
    func sendMessage(messageId: String, input: String, userName: String, assetUrl: String? = nil, assetType: String? = nil, bunnyVideoId: String? = nil, posterUrl: String? = nil, chat: Chat? = nil, videoAspect: Double? = nil, assetWidth: Int? = nil, assetHeight: Int? = nil
        ) async throws {
        // 1. References for the parent conversation and the nested messages sub-collection
        let conversationDocRef = db.collection("conversation").document(chatId)
        let messagesCollection = conversationDocRef.collection("messages")
        // Create a new document reference with an auto-generated ID (offline-ready)
        //let newMessageDocRef = messagesCollection.document()
        let newMessageDocRef = messagesCollection.document(messageId)
        
        let now = Date() // Shared timestamp matching your JS `date`
        
        // 2. Payloads
        var messageData: [String: Any] = [
            "message": input,
            "messagedBy": userName,
            "messagedAt": now,
            "loved": false
        ]
        if let videoAspect { messageData["videoAspect"] = videoAspect }
        if let assetWidth, let assetHeight {          // mirrors: ...(videoDims && { assetWidth, assetHeight })
            messageData["assetWidth"] = assetWidth
            messageData["assetHeight"] = assetHeight
        }
        // Dynamic payload matching: ...(finalAssetUrl && { assetUrl, assetType })
        if let assetUrl = assetUrl, let assetType = assetType {
            messageData["assetUrl"] = assetUrl
            messageData["assetType"] = assetType
        }
        
        // --- NEW VIDEO META MATCHING LOGIC ---
        if let bunnyVideoId = bunnyVideoId {
            messageData["bunnyVideoId"] = bunnyVideoId
        }
        if let posterUrl = posterUrl {
            messageData["posterUrl"] = posterUrl
        }

        var conversationUpdateData: [String: Any] = [
            "lastMessage": input,
            "lastMessagedAt": now,
            "lastMessagedBy": userName,
            "newMessageFrom": userName
        ]
        
        // 3. Atomic Batch Write (The Next.js Equivalent)
        // 3. Atomic Batch Write (The Next.js Equivalent)
        let batch = db.batch()
        batch.setData(messageData, forDocument: newMessageDocRef)
        
        if let chat = chat {
            let otherTargetUser = chat.otherUser(currentUsername: userName)
            let effectiveAllAccepted = liveAllAccepted ?? chat.allAccepted
            let effectiveStartedBy   = liveStartedBy   ?? chat.startedBy
            // Condition 1: Initializing a New Chat (startedBy is not set yet)
            if effectiveStartedBy == nil || effectiveStartedBy?.isEmpty == true {
                conversationUpdateData["allAccepted"] = false
                conversationUpdateData["startedBy"] = userName
                conversationUpdateData["acceptedBy"] = [userName]
                conversationUpdateData["empty"] = FieldValue.delete() // Optional: Mirroring Next.js empty: deleteField()
                
                if otherTargetUser != "~unknown" {
                    let userDocRef = db.collection("user").document(otherTargetUser)
                    batch.updateData(["chatRequest": true], forDocument: userDocRef)
                }
            }
            // Condition 2: Accepting a chat request (started by the other user)
            else if effectiveAllAccepted == false && effectiveStartedBy != userName {
                conversationUpdateData["allAccepted"] = true
                if let originalStarter = effectiveStartedBy {
                    conversationUpdateData["acceptedBy"] = [userName, originalStarter]
                } else {
                    conversationUpdateData["acceptedBy"] = [userName]
                }
                
                if otherTargetUser != "~unknown" {
                    let userDocRef = db.collection("user").document(otherTargetUser)
                    batch.updateData(["newChat": true], forDocument: userDocRef)
                }
            }
            // Condition 3: Normal Ongoing Chat
            else if effectiveAllAccepted == true {
                if otherTargetUser != "~unknown" {
                    let userDocRef = db.collection("user").document(otherTargetUser)
                    batch.updateData(["newChat": true], forDocument: userDocRef)
                }
            }
        }
        
        // Update the parent conversation fields
        batch.updateData(conversationUpdateData, forDocument: conversationDocRef)
    
        // Commit the batch atomically
        try await batch.commit()
    }
}
