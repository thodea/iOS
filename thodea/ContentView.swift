import SwiftUI
import Kingfisher

struct ContentView: View {
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var bunnyService = BunnyUploadService() // ✅ ADD THIS LINE HERE
    @State private var selectedNavItem: String = "login"
    
    var body: some View {
        NavigationStack {
            VStack {
                // Show appropriate view based on auth state
                if authViewModel.userSession != nil {
                    
                    if authViewModel.layerOneLoaded == false  {
                        LoginView(isSigningIn: true) // show with loaderview instead
                    } else {
                        if authViewModel.userExistsInFirestore == false {
                            // ISSUE: when user exists in Firestore, this flushes before Feed
                            SetupView()
                        } else {
                            if authViewModel.isLoadingUser {
                                Loader()
                            } else {
                                ZStack(alignment: .top) {
                                    FeedView()
                                        .opacity(selectedNavItem == "feed" || selectedNavItem == "login" ? 1 : 0)
                                        .allowsHitTesting(selectedNavItem == "feed" || selectedNavItem == "login")
                                    
                                    PostView(selectedNavItem: $selectedNavItem)
                                        .opacity(selectedNavItem == "post" ? 1 : 0)
                                        .allowsHitTesting(selectedNavItem == "post")
                                    
                                    SearchView()
                                        .opacity(selectedNavItem == "search" ? 1 : 0)
                                        .allowsHitTesting(selectedNavItem == "search")
                                    
                                    ProfileView()
                                        .opacity(selectedNavItem == "profile" ? 1 : 0)
                                        .allowsHitTesting(selectedNavItem == "profile")
                                }
                            }
                        }
                    }
                   
                    
                } else {
                    if authViewModel.isProcessing == false  {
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
                if (oldValue == "profile" && newValue != "profile") ||
                   (newValue == "profile" && oldValue != "profile") {
                    NotificationCenter.default.post(name: Notification.Name("resetProfileScroll"), object: nil)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("SwitchToSearchTab"))) { _ in
                    selectedNavItem = "search"
                }
        }
        .overlay {
            // This assumes you have 'isUploading' and 'isDeleting' properties
            // on your AuthViewModel. If not, adjust the binding.
            GlobalOverlayView(
                isUploading: $authViewModel.isUploading,
                isDeleting: $authViewModel.isDeleting,
                progress: bunnyService.progress
            )
        }
        .fullScreenCover(isPresented: $authViewModel.isGlobalPreviewOpen) {
            ZStack {
                // 1. Full-screen background (same black background)
                Color.black.opacity(0.95)
                    .ignoresSafeArea()
                
                // 2. The centered image using Kingfisher
                if let imageURL = authViewModel.globalPreviewImage {
                    KFImage(imageURL)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // Fallback identical to your profile logic
                    Text("No image to preview")
                        .foregroundColor(.white)
                        .onAppear {
                            authViewModel.isGlobalPreviewOpen = false
                        }
                }
                
                // 3. Top-right close button (matched to your specific design)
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
            // 4. Tap gesture on the whole view to close it
            .onTapGesture {
                authViewModel.isGlobalPreviewOpen = false
                authViewModel.globalPreviewImage = nil
            }
        }
        .environmentObject(authViewModel)
        .environmentObject(bunnyService) // <--- Add this here
    }
}

#Preview {
    ContentView()
}
