//
//  ProfileBasicView.swift
//  thodea
//
//  Created by Nikolay Pevnev on 12/28/25.
//

import SwiftUI
import PhotosUI
import Firebase // Ensure you have Firebase imports for the fetch logic
import FirebaseAuth
import FirebaseDatabase
import FirebaseFirestore
import OSLog
import Kingfisher


struct ProfileBasicView: View {
    let username: String
    let isNavigated: Bool
    @State private var userName: String = "John Doe" // Sample username
    @State private var userImage: String = "profile_picture"
    @State private var selectedTab: String = "thoughts"
    @EnvironmentObject var viewModel: AuthViewModel
    @Environment(\.presentationMode) var presentationMode
    @State private var webViewData: WebViewData?
    @State private var isImageMenuOpen = false
    //@State private var isUploading = false
    // 2. ADD STATE VARIABLES FOR PHOTO SELECTION
    @State private var showPhotosPicker = false
    @State private var selectedPickerItem: PhotosPickerItem? = nil
    @State private var profileImageData: Data? = nil
    @State private var isPreviewOpen = false
    //let uploadService = UploadService(signedPostEndpoint: URL(string: "https://www.thodea.com/api/uploadURL")!)
    
    @StateObject private var thoughtsViewModel: ProfileThoughtsViewModel
    
    @EnvironmentObject var bunnyService: BunnyUploadService // <--- Use the shared instance
    
    @State private var isLoading: Bool
    // 1. Check if we are looking at our own profile
    var isCurrentUser: Bool {
        return viewModel.currentUser?.username == username
    }
    @State private var fetchedUser: ProfileInfo?
    @State private var fetchedProfileImageData: Data?
    @State private var fetchedProfileMiniImageData: Data?

    //@State private var isDeleting = false

    // TEST [REMOVE]
    @State private var isFollowingLocal: Bool = false
    private let followService = Follow()
    @State private var showLimitAlert = false // 🔔 For the 250 limit
    
    @State private var activeChatId: String? = nil
    @State private var isNavigatingToChat: Bool = false
    @State private var isNavigatingToChatsList: Bool = false
    @State private var isStartingChat: Bool = false
    
    private static let profileTabs = ["thoughts", "photos", "videos", "loved", "mentioned"]

    @State private var tabHeaderHeight: CGFloat = 48
    @State private var profileHeaderHeight: CGFloat = 0
    @State private var horizontalScrollID: String? = "thoughts"
    @State private var scrollCoordinator = ProfileScrollCoordinator(tabs: ProfileBasicView.profileTabs)
    @State private var isTopProfileScreen: Bool = true
    
    init(username: String, isNavigated: Bool) {
        self.username = username
        self.isNavigated = isNavigated
        _thoughtsViewModel = StateObject(wrappedValue: ProfileThoughtsViewModel(username: username))
        if isNavigated, let cached = ProfileCache.shared.get(username: username) {
            _fetchedUser = State(initialValue: cached.info)
            _fetchedProfileImageData = State(initialValue: cached.imageData)
            _fetchedProfileMiniImageData = State(initialValue: cached.miniImageData)
            _isLoading = State(initialValue: false)
        } else {
            _fetchedUser = State(initialValue: nil)
            _fetchedProfileImageData = State(initialValue: nil)
            _fetchedProfileMiniImageData = State(initialValue: nil)
            _isLoading = State(initialValue: true)
        }
    }

    // 1. Reusable Messages Button Component
    private var messagesButton: some View {
        ZStack(alignment: .topTrailing) {
            NavigationLink(destination: ChatsView()) {
                Image(systemName: "envelope")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 14.4)
                    .foregroundColor(Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255))
                    .padding(.trailing, 0)
            }
            .simultaneousGesture(TapGesture().onEnded {
                if viewModel.currentUser?.newChat == true {
                    viewModel.clearNewChatNotification()
                }
            })
        }
        .frame(width: 50, height: 24, alignment: .trailing)
        .overlay(alignment: .topTrailing) {
            if viewModel.currentUser?.newChat == true {
                Circle()
                    .fill(
                        Color(
                            red: 161 / 255,
                            green: 98 / 255,
                            blue: 7 / 255
                        )
                    )
                    .frame(width: 8, height: 8)
                    .shadow(color: .black.opacity(0.4), radius: 1.5, x: 0, y: 1)
                    .offset(x: 2.5, y: 1.5)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        //.border(.green, width: 1)
    }

    private var hasProfileUrl: Bool {
        if isCurrentUser {
            // If it's me, check my local view model
            guard let url = viewModel.currentUser?.profileUrl else { return false }
            return !url.isEmpty
        } else {
            // If it's another user:
            // 1. If fetchedUser is nil, we are still loading profile info -> Return true (Wait)
            // 2. If fetchedUser is loaded, check if they have a URL
            guard let user = fetchedUser else { return true }
            guard let url = user.profileUrl else { return false }
            return !url.isEmpty
        }
    }
    
    private var hasBio: Bool {
        guard let bio = displayBio else { return false }
        return !bio.isEmpty
    }
    
    private func emptyTabText(for tab: String) -> String {
        switch tab {
        case "photos":
            return "No photos yet."
        case "videos":
            return "No videos yet."
        case "loved":
            return "No loved thoughts."
        case "mentioned":
            return "No mentions yet."
        default:
            return "No thoughts yet."
        }
    }

    var displayBio: String? {
        isCurrentUser ? viewModel.currentUser?.bio : fetchedUser?.bio
    }
    
    var displayFollowers: Int? {
        if isCurrentUser {
            return viewModel.currentUser?.followers
        }
        // If fetchedUser is nil, this returns nil (the "loading" state)
        return fetchedUser?.followers
    }

    var displayFollowing: Int? {
        if isCurrentUser {
            return viewModel.currentUser?.followings
        }
        return fetchedUser?.following
    }
    
    var displayThoughts: Int? {
        isCurrentUser ? viewModel.currentUser?.thoughts : fetchedUser?.thoughts
    }
    
    var displayImageData: Data? {
        isCurrentUser ? viewModel.profileImageData : fetchedProfileImageData
    }
    
    var miniImageData: Data? {
        isCurrentUser ? viewModel.profileMiniImageData : fetchedProfileMiniImageData
    }
    
    // Helper within the View or as a private func
    private func followerText(for count: Int?) -> String {
        guard let count = count else { return "" } // Show nothing while loading
        let formatted = formatNumber(abs(count))
        let label = abs(count) == 1 ? "follower" : "followers"
        return "\(formatted) \(label)"
    }

    private func followingText(for count: Int?) -> String {
        guard let count = count else { return "" }
        return "\(formatNumber(count)) following"
    }
    
    
    var body: some View {
        
        ZStack {
            // 🔹 Screen background
            Color(red: 17/255, green: 24/255, blue: 39/255)
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                if isCurrentUser && !isNavigated {
                    HStack() {
                        VStack {
                            NavigationLink(destination: SettingsView()) {
                                SettingsSVG()
                                    .scaleEffect(0.8, anchor: .leading)
                                    .font(.headline)
                                    .frame(maxWidth: 50, alignment: .leading)
                                    .compositingGroup()
                            }
                        }
                        
                        Text(username)
                            .font(.system(size: 18, weight: .bold))
                            .frame(maxWidth: .infinity, alignment: .center)
                        
                        messagesButton
                    }
                    .frame(maxWidth: .infinity, maxHeight: 30, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 6)
                    .background(Color(red: 17/255, green: 24/255, blue: 39/255))
                    .zIndex(1)
                }
                
                GeometryReader { geo in
                    let topInsetHeight = profileHeaderHeight + tabHeaderHeight
                    let minContentHeight = max(0, geo.size.height - tabHeaderHeight + 1)

                    ZStack(alignment: .top) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 0) {
                                ForEach(Self.profileTabs, id: \.self) { tab in
                                    ProfileTabScrollPage(
                                        tab: tab,
                                        tabBox: scrollCoordinator.box(for: tab),
                                        coordinator: scrollCoordinator,
                                        topInsetHeight: topInsetHeight,
                                        profileHeaderHeight: profileHeaderHeight,
                                        minContentHeight: minContentHeight
                                    ) {
                                        tabContent(for: tab)
                                    }
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .id(tab)
                                }
                            }
                            .scrollTargetLayout()
                            .background {
                                HorizontalPopGestureBridge(
                                    shouldAllowPop: !isTopProfileScreen || !isNavigated || selectedTab == "thoughts",
                                    shouldRequirePopFailure: isTopProfileScreen && isNavigated && selectedTab == "thoughts"
                                )
                            }
                        }
                        .scrollTargetBehavior(.paging)
                        .scrollPosition(id: $horizontalScrollID)
                        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                        .onScrollPhaseChange { _, newPhase in
                            if newPhase == .interacting {
                                scrollCoordinator.syncInactiveTabs(
                                    excluding: selectedTab,
                                    headerHeight: profileHeaderHeight
                                )
                            }
                        }
                        .onChange(of: selectedTab) { oldTab, newTab in
                            scrollCoordinator.syncInactiveTabs(
                                excluding: oldTab,
                                headerHeight: profileHeaderHeight
                            )
                            scrollCoordinator.activeTab = newTab
                            if horizontalScrollID != newTab {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    horizontalScrollID = newTab
                                }
                            }
                        }
                        .onChange(of: horizontalScrollID) { _, newID in
                            guard let newID, selectedTab != newID else { return }
                            scrollCoordinator.syncInactiveTabs(
                                excluding: selectedTab,
                                headerHeight: profileHeaderHeight
                            )
                            scrollCoordinator.activeTab = newID
                            selectedTab = newID
                        }

                        ProfileCollapsibleHeaderOverlay(
                            collapseState: scrollCoordinator.collapseState,
                            profileHeaderHeight: profileHeaderHeight,
                            onDragChanged: { translation in
                                scrollCoordinator.handleHeaderDragChanged(translation: translation)
                            },
                            onDragEnded: { predictedTranslation, rawTranslation in
                                if let swipeStep = scrollCoordinator.handleHeaderDragEnded(
                                    predictedTranslation: predictedTranslation,
                                    rawTranslation: rawTranslation
                                ) {
                                    switchTab(by: swipeStep)
                                }
                            }
                        ) { isHeaderInteractive in
                            VStack(spacing: 0) {
                                profileHeaderSection
                                    .background(Color(red: 17/255, green: 24/255, blue: 39/255))
                                    .allowsHitTesting(isHeaderInteractive)
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newHeight in
                                        let oldHeight = profileHeaderHeight
                                        profileHeaderHeight = newHeight
                                        if oldHeight > 0, abs(newHeight - oldHeight) > 0.5 {
                                            scrollCoordinator.handleHeaderHeightChange(
                                                oldHeight: oldHeight,
                                                newHeight: newHeight
                                            )
                                        }
                                    }

                                ProfileStickyTabsHeader(
                                    selectedTab: $selectedTab,
                                    hasBio: hasBio,
                                    thoughtsCount: displayThoughts
                                )
                                .padding(.horizontal, 16)
                                .padding(.bottom, 4)
                                .background(Color(red: 17/255, green: 24/255, blue: 39/255))
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newValue in
                                    tabHeaderHeight = newValue
                                }
                            }
                        }
                        .zIndex(2)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
                }
            }
            // --- ALERTS & SHEETS ---
            .alert("Max 250 following", isPresented: $showLimitAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("You cannot follow more than 250 users.")
            }
            .task {
                // Only fetch if we are NOT the current user
                if !isCurrentUser, isNavigated, !username.isEmpty, viewModel.currentUser != nil {
                       await loadInitial()
                   }
            }
            .onReceive(NotificationCenter.default.publisher(for: .userFollowInfoUpdated)) { notification in
                guard let userInfo = notification.userInfo,
                      let targetUsername = userInfo["username"] as? String else { return }
                
                // Only update if the notification is for the profile currently on this screen
                if self.username == targetUsername {
                    // ⭐️ THE FIX: Just pull the freshly updated data from the cache!
                    // This prevents double-counting because the Cache already did the exact math.
                    if let freshData = ProfileCache.shared.get(username: targetUsername) {
                        self.fetchedUser = freshData.info
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .openProfileChats)) { _ in
                guard isCurrentUser, !isNavigated, isTopProfileScreen else { return }
                if viewModel.currentUser?.newChat == true {
                    viewModel.clearNewChatNotification()
                }
                isNavigatingToChatsList = true
            }
            .navigationDestination(isPresented: $isNavigatingToChatsList) {
                ChatsView()
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("resetProfileScroll"))) { _ in
                            resetScrollToTop()
                        }
            .sheet(item: $webViewData) { data in
                FullScreenModalView(url: data.url)
                    .edgesIgnoringSafeArea(.all)
            }
            // 4. ATTACH THE PHOTO PICKER MODIFIER TO THE MAIN VIEW
            .photosPicker(isPresented: $showPhotosPicker, selection: $selectedPickerItem, matching: .images)
            // 5. HANDLE DATA LOADING WHEN SELECTION CHANGES
            .onChange(of: selectedPickerItem) { oldItem, newItem in
                Task {
                    guard let item = newItem else {
                        Logger.media.warning("Picker dismissed without selection.")
                        return
                    }
                    
                    Logger.media.info("🏁 Starting image replacement process...")
                    
                    await MainActor.run {
                        viewModel.isUploading = true
                    }
                    
                    do {
                        // 1. Cleanup old image
                        if viewModel.profileImageData != nil {
                            Logger.media.debug("Existing profile data found. Initiating removal.")
                            try await viewModel.removeProfileImage(skipLocalCleanup: true)
                            Logger.media.info("Successfully removed old profile image from storage.")
                        }
                        
                        // 2. Load and validate data
                        Logger.media.debug("Loading transferable data from picker...")
                        // Pro Tip: Avoid 'try?' so we can catch the specific loading error
                        let data = try await item.loadTransferable(type: Data.self)
                        
                        guard let data = data else {
                            Logger.media.error("Failed to extract Data from PhotosPickerItem.")
                            await MainActor.run { viewModel.isUploading = false }
                            return
                        }
                        
                        let ext = await item.fileExtension() ?? "jpg"
                        
                        await MainActor.run {
                            viewModel.profileImageData = data
                            viewModel.profileImageExtension = ext
                            Logger.media.info("Local state updated: Data loaded (\(data.count) bytes), extension: \(ext)")
                        }
                        
                        // 3. Hand off to upload
                        Logger.media.info("🚀 Passing control to performImageUploadAndFinish()")
                        performImageUploadAndFinish()
                        
                    } catch {
                        // Logs the full error details to the system console
                        Logger.media.fault("❌ Image Replacement Failed: \(error.localizedDescription, privacy: .public)")
                        
                        await MainActor.run {
                            viewModel.isUploading = false
                            isImageMenuOpen = false
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: $isImageMenuOpen) {
                ZStack {
                    
                    // 🔹 Background tap closes menu (same as onClick in React)
                    Color(red: 17/255, green: 24/255, blue: 39/255)
                        .ignoresSafeArea()
                        .onTapGesture {
                            if !viewModel.isUploading {
                                isImageMenuOpen = false
                            }
                        }
                    
                    // TOP-aligned menu
                    VStack(alignment: .center, spacing: 0) {
                        // Image Help
                        modalButton(title: "Image Help")
                        
                        // Preview
                        modalButton(title: "Preview") {
                            isImageMenuOpen = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                isPreviewOpen = true
                            }
                        }
                        .padding(.top, 24)
                        
                        // Remove
                        modalButton(title: "Remove") {
                            Task {
                                do {
                                    isImageMenuOpen = false
                                    await MainActor.run {viewModel.isDeleting = true }
                                    selectedPickerItem = nil
                                    try await viewModel.removeProfileImage()
                                    
                                    await MainActor.run {
                                        viewModel.isDeleting = false
                                        viewModel.isUploading = false
                                        isImageMenuOpen = false
                                    }
                                } catch {
                                    await MainActor.run {
                                        viewModel.isDeleting = false
                                        viewModel.isUploading = false
                                        isImageMenuOpen = false
                                    }
                                    print("Delete failed: \(error)")
                                }
                            }
                        }
                        .padding(.top, 24)
                        
                        // Upload
                        modalButton(title: "Upload") {
                            // 1. Close the menu immediately
                            isImageMenuOpen = false
                            
                            // 2. Add a tiny delay to allow the menu to dismiss cleanly
                            // before the picker tries to present itself.
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                showPhotosPicker = true
                            }
                        }
                        .padding(.top, 24)
                        
                        Spacer()   // pushes buttons to start at top
                    }
                    .padding(.top, 20)
                    .padding(.horizontal, 30)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Color.clear)
                }
                .background(Color.clear)
            }
            .fullScreenCover(isPresented: $isPreviewOpen) {
                
                // Check if the image data exists before showing the preview
                if let data = displayImageData, let uiImage = UIImage(data: data) {
                    
                    ZStack {
                        // 1. Full-screen background (like the white/black div in Next.js)
                        Color.black.opacity(0.95)
                            .ignoresSafeArea()
                        
                        // 2. The centered image
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        
                        VStack {
                            HStack {
                                Spacer()
                                Button {
                                    isPreviewOpen = false
                                    // Optional: Re-open the Image Menu for 'Image Help' or 'Remove'
                                    if isCurrentUser { isImageMenuOpen = true}
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .symbolRenderingMode(.hierarchical)
                                        .font(.largeTitle)
                                        .foregroundColor(.blue)
                                        .foregroundStyle(.gray)
                                        .padding(2)
                                }
                            }
                            Spacer()
                        }
                    }
                    // 4. Tap gesture on the whole view to close it and reopen the menu
                    .onTapGesture {
                        isPreviewOpen = false
                        // Re-open the Image Menu
                        if isCurrentUser { isImageMenuOpen = true}
                    }
                    
                } else {
                    // Fallback if image data is somehow missing
                    Text("No image to preview")
                        .onAppear {
                            isPreviewOpen = false // Close the preview if no image exists
                        }
                }
            }
            //.border(.red, width: 2)
            .navigationBarBackButtonHidden(true)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isNavigated {
                    // The Back Button (Leading)
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(action: {
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.blue.opacity(0.8))
                        }
                    }
                    
                    ToolbarItem(placement: .principal) {
                        Text(username)
                            .font(.system(size: 18, weight: .bold))
                    }
                        
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if isCurrentUser {
                            messagesButton
                        } else {
                           /* NavigationLink(destination: MessagesView(username: username, miniImageData: miniImageData)) {
                                Image(systemName: "paperplane.fill")
                                    .foregroundColor(Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255))
                                    .font(.title2)
                                    .scaleEffect(0.8)
                                    .frame(maxWidth: 50, alignment: .trailing)
                            }*/
                 
                            
                            
                            Button {
                                guard let currentUsername = viewModel.currentUser?.username else { return }
                                isStartingChat = true
                                
                                Task {
                                    if let convoId = await startConversation(with: username, currentUsername: currentUsername) {
                                        await MainActor.run {
                                            self.activeChatId = convoId
                                            self.isStartingChat = false
                                            self.isNavigatingToChat = true
                                        }
                                    } else {
                                        await MainActor.run { isStartingChat = false }
                                    }
                                }
                            } label: {
                                Image(systemName: "paperplane.fill")
                                    .foregroundColor(Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255))
                                    .font(.title2)
                                    .scaleEffect(0.64)
                                    .frame(maxWidth: 50, alignment: .trailing)
                            }
                            .disabled(isStartingChat)
                        }
                    }
                }
            }
            .onAppear {
                isTopProfileScreen = true
                NotificationCenter.default.post(name: .recheckProcessingVideos, object: nil)
                // Matches your Next.js useEffect mounting lifecycle conditions
                if isCurrentUser && !isNavigated {
                    viewModel.listenToCurrentUser()
                    resetScrollToTop()
                }
            }
            .onDisappear {
                isTopProfileScreen = false
            }
        }
        .navigationDestination(isPresented: $isNavigatingToChat) {
            MessagesView(
                username: username,
                chat: Chat(
                    id: activeChatId,
                    chatUsers: [viewModel.currentUser?.username ?? "", username],
                    startedAt: Date(),
                    imageURL: fetchedUser?.profileMiniUrl
                ),
                onDelete: {
                    if let chatId = activeChatId {
                        // 1. Perform actual backend/Firestore deletion
                        ChatsViewModel().deleteChat(chatId: chatId) // Or your shared ChatService.deleteChat(chatId: chatId)
                    }
                    // 2. Clear local active state
                    activeChatId = nil
                    //isNavigatingToChat = false
                }
            )
        }
    }
    
    private var profileHeaderSection: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(red: 17/255, green: 24/255, blue: 39/255))
                        .frame(width: 100, height: 100)
                        .shadow(color: Color.black.opacity(0.6), radius: 4, x: 0, y: 2)

                    if let data = displayImageData, let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 100, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else if let urlStr = isCurrentUser ? viewModel.currentUser?.profileUrl : fetchedUser?.profileUrl,
                              let url = URL(string: urlStr) {
                        KFImage(url)
                            .loadDiskFileSynchronously()
                            .placeholder {
                                ShimmerView()
                                    .frame(width: 100, height: 100)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .contentShape(Rectangle())
                            }
                            .resizable()
                            .scaledToFill()
                            .frame(width: 100, height: 100)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else if hasProfileUrl {
                        ShimmerView()
                            .frame(width: 100, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        Image(systemName: "person.fill")
                            .resizable()
                            .scaledToFit()
                            .padding(10)
                            .foregroundColor(.gray)
                    }
                }
                .frame(width: 100, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(RoundedRectangle(cornerRadius: 12))
                .onTapGesture {
                    if isCurrentUser {
                        if !isNavigated {
                            if viewModel.profileImageData == nil {
                                showPhotosPicker = true
                            } else {
                                isImageMenuOpen = true
                            }
                        } else if viewModel.profileImageData != nil {
                            isPreviewOpen = true
                        }
                    } else if displayImageData != nil {
                        isPreviewOpen = true
                    }
                }

                VStack {
                    let followersCount = abs(displayFollowers ?? 0)
                    let hasFollowers = followersCount > 0

                    NavigationLink(destination: FollowsView(
                        username: username,
                        listType: "followers",
                        dateDisabled: false
                    )) {
                        HStack {
                            Text(followerText(for: displayFollowers))
                                .font(.system(size: 17)).fixedSize()
                                .foregroundColor(.white.opacity(0.9))

                            Spacer()

                            HStack(spacing: 0) {
                                Rectangle()
                                    .fill(Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255))
                                    .frame(height: 3)
                                    .padding(0)

                                Rectangle()
                                    .fill(Color(red: 7 / 255, green: 89 / 255, blue: 133 / 255))
                                    .frame(width: 8, height: 8, alignment: .trailing)
                                    .padding(0)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(hasFollowers)

                    let followingCount = abs(displayFollowing ?? 0)
                    let hasFollowing = followingCount > 0

                    NavigationLink(destination: FollowsView(
                        username: username,
                        listType: "following",
                        dateDisabled: false
                    )) {
                        HStack {
                            Text(followingText(for: displayFollowing))
                                .font(.system(size: 17)).fixedSize()
                                .foregroundColor(.white.opacity(0.9))

                            Spacer()

                            HStack(spacing: 0) {
                                Rectangle()
                                    .fill(Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255))
                                    .frame(height: 3)
                                    .padding(0)

                                Rectangle()
                                    .fill(Color(red: 7 / 255, green: 89 / 255, blue: 133 / 255))
                                    .frame(width: 8, height: 8, alignment: .trailing)
                                    .padding(0)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(hasFollowing)

                    if !isCurrentUser {
                        let amIFollowing = fetchedUser?.isFollowing ?? false

                        FollowActionRow(isFollowing: amIFollowing) {
                            var transaction = Transaction()
                            transaction.animation = nil

                            withTransaction(transaction) {
                                handleFollowToggle()
                            }
                        }
                        .disabled(isLoading)
                        .opacity(isLoading ? 0.5 : 1)
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                }
                .padding(.leading, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: 100)
            .padding(.top, 4)
            .padding(.bottom, 4)

            if let bio = displayBio, !bio.isEmpty {
                HStack {
                    Text(bio.toMarkdown())
                        .font(.system(size: 17))
                        .foregroundColor(Color(red: 156/255, green: 163/255, blue: 175/255))
                        .lineLimit(3)
                        .tint(.blue)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .environment(\.openURL, OpenURLAction { url in
                            webViewData = WebViewData(url: url)
                            return .handled
                        })
                    Spacer()
                }
                .padding(.top, 6)
            }
        }
        .padding(.bottom, hasBio ? 4 : 4)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func tabContent(for tab: String) -> some View {
        if tab == "thoughts" {
            ProfileThoughtsSectionView(
                viewModel: thoughtsViewModel,
                profileUsername: username,
                currentLoggedUser: viewModel.currentUser?.username ?? "",
                isThoughtsTab: true
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        } else {
            Text(emptyTabText(for: tab))
                .foregroundColor(Color(red: 156/255, green: 163/255, blue: 175/255))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .top)
                .padding(.horizontal, 16)
                .padding(.vertical, 64)
        }
    }

    private func switchTab(by delta: Int) {
        guard let currentIndex = Self.profileTabs.firstIndex(of: selectedTab) else { return }
        let nextIndex = currentIndex + delta
        if nextIndex < 0 && isNavigated {
            presentationMode.wrappedValue.dismiss()
            return
        }
        guard Self.profileTabs.indices.contains(nextIndex) else { return }
        selectedTab = Self.profileTabs[nextIndex]
    }

    private func resetScrollToTop() {
        guard isCurrentUser && !isNavigated else { return }

        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            if horizontalScrollID != "thoughts" {
                horizontalScrollID = "thoughts"
            }
            if selectedTab != "thoughts" {
                selectedTab = "thoughts"
            }
            scrollCoordinator.resetAll()
        }
    }
    
    /// Checks cache first; if missing, fetches from network.
    func loadInitial() async {
        guard !username.isEmpty else {
            isLoading = false
            return
        }
        // 1. Check if data exists in Cache
        if let cachedData = ProfileCache.shared.get(username: username) {
            //print("🟢 [ProfileBasicView] Cache HIT for \(username)")
            
            // Immediately populate UI with cached data
            self.fetchedUser = cachedData.info
            self.fetchedProfileImageData = cachedData.imageData
            self.fetchedProfileMiniImageData = cachedData.miniImageData
            self.isLoading = false
            return
        }
        
        // 2. If no cache, fetch from network
        //print("🟡 [ProfileBasicView] Cache MISS for \(username). Fetching...")
        await loadUserProfile()
    }
    
    func loadUserProfile() async {
        guard !username.isEmpty else {
            await MainActor.run { isLoading = false }
            return
        }
        isLoading = true
        do {
            // Fetch the profile struct (DB + Firestore)
            let profile = try await fetchProfile(targetUsername: username, currentUsername: viewModel.currentUser?.username)
            
            var profileImage: Data? = nil
            var profileMiniImage: Data? = nil

            // Fetch the Image if URL exists
            if let urlString = profile.profileUrl, let url = URL(string: urlString) {
                let (data, _) = try await URLSession.shared.data(from: url)
                profileImage = data
            }
            
            // Fetch the Image if URL exists
            if let miniUrlString = profile.profileMiniUrl, let miniUrl = URL(string: miniUrlString) {
                let (data, _) = try await URLSession.shared.data(from: miniUrl)
                profileMiniImage = data
            }
            
            // 3. Update State on Main Thread
            await MainActor.run {
                self.fetchedUser = profile
                self.fetchedProfileImageData = profileImage
                self.fetchedProfileMiniImageData = profileMiniImage
                self.isLoading = false
                
                // 4. Save to Cache immediately after fetching
                ProfileCache.shared.save(username: username, info: profile, imageData: profileImage, miniImageData: profileMiniImage)
                //print("💾 [ProfileBasicView] Saved \(username) to Cache")
            }
        } catch {
            print("❌ Failed to load user profile: \(error)")
            await MainActor.run { isLoading = false }
        }
    }
    
    func performImageUploadAndFinish() {
        // 1. Ensure we have the raw data and user context
        guard let rawData = viewModel.profileImageData,
              let username = viewModel.currentUser?.username else {
            return
        }

        Task {
            do {
                // 2. Start UI Loading State
                await MainActor.run { viewModel.isUploading = true }

                // 3. JPEG COMPRESSION STEP
                // Convert Data -> UIImage -> Compressed JPEG Data
                guard let uiImage = UIImage(data: rawData),
                      let compressedData = uiImage.jpegData(compressionQuality: 0.80) else {
                    throw UploadError.compressionFailed
                }

                // 4. Define metadata
                let ext = "jpg" // Since we forced JPEG compression, extension is now jpg
                let timestamp = Int(Date().timeIntervalSince1970 * 1000)
                
                // 5. Upload to Bunny
                // The service now handles the signing and the PUT request
                let finalCdnUrl = try await bunnyService.uploadImage(
                    data: compressedData,
                    username: username,
                    fileExtension: ext,
                    path: "user/\(username)/asset\(timestamp).\(ext)"
                )

                // Check if we got a URL back (since the function returns String?)
                guard let urlToSave = finalCdnUrl else {
                    throw UploadError.uploadFailed
                }
                
                viewModel.primeCache(with: compressedData, for: urlToSave)

                try await updateProfileUrlInFirestore(username: username, url: urlToSave)
                                    
                // 7. Success Cleanup
                await MainActor.run {
                    // Keep the compressed data in memory for the local UI to save RAM
                    viewModel.profileImageData = compressedData
                    viewModel.isUploading = false
                    isImageMenuOpen = false
                    bunnyService.progress = 0.0
                    bunnyService.isUploading = false
                }
                
            } catch {
                await MainActor.run {
                    viewModel.isUploading = false
                    bunnyService.progress = 0.0
                    bunnyService.isUploading = false}
                    print("Upload failed: \(error.localizedDescription)")
                    // Trigger your error alert here
            }
        }
    }
    
    func handleFollowToggle() {
        guard let myUsername = viewModel.currentUser?.username,
              let targetUser = fetchedUser else { return }
        
        let isCurrentlyFollowing = targetUser.isFollowing
        let myCurrentCount = viewModel.currentUser?.followings ?? 0
        
        // 1. LIMIT CHECK
        // Only check if we are attempting to Follow (currently NOT following)
        if !isCurrentlyFollowing {
            if abs(myCurrentCount) >= 250 {
                print("🚫 Max 250 following limit reached")
                showLimitAlert = true
                return
            }
        }
        
        // 2. OPTIMISTIC UPDATE (Update UI immediately)
        let delta = isCurrentlyFollowing ? -1 : 1
        // Flip the boolean
        fetchedUser?.isFollowing.toggle()
        
        // Update the counts visually
        if isCurrentlyFollowing {
            // We are unfollowing: Decrease
            fetchedUser?.followers -= 1
            viewModel.currentUser?.followings = (viewModel.currentUser?.followings ?? 0) - 1
        } else {
            // We are following: Increase
            fetchedUser?.followers += 1
            viewModel.currentUser?.followings = (viewModel.currentUser?.followings ?? 0) + 1
        }
        
        ProfileCache.shared.updateFollowerCount(username: targetUser.username, delta: delta)
        
        NotificationCenter.default.post(
            name: .userFollowInfoUpdated,
            object: nil,
            userInfo: [
                "username": targetUser.username,
                "change": delta,
                "currentUsername": myUsername,
                "targetImage": targetUser.profileMiniUrl as Any,
                "targetFollowers": targetUser.followers as Any,
                "currentImage": viewModel.currentUser?.profileMiniUrl as Any,
                "currentFollowers": viewModel.currentUser?.followers as Any
            ]
        )
    
        // 3. SERVICE CALL
        Task {
            do {
                try await followService.followUser(
                    userToFollow: targetUser.username,
                    userFollowing: myUsername,
                    isFollowing: isCurrentlyFollowing // Pass the OLD state
                )
                print("✅ Successfully \(isCurrentlyFollowing ? "unfollowed" : "followed") \(targetUser.username)")
                
                // Optional: Force a background refresh to ensure consistency
                // await loadUserProfile()
                
            } catch {
                print("❌ Follow action failed: \(error)")
                
                // 4. REVERT UI ON FAILURE
                await MainActor.run {
                    fetchedUser?.isFollowing = isCurrentlyFollowing // Reset to old state
                    
                    // Revert counts
                    if isCurrentlyFollowing {
                        fetchedUser?.followers += 1
                        viewModel.currentUser?.followings = (viewModel.currentUser?.followings ?? 0) + 1
                    } else {
                        fetchedUser?.followers -= 1
                        viewModel.currentUser?.followings = (viewModel.currentUser?.followings ?? 0) - 1
                    }
                    
                    // 🔥 REVERT THE BROADCAST
                    ProfileCache.shared.updateFollowerCount(username: targetUser.username, delta: -delta)
                    // We send the OPPOSITE change (-delta) to undo the list update
                    NotificationCenter.default.post(
                        name: .userFollowInfoUpdated,
                        object: nil,
                        userInfo: [
                            "username": targetUser.username,
                            "change": -delta
                        ]
                    )
                }
            }
        }
    }
}


#Preview {
    ProfileBasicView(username: "delete", isNavigated: false)
        .environmentObject(AuthViewModel())
}

struct RemoveIcon: View {
    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255), lineWidth: 2)
                .frame(width: 20, height: 20)

            Rectangle()
                .fill(Color(red: 192/255, green: 192/255, blue: 192/255))
                .frame(width: 10, height: 2)
                .cornerRadius(5)
        }
    }
}

struct AddIcon: View {
    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255), lineWidth: 2)
                .frame(width: 20, height: 20)

            Rectangle()
                .fill(Color(red: 192/255, green: 192/255, blue: 192/255))
                .frame(width: 10, height: 2)
                .cornerRadius(5)

            Rectangle()
                .fill(Color(red: 192/255, green: 192/255, blue: 192/255))
                .frame(width: 2, height: 10)
                .cornerRadius(5)
        }
    }
}

struct FollowActionRow: View {
    let isFollowing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Spacer()   // ⬅️ pushes content to the right
                Text(isFollowing ? "Unfollow" : "Follow")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                if isFollowing {
                    RemoveIcon()
                } else {
                    AddIcon()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}




struct Follow {
    private let fdb = Firestore.firestore()
    private let rdb = Database.database().reference()
    
    // Equivalent to your NextJS `followUser`
    func followUser(userToFollow: String, userFollowing: String, isFollowing: Bool) async throws {
        if !isFollowing {
            // MARK: - Follow Logic
            
            // 1. Update Realtime DB Counters (Atomic Increment)
            let updates: [AnyHashable: Any] = [
                "user/\(userToFollow)/followers": ServerValue.increment(-1),
                "user/\(userFollowing)/following": ServerValue.increment(-1)
            ]
            try await rdb.updateChildValues(updates)
            
            // 2. Set New Follower (Firestore Subcollection)
            let followerData: [String: Any] = [
                "username": userFollowing,
                "followedAt": FieldValue.serverTimestamp()
            ]
            try await fdb.collection("user").document(userToFollow).collection("followers").document(userFollowing).setData(followerData)
            
            // 3. Set New Following (Firestore Subcollection)
            let followingData: [String: Any] = [
                "username": userToFollow,
                "followedAt": FieldValue.serverTimestamp()
            ]
            try await fdb.collection("user").document(userFollowing).collection("following").document(userToFollow).setData(followingData)
            
            // 4. Update Following Array (Firestore Array Union)
            try await fdb.collection("user").document(userFollowing).updateData([
                "following": FieldValue.arrayUnion([userToFollow])
            ])
            
        } else {
            // MARK: - Unfollow Logic
            
            // 1. Update Realtime DB Counters
            let updates: [AnyHashable: Any] = [
                "user/\(userToFollow)/followers": ServerValue.increment(1),
                "user/\(userFollowing)/following": ServerValue.increment(1)
            ]
            try await rdb.updateChildValues(updates)
            
            // 2. Delete Documents
            try await fdb.collection("user").document(userToFollow).collection("followers").document(userFollowing).delete()
            try await fdb.collection("user").document(userFollowing).collection("following").document(userToFollow).delete()
            
            // 3. Remove from Following Array
            try await fdb.collection("user").document(userFollowing).updateData([
                "following": FieldValue.arrayRemove([userToFollow])
            ])

        }
    }
    
}


@MainActor
private final class HeaderCollapseState: ObservableObject {
    @Published var collapseY: CGFloat = 0
}

@MainActor
private final class TabScrollBox: ObservableObject {
    @Published var position = ScrollPosition(point: .zero)
    var offsetY: CGFloat = 0
}

@MainActor
private final class ProfileScrollCoordinator {
    enum HeaderDragAxis { case vertical, horizontal }

    let tabs: [String]
    let collapseState = HeaderCollapseState()
    let tabBoxes: [String: TabScrollBox]
    var activeTab: String
    private var isSyncing = false
    private var headerDragAxis: HeaderDragAxis?
    private var headerDragStartOffset: CGFloat?

    init(tabs: [String]) {
        self.tabs = tabs
        self.activeTab = tabs.first ?? "thoughts"
        self.tabBoxes = Dictionary(uniqueKeysWithValues: tabs.map { ($0, TabScrollBox()) })
    }

    func box(for tab: String) -> TabScrollBox {
        tabBoxes[tab] ?? TabScrollBox()
    }

    func handleScrollOffset(tab: String, offsetY: CGFloat, headerHeight: CGFloat) {
        box(for: tab).offsetY = offsetY
        guard tab == activeTab, !isSyncing else { return }
        let clamped = headerHeight > 0 ? min(max(0, offsetY), headerHeight) : 0
        if abs(collapseState.collapseY - clamped) > 0.25 {
            collapseState.collapseY = clamped
        }
    }

    func syncInactiveTabs(excluding excludedTab: String, headerHeight: CGFloat) {
        guard headerHeight > 0, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let target = collapseState.collapseY
        let isCollapsed = target >= headerHeight - 0.5

        for tab in tabs where tab != excludedTab {
            let current = box(for: tab).offsetY
            if isCollapsed {
                if current < headerHeight - 0.5 {
                    scrollTo(tab: tab, y: headerHeight, animated: false)
                }
            } else if abs(current - target) > 0.5 {
                scrollTo(tab: tab, y: target, animated: false)
            }
        }
    }

    func handleHeaderHeightChange(oldHeight: CGFloat, newHeight: CGFloat) {
        guard collapseState.collapseY >= oldHeight - 0.5 else { return }
        isSyncing = true
        defer { isSyncing = false }

        let delta = newHeight - oldHeight
        for tab in tabs {
            let current = box(for: tab).offsetY
            if current >= oldHeight - 0.5 {
                scrollTo(tab: tab, y: max(0, current + delta), animated: false)
            }
        }
        collapseState.collapseY = newHeight
    }

    func scrollTo(tab: String, y: CGFloat, animated: Bool) {
        let targetBox = box(for: tab)
        if animated {
            withAnimation(.easeOut(duration: 0.22)) {
                targetBox.position.scrollTo(y: y)
            }
        } else {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                targetBox.position.scrollTo(y: y)
            }
        }
    }

    func handleHeaderDragChanged(translation: CGSize) {
        if headerDragAxis == nil {
            headerDragAxis = abs(translation.height) >= abs(translation.width) ? .vertical : .horizontal
            if headerDragAxis == .vertical {
                headerDragStartOffset = box(for: activeTab).offsetY
            }
        }
        guard headerDragAxis == .vertical, let startOffset = headerDragStartOffset else { return }
        scrollTo(tab: activeTab, y: max(0, startOffset - translation.height), animated: false)
    }

    func handleHeaderDragEnded(predictedTranslation: CGSize, rawTranslation: CGSize) -> Int? {
        let axis = headerDragAxis
        let startOffset = headerDragStartOffset
        headerDragAxis = nil
        headerDragStartOffset = nil

        if axis == .vertical, let startOffset {
            let predictedY = max(0, startOffset - predictedTranslation.height)
            scrollTo(tab: activeTab, y: predictedY, animated: true)
            return nil
        } else if axis == .horizontal, abs(rawTranslation.width) > 40 {
            return rawTranslation.width < 0 ? 1 : -1
        }
        return nil
    }

    func resetAll() {
        isSyncing = true
        defer { isSyncing = false }

        activeTab = tabs.first ?? "thoughts"
        collapseState.collapseY = 0
        for tab in tabs where abs(box(for: tab).offsetY) > 0.5 {
            box(for: tab).offsetY = 0
            scrollTo(tab: tab, y: 0, animated: false)
        }
    }
}

private struct ProfileCollapsibleHeaderOverlay<HeaderContent: View>: View {
    @ObservedObject var collapseState: HeaderCollapseState
    let profileHeaderHeight: CGFloat
    let onDragChanged: (CGSize) -> Void
    let onDragEnded: (CGSize, CGSize) -> Void
    @ViewBuilder let content: (_ isHeaderInteractive: Bool) -> HeaderContent

    var body: some View {
        let isHeaderInteractive = profileHeaderHeight <= 0 || collapseState.collapseY < profileHeaderHeight - 1
        content(isHeaderInteractive)
            .offset(y: -collapseState.collapseY)
            .highPriorityGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .onChanged { value in
                        onDragChanged(value.translation)
                    }
                    .onEnded { value in
                        onDragEnded(value.predictedEndTranslation, value.translation)
                    }
            )
    }
}

private struct ProfileTabScrollPage<Content: View>: View {
    let tab: String
    @ObservedObject var tabBox: TabScrollBox
    let coordinator: ProfileScrollCoordinator
    let topInsetHeight: CGFloat
    let profileHeaderHeight: CGFloat
    let minContentHeight: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: topInsetHeight)

                content()
                    .frame(minHeight: minContentHeight, alignment: .top)
            }
        }
        .scrollIndicators(.hidden)
        .clipped()
        .scrollPosition($tabBox.position)
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.top, for: .initialOffset)
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top
        } action: { _, offsetY in
            coordinator.handleScrollOffset(
                tab: tab,
                offsetY: offsetY,
                headerHeight: profileHeaderHeight
            )
        }
        .onScrollPhaseChange { _, newPhase in
            if newPhase == .idle {
                coordinator.syncInactiveTabs(
                    excluding: coordinator.activeTab,
                    headerHeight: profileHeaderHeight
                )
            }
        }
    }
}

// MARK: - Sticky Profile Tabs (Next.js Parity)

private enum ProfileIconTab: String, CaseIterable, Identifiable {
    case photos
    case videos
    case loved
    case mentioned

    var id: String { rawValue }

    var label: String {
        switch self {
        case .photos: return "Photos"
        case .videos: return "Videos"
        case .loved: return "Loved"
        case .mentioned: return "Mentions"
        }
    }
}

private struct ProfileStickyTabsHeader: View {
    @Binding var selectedTab: String
    let hasBio: Bool
    let thoughtsCount: Int?

    private let activeBorderColor = Color(red: 7/255, green: 89/255, blue: 133/255)   // dark:border-b-sky-800
    private let activeIconColor = Color(red: 14/255, green: 165/255, blue: 233/255)   // text-sky-500
    private let inactiveIconColor = Color(red: 156/255, green: 163/255, blue: 175/255) // text-gray-400

    var body: some View {
        ProfileTabBarLayout(weights: [2, 1, 1, 1, 1]) {
            // 1. "thoughts" tab (flex-[2_1_0%])
            let isThoughtsSelected = selectedTab == "thoughts"
            Button {
                selectedTab = "thoughts"
            } label: {
                HStack(spacing: 8) { // ml-2
                    Text("thoughts")
                    if let count = thoughtsCount {
                        Text(formatNumber(count))
                    }
                }
                .font(.system(size: 16, weight: isThoughtsSelected ? .medium : .regular))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(isThoughtsSelected ? activeBorderColor : .clear)
                        .frame(height: 2)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isThoughtsSelected ? .isSelected : [])

            // 2–5. Icon tabs (flex-1 each)
            ForEach(ProfileIconTab.allCases) { tab in
                let isSelected = selectedTab == tab.rawValue
                Button {
                    selectedTab = tab.rawValue
                } label: {
                    tabIcon(for: tab)
                        .foregroundStyle(isSelected ? activeIconColor : inactiveIconColor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(isSelected ? activeBorderColor : .clear)
                                .frame(height: 2)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(height: 44)                // fits within max-h-[50px], crisp 44pt tap target
        .padding(.top, 0)  // mt-2 : mt-4
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func tabIcon(for tab: ProfileIconTab) -> some View {
        let stroke = StrokeStyle(lineWidth: 1.8 * (22.0 / 24.0), lineCap: .round, lineJoin: .round)
        Group {
            switch tab {
            case .photos:
                PhotoIconShape().stroke(style: stroke)
            case .videos:
                VideoIconShape().stroke(style: stroke)
            case .loved:
                HeartIconShape().stroke(style: stroke)
            case .mentioned:
                AtIconShape().stroke(style: stroke)
            }
        }
        .frame(width: 22, height: 22)
    }
}

private struct ProfileTabBarLayout: Layout {
    let weights: [CGFloat]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let totalWeight = subviews.indices.reduce(CGFloat(0)) {
            $0 + ($1 < weights.count ? weights[$1] : 1)
        }
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
        let height = subviews.indices.reduce(CGFloat(0)) { maxH, idx in
            let w = idx < weights.count ? weights[idx] : 1
            let childW = totalWeight > 0 ? width * (w / totalWeight) : 0
            let childSize = subviews[idx].sizeThatFits(ProposedViewSize(width: childW, height: proposal.height))
            return max(maxH, childSize.height)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let totalWeight = subviews.indices.reduce(CGFloat(0)) {
            $0 + ($1 < weights.count ? weights[$1] : 1)
        }
        var x = bounds.minX
        for idx in subviews.indices {
            let w = idx < weights.count ? weights[idx] : 1
            let childW = totalWeight > 0 ? bounds.width * (w / totalWeight) : 0
            subviews[idx].place(
                at: CGPoint(x: x, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: childW, height: bounds.height)
            )
            x += childW
        }
    }
}

// MARK: - Feather SVG Icon Shapes (viewBox 0 0 24 24)

private struct PhotoIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRoundedRect(in: CGRect(x: 3, y: 3, width: 18, height: 18), cornerSize: CGSize(width: 2, height: 2))
        p.addEllipse(in: CGRect(x: 7, y: 7, width: 3, height: 3))
        p.move(to: CGPoint(x: 21, y: 15))
        p.addLine(to: CGPoint(x: 16, y: 10))
        p.addLine(to: CGPoint(x: 5, y: 21))
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

private struct VideoIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 23, y: 7))
        p.addLine(to: CGPoint(x: 16, y: 12))
        p.addLine(to: CGPoint(x: 23, y: 17))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: 1, y: 5, width: 15, height: 14), cornerSize: CGSize(width: 2, height: 2))
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

private struct HeartIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 12, y: 21.23))
        p.addLine(to: CGPoint(x: 20.84, y: 12.39))
        p.addArc(
            center: CGPoint(x: 16.95, y: 8.5),
            radius: 5.5,
            startAngle: .degrees(45),
            endAngle: .degrees(-135),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: 12, y: 5.67))
        p.addLine(to: CGPoint(x: 10.94, y: 4.61))
        p.addArc(
            center: CGPoint(x: 7.05, y: 8.5),
            radius: 5.5,
            startAngle: .degrees(-45),
            endAngle: .degrees(-225),
            clockwise: true
        )
        p.closeSubpath()
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

private struct AtIconShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: 8, y: 8, width: 8, height: 8))
        p.move(to: CGPoint(x: 16, y: 8))
        p.addLine(to: CGPoint(x: 16, y: 13))
        p.addArc(
            center: CGPoint(x: 19, y: 13),
            radius: 3,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: 22, y: 12))
        p.addArc(
            center: CGPoint(x: 12, y: 12),
            radius: 10,
            startAngle: .degrees(0),
            endAngle: .degrees(-307.44),
            clockwise: true
        )
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

private struct HorizontalPopGestureBridge: UIViewRepresentable {
    let shouldAllowPop: Bool
    let shouldRequirePopFailure: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let allowPop = shouldAllowPop
        let requireFailure = shouldRequirePopFailure
        Task { @MainActor in
            guard let nav = uiView.enclosingNavigationController() else { return }
            context.coordinator.navController = nav
            nav.interactivePopGestureRecognizer?.isEnabled = allowPop

            if requireFailure,
               !context.coordinator.didAttachFailureRequirement,
               let scrollView = uiView.enclosingScrollView(),
               let popGesture = nav.interactivePopGestureRecognizer {
                scrollView.panGestureRecognizer.require(toFail: popGesture)
                context.coordinator.didAttachFailureRequirement = true
            }
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.navController?.interactivePopGestureRecognizer?.isEnabled = true
    }

    final class Coordinator {
        weak var navController: UINavigationController?
        var didAttachFailureRequirement = false
    }
}

private extension UIView {
    func enclosingScrollView() -> UIScrollView? {
        var current = superview
        while let view = current {
            if let scrollView = view as? UIScrollView {
                return scrollView
            }
            current = view.superview
        }
        return nil
    }

    func enclosingNavigationController() -> UINavigationController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let nav = next as? UINavigationController {
                return nav
            }
            if let vc = next as? UIViewController, let nav = vc.navigationController {
                return nav
            }
            responder = next
        }
        return nil
    }
}
