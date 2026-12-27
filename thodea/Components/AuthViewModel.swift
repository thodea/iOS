//
//  AuthViewModel.swift
//  thodea
//
//  Created by Nikolay Pevnev on 3/5/25.
//

import Foundation
import FirebaseAuth
import GoogleSignIn
import GoogleSignInSwift
import FirebaseCore
import FirebaseFirestore
import FirebaseDatabase // 👈 Add Realtime Database import
import SwiftUI
import OSLog

class AuthViewModel: ObservableObject {
    @Published var userSession: FirebaseAuth.User?
    @Published var currentUser: User?
    @Published var isLoadingUser: Bool = true
    @Published var isProcessing: Bool = false
    @Published var layerOneLoaded: Bool = false
    @AppStorage("user_exists_in_firestore") var userExistsInFirestore: Bool?
    
    // TEST
    @Published var profileImageData: Data? = nil
    @Published var profileMiniImageData: Data? = nil
    @Published var profileImageExtension: String? = nil
    
    @Published var isUploading: Bool = false
    @Published var isDeleting: Bool = false
    
    @Published var isGlobalPreviewOpen: Bool = false
    @Published var globalPreviewImage: URL? = nil
    
    private var userListener: ListenerRegistration?
    private var thoughtCreatedObserver: NSObjectProtocol?
    private let db = Firestore.firestore()
    
    init() {
        checkFirstRun()
        self.userSession = Auth.auth().currentUser
        thoughtCreatedObserver = NotificationCenter.default.addObserver(
            forName: .thoughtCreated,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let shouldIncrement = notification.userInfo?["incrementThoughtsCount"] as? Bool ?? false
            let createdBy = notification.userInfo?["username"] as? String
            Task { @MainActor [weak self] in
                guard let self, shouldIncrement,
                      let createdBy, self.currentUser?.username == createdBy else { return }
                self.currentUser?.thoughts = (self.currentUser?.thoughts ?? 0) + 1
            }
        }
        // Check if userExistsInFirestore has been defined (is not nil)
        if self.userExistsInFirestore != nil {
            // If it's defined (i.e., a value has been set previously)
            self.layerOneLoaded = true
        } else {
            // It's nil (undefined), so layerOneLoaded remains false
            self.layerOneLoaded = false
        }
    
        if self.userSession != nil  && self.userExistsInFirestore == true {
            Task {
                await loadUserSession()
            }
        }
    }
    
    deinit {
        removeUserListener()
        if let thoughtCreatedObserver {
            NotificationCenter.default.removeObserver(thoughtCreatedObserver)
        }
    }
    
    /// Listens for real-time changes to the current user's profile document (like the newChat flag)
    func listenToCurrentUser() {
        guard let username = currentUser?.username, username != "@" else { return }
        
        // Prevent stacking duplicate listeners if this method gets triggered multiple times
        userListener?.remove()
        
        userListener = db.collection("user").document(username)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self = self else { return }
                if let error = error {
                    Logger().error("Error listening to user updates: \(error.localizedDescription)")
                    return
                }
                
                guard let document = snapshot, document.exists, let data = document.data() else { return }
                
                // Keep the UI thread perfectly synced
                DispatchQueue.main.async {
                    if let newChatValue = data["newChat"] as? Bool {
                        self.currentUser?.newChat = newChatValue
                    }
                    if let followingValue = data["following"] as? [String] {
                        self.currentUser?.following = followingValue
                    }
                    if let chatRequestValue = data["chatRequest"] as? Bool {
                        self.currentUser?.chatRequest = chatRequestValue
                    }
                }
            }
    }
    
    /// Clears the newChat flag instantly on the client side and persists it back to Firestore
    func clearNewChatNotification() {
        guard let username = currentUser?.username else { return }
        
        // 1. Optimistic UI update for immediate visual feedback
        self.currentUser?.newChat = false
        
        // 2. Persist mutation safely back to database
        db.collection("user").document(username).updateData(["newChat": false]) { error in
            if let error = error {
                Logger().error("Failed to clear newChat flag in cloud: \(error.localizedDescription)")
            }
        }
    }
    
    func clearChatRequestNotification() {
        guard let username = currentUser?.username else { return }
        
        // 1. Optimistic UI update for immediate visual feedback
        self.currentUser?.chatRequest = false
        
        // 2. Persist mutation safely back to database
        db.collection("user").document(username).updateData(["chatRequest": false]) { error in
            if let error = error {
                Logger().error("Failed to clear chatRequest flag in cloud: \(error.localizedDescription)")
            }
        }
    }
    
    /// Explicitly detaches the real-time stream (Call this when executing your signOut logic)
    func removeUserListener() {
        userListener?.remove()
        userListener = nil
    }


    func primeCache(with data: Data, for urlString: String) {
        guard let url = URL(string: urlString) else { return }
        let request = URLRequest(url: url)
        let response = URLResponse(url: url, mimeType: "image/jpeg", expectedContentLength: data.count, textEncodingName: nil)
        let cachedResponse = CachedURLResponse(response: response, data: data)
        URLCache.shared.storeCachedResponse(cachedResponse, for: request)
    }
    
    func singIn(withEmail email: String, link: String) async throws {
        if Auth.auth().isSignIn(withEmailLink: link) {
            Auth.auth().signIn(withEmail: email, link: link) { authResult, error in
                    if let error = error {
                        print("Error signing in: \(error.localizedDescription)")
                        return
                    }
                    
                    self.userSession = authResult?.user
                }
        }
    }
    
    func checkFirstRun() {
        let hasRunBefore = UserDefaults.standard.bool(forKey: "hasRunBefore")
        if !hasRunBefore {
            // This is a fresh install or first run after deletion
            signOut()
            UserDefaults.standard.set(true, forKey: "hasRunBefore")
        }
    }
    
    // MARK: - Google Sign-In
    @MainActor
    func signInWithGoogle() async {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            print("❌ Missing Firebase client ID")
            return
        }
        
        self.isProcessing = true
        
        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config
        
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootViewController = windowScene.windows.first?.rootViewController else {
            print("❌ Unable to find root view controller")
            return
        }
        
        do {
            // Present Google Sign-In flow
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: rootViewController)
            
            // Rest of your code remains the same...
            guard let idToken = result.user.idToken?.tokenString else {
                print("❌ Missing ID token")
                return
            }
            
            let accessToken = result.user.accessToken.tokenString
            
            // Firebase credential from Google tokens
            let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: accessToken)
            
            // Sign in to Firebase with Google credential
            let authResult = try await Auth.auth().signIn(with: credential)
            let user = authResult.user
            self.userSession = user
            
            // 🔥 Centralized user loading
            await loadUserSession()
    
            //print("✅ Google Sign-In successful for \(user.email ?? "unknown user")")
            
            // Equivalent of your Next.js loginData
            /*let loginData: [String: Any] = [
                "uidData": user.uid,
                "emailData": user.email ?? "",
                "createdAtDate": Date()
            ]*/
            
            //print("📦 Login Data:", loginData)
            
        } catch {
            print("❌ Google Sign-In failed:", error.localizedDescription)
        }
        self.isProcessing = false
    }
    
    // MARK: - Microsoft Sign-In
    @MainActor
    func signInWithMicrosoft() async {
        let provider = OAuthProvider(providerID: "microsoft.com")
        self.isProcessing = true
        provider.customParameters = ["prompt": "select_account"]
        // Optional: Add custom parameters or scopes if needed (e.g., for Azure AD tenant)
        // provider.customParameters = ["tenant": "TENANT_ID"] // Use for specific Azure AD tenants
        // provider.scopes = ["mail.read", "calendars.read"] // Request additional scopes

        do {
            // Present the Microsoft Sign-In flow
            let authResult = try await Auth.auth().signIn(with: provider, uiDelegate: getRootViewController() as? AuthUIDelegate)
            print(authResult)
            let user = authResult.user
            self.userSession = user

            // 🔥 Centralized user loading
            await loadUserSession()
            
            print("✅ Microsoft Sign-In successful for \(user.email ?? "unknown user")")
            
        } catch {
            print("❌ Microsoft Sign-In failed:", error.localizedDescription)
        }
        self.isProcessing = false
    }
    
    // MARK: - Yahoo Sign-In 🚀
        @MainActor
        func signInWithYahoo() async {
            // Use the generic OAuthProvider with the Yahoo provider ID
            let provider = OAuthProvider(providerID: "yahoo.com")
            provider.customParameters = ["prompt": "login"]
            self.isProcessing = true

            // Optional: Add scopes to request specific user data from Yahoo.
            // The 'profile' and 'email' scopes are often implicitly included but
            // can be explicitly added if required for specific data or confirmation.
            // provider.scopes = ["profile", "email"]

            do {
                // Present the Yahoo Sign-In flow using the root view controller
                let authResult = try await Auth.auth().signIn(with: provider, uiDelegate: getRootViewController() as? AuthUIDelegate)
                print(authResult)
                let user = authResult.user
                self.userSession = user

                // 🔥 Centralized user loading
                await loadUserSession()
        
                print("✅ Yahoo Sign-In successful for \(user.email ?? "unknown user")")
                
            } catch {
                print("❌ Yahoo Sign-In failed:", error.localizedDescription)
            }
            self.isProcessing = false
        }

    // Helper function to find the root view controller (similar to your Google sign-in)
    private func getRootViewController() -> UIViewController {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootViewController = windowScene.windows.first?.rootViewController else {
            fatalError("❌ Unable to find root view controller")
        }
        return rootViewController
    }
    
    @MainActor
    func loadUserSession() async {
        guard let user = Auth.auth().currentUser else {
            self.userExistsInFirestore = false
            self.isLoadingUser = false
            return
        }

        self.userSession = user

        if let email = user.email {
            let (userInfo, username) = await fetchUserDataByEmail(email)
            if let userInfo = userInfo {
                let userStats = await fetchUserStats(username: username ?? "")
                let registeredAt = userInfo["registeredAt"] as? Timestamp
                let date = registeredAt?.dateValue() ?? Date()
                let bio = userInfo["bio"] as? String
                let profileMiniUrl = userInfo["profileMiniUrl"] as? String
                let profileUrl = userInfo["profileUrl"] as? String

                // Data from Realtime DB (with defaults)
                let followers = userStats?["followers"] as? Int ?? 0
                let followings = userStats?["following"] as? Int ?? 0
                let thoughts = userStats?["thoughts"] as? Int ?? 0
            
                self.currentUser = User(
                    username: username ?? "",
                    registeredAt: date,
                    darkMode: true,
                    followers: followers,
                    followings: followings,
                    thoughts: thoughts,
                    profileMiniUrl: profileMiniUrl,
                    profileUrl: profileUrl,
                    bio: bio
                )
                
                if let profileUrlString = profileUrl,
                   let url = URL(string: profileUrlString) {

                    Task {
                        do {
                            let (data, _) = try await URLSession.shared.data(from: url)
                            await MainActor.run {
                                self.profileImageData = data
                            }
                        } catch {
                            print("❌ Failed to download profile image: \(error)")
                        }
                    }
                }
                
                if let profileMiniUrlString = profileMiniUrl,
                   let url = URL(string: profileMiniUrlString) {

                    Task {
                        do {
                            let (data, _) = try await URLSession.shared.data(from: url)
                            await MainActor.run {
                                self.profileMiniImageData = data
                            }
                        } catch {
                            print("❌ Failed to download profile image: \(error)")
                        }
                    }
                }
                
                self.userExistsInFirestore = true
                self.isLoadingUser = false
            } else {
                // User does not exist in Firestore — navigate to Setup
                self.userExistsInFirestore = false
                self.currentUser = nil
            }
            self.layerOneLoaded = true
        }

        self.isLoadingUser = false
    }
    
    
    // Fetches the user's stats (followers, etc.) from Realtime Database
    func fetchUserStats(username: String) async -> [String: Any]? {
        let db = Database.database().reference()
        let realtimeRef = db.child("user").child(username)
        
        do {
            // Use the modern async/await API to get the data
            let snapshot = try await realtimeRef.getData()
            return snapshot.value as? [String: Any]
        } catch {
            print("❌ Error fetching RTDB user stats: \(error.localizedDescription)")
            return nil
        }
    }
    
    func fetchUserDataByEmail(_ email: String) async -> (userInfo: [String: Any]?, username: String?) {
            let db = Firestore.firestore()
            let userRef = db.collection("user")
            let query = userRef.whereField("email", isEqualTo: email)

            do {
                let snapshot = try await query.getDocuments()
                if let document = snapshot.documents.first {
                    let data = document.data()
                    let username = document.documentID
                    return (data, username)
                } else {
                    return (nil, nil)
                }
            } catch {
                print("❌ Error fetching user data: \(error.localizedDescription)")
                return (nil, nil)
            }
        }

    func signOut() {
        do {
            // NEED to make nil all items as they are cached... like all of user variables
            removeUserListener()
            try Auth.auth().signOut()
            let resetState = {
                self.userSession = nil
                self.profileImageData = nil
                self.profileImageExtension = nil
                self.profileMiniImageData = nil
                self.currentUser = nil
                self.userExistsInFirestore = nil
                self.layerOneLoaded = false
                print("✅ Signed out successfully")
            }
            if Thread.isMainThread {
                resetState()
            } else {
                DispatchQueue.main.async(execute: resetState)
            }
        } catch {
            print("❌ Error signing out:", error.localizedDescription)
        }
    }
    
    @MainActor // 👈 1. Ensures all state updates are 100% thread-safe
    func deleteAccount() async {
        
        // 2. Get the current user AND username *before* deleting
        guard let _ = Auth.auth().currentUser, // Check if user session exists (Auth deletion is removed)
              let username = self.currentUser?.username, !username.isEmpty else {
            print("❌ Cannot delete: User or username is not loaded.")
            return
        }
        
        // 3. Set up references to all the data you created
        let fdb = Firestore.firestore()
        let db = Database.database().reference()
        
        let firestoreRef = fdb.collection("user").document(username)
        let realtimeRef = db.child("user").child(username)

        do {
            // 4. Use a TaskGroup to delete everything in parallel
            try await withThrowingTaskGroup(of: Void.self) { group in
                
                // Task 2: Delete from Firestore
                group.addTask {
                    try await firestoreRef.delete()
                }
                
                // Task 3: Delete from Realtime Database
                group.addTask {
                    try await realtimeRef.removeValue()
                }
                
                // Wait for all 3 tasks to complete
                try await group.waitForAll()
            }
            
            // 5. Success: Clear all local user state
            print("✅ Account and all associated data deleted successfully.")
            signOut()

        } catch {
            print("❌ Error deleting account or data: \(error.localizedDescription)")
            // Note: If this error is "requiresRecentLogin",
            // you will need to prompt the user to re-authenticate.
        }
    }
    
    func removeProfileImage(skipLocalCleanup: Bool = false) async throws {
        guard let user = Auth.auth().currentUser, let username = currentUser?.username else { return }
        // 🛡️ Get the Firebase ID Token (refreshes if expired)
        let token = try await user.getIDToken()
        
        // 1. Update this to your actual Railway/Next.js URL
        guard let url = URL(string: "https://www.thodea.com/api/deleteImageBunny") else {
            print("🚫 Invalid URL")
            return
        }

        // 2. Match the payload to your Next.js API: { "query": { "username": "..." } }
        let payload: [String: Any] = [
            "query": [
                "username": username,
                "email": user.email
                // "message": nil // Only include if deleting specific message media
            ]
        ]

        let bodyData = try JSONSerialization.data(withJSONObject: payload)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = bodyData
    
        // Firestore reference
        let db = Firestore.firestore()
        let userRef = db.collection("user").document(username)

        do {
            // Run GCS deletion + Firestore field removals concurrently
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    
                    if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
                        // Log the error body from Next.js if available
                        let errorLog = String(data: data, encoding: .utf8) ?? "Unknown Error"
                        print("⚠️ Bunny API Error: \(errorLog)")
                        throw URLError(.badServerResponse)
                    }
                }
                group.addTask {
                    try await userRef.updateData([
                        "profileUrl": FieldValue.delete(),
                        "profileMiniUrl": FieldValue.delete()
                    ])
                }
                try await group.waitForAll()
            }

            // 🧹 Local state cleanup
            await MainActor.run {
                if !skipLocalCleanup {
                    self.profileImageData = nil
                }
                self.profileImageExtension = nil
            }

        } catch {
            print("🚫 Error removing profile image: \(error)")
            throw error
        }
    }

    @MainActor
    func fetchUser() async {
        self.isLoadingUser = true
        await loadUserSession()
        self.userExistsInFirestore = true
    }
    
    func sendEmail(to email: String) async {
        let actionCodeSettings = ActionCodeSettings()
        actionCodeSettings.url = URL(string: "https://www.thodea.com") // Your domain
        actionCodeSettings.handleCodeInApp = true
        actionCodeSettings.setIOSBundleID(Bundle.main.bundleIdentifier!)

        do {
            // CORRECT: Call the async/throws version
            try await Auth.auth().sendSignInLink(toEmail: email, actionCodeSettings: actionCodeSettings)
            
            // Success code goes here, after a successful 'try await'
            // The error closure is removed.
           /* UserDefaults.standard.set(email, forKey: "Email")
            print("Check your email for the sign-in link.")*/
            
        } catch { // The 'catch' block is now reachable because 'sendSignInLink' throws an error
            print("Error sending sign-in link: \(error.localizedDescription)")
        }
    }
    
}


