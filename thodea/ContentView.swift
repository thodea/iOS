import SwiftUI
import Kingfisher

struct ContentView: View {
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var bunnyService = BunnyUploadService()
    @State private var selectedNavItem: String = "login"

    var body: some View {
        Group {
            NavigationStack {
                VStack {
                    // Show appropriate view based on auth state
                    if authViewModel.userSession != nil {

                        if authViewModel.layerOneLoaded == false {
                            LoginView(isSigningIn: true)
                        } else {
                            if authViewModel.userExistsInFirestore == false {
                                SetupView()
                            } else {
                                if authViewModel.isLoadingUser {
                                    Loader()
                                } else {
                                    ZStack(alignment: .top) {
                                        FeedView()
                                            .opacity(selectedNavItem == "feed" || selectedNavItem == "login" ? 1 : 0)
                                            .allowsHitTesting(selectedNavItem == "feed" || selectedNavItem == "login")
                                            .environment(\.isTabVisible, selectedNavItem == "feed" || selectedNavItem == "login")

                                        PostView(selectedNavItem: $selectedNavItem)
                                            .opacity(selectedNavItem == "post" ? 1 : 0)
                                            .allowsHitTesting(selectedNavItem == "post")
                                            .environment(\.isTabVisible, selectedNavItem == "post")

                                        SearchView()
                                            .opacity(selectedNavItem == "search" ? 1 : 0)
                                            .allowsHitTesting(selectedNavItem == "search")
                                            .environment(\.isTabVisible, selectedNavItem == "search")

                                        ProfileView()
                                            .opacity(selectedNavItem == "profile" ? 1 : 0)
                                            .allowsHitTesting(selectedNavItem == "profile")
                                            .environment(\.isTabVisible, selectedNavItem == "profile")
                                    }
                                }
                            }
                        }

                    } else {
                        if authViewModel.isProcessing == false {
                            LoginView(isSigningIn: false)
                        } else {
                            LoginView(isSigningIn: true)
                        }
                    }

                    Spacer()

                    // Show footer only when logged in
                    if authViewModel.currentUser != nil {
                        Footer(selectedNavItem: $selectedNavItem)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 17/255, green: 24/255, blue: 39/255))
                .ignoresSafeArea(.all, edges: .bottom)
                .foregroundColor(.white)
            }
            .id(authViewModel.userSession != nil)
        }
        .onAppear {
            // Automatically show feed when user is logged in
            if authViewModel.userSession != nil && selectedNavItem == "login" {
                selectedNavItem = "feed"
            }
        }
        .onChange(of: authViewModel.userSession) { _, newUserSession in
            // Update navigation when auth state changes
            if newUserSession != nil {
                if selectedNavItem == "login" {
                    selectedNavItem = "feed"
                }
            } else {
                selectedNavItem = "login"
            }
        }
        .onChange(of: selectedNavItem) { oldValue, newValue in
            if oldValue != newValue && newValue != "post" {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            if newValue == "profile" {
                NotificationCenter.default.post(name: .recheckProcessingVideos, object: nil)
            }
            if (oldValue == "profile" && newValue != "profile") ||
               (newValue == "profile" && oldValue != "profile") {
                NotificationCenter.default.post(name: Notification.Name("resetProfileScroll"), object: nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SwitchToSearchTab"))) { _ in
            selectedNavItem = "search"
        }
        .overlay {
            GlobalOverlayView(
                isUploading: $authViewModel.isUploading,
                isDeleting: $authViewModel.isDeleting,
                progress: bunnyService.progress
            )
        }
        .fullScreenCover(isPresented: $authViewModel.isGlobalPreviewOpen) {
            ZStack {
                Color.black.opacity(0.95)
                    .ignoresSafeArea()

                if let imageURL = authViewModel.globalPreviewImage {
                    KFImage(imageURL)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("No image to preview")
                        .foregroundColor(.white)
                        .onAppear {
                            authViewModel.isGlobalPreviewOpen = false
                        }
                }

                VStack {
                    HStack {
                        Spacer()
                        Button {
                            authViewModel.isGlobalPreviewOpen = false
                            authViewModel.globalPreviewImage = nil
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
            .onTapGesture {
                authViewModel.isGlobalPreviewOpen = false
                authViewModel.globalPreviewImage = nil
            }
        }
        .environmentObject(authViewModel)
        .environmentObject(bunnyService)
    }
}

#Preview {
    ContentView()
}
