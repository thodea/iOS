//
//  Interfaces.swift
//  thodea
//
//  Created by Nikolay Pevnev on 1/7/25.
//

import Foundation
import AVKit
import SwiftUI
import FirebaseFirestore

struct Thought: Identifiable {
    let id = UUID() // Optional unique identifier for SwiftUI's List or ForEach
    var createdAt: Date?
    var createdBy: String
    var message: String
    var postId: Int
    var loved: Bool
    var loveCount: Int
    var lovedAt: Date?
    var commentCount: Int
    var seenCount: Int
    var clickCount: Int?
    var mentions: [String]
    var imageURL: String?
    var assetUrl: String
    var assetType: String
    var posterUrl: String
    var newAssetUrl: String
    var newPosterUrl: String
    var urlDescription: String
    var urlTitle: String
    var firstUrl: String?
    var profileDeleted: Bool?
    var assetAspect: CGFloat? = nil
    var pinned: Bool = false
}

struct User: Hashable, Codable {
    var username: String
    var followers: Int?
    var followings: Int?
    var thoughts: Int?
    var chatRequest: Bool?
    var newChat: Bool?
    var bio: String?
    var registeredAt: Date
    var darkMode: Bool
    var following: [String]?
    var profileUrl: String?
    var profileMiniUrl: String?
    var deleted: Bool?
    
    init(
        username: String,
        registeredAt: Date,
        darkMode: Bool,
        followers: Int,
        followings: Int,
        thoughts: Int,
        profileMiniUrl: String?,
        profileUrl: String?,
        bio: String?
    ) {
        self.username = username
        self.registeredAt = registeredAt
        self.darkMode = darkMode
        self.followers = followers
        self.followings = followings   // FIX: map “following” → “followings”
        self.thoughts = thoughts
        self.profileMiniUrl = profileMiniUrl
        self.profileUrl = profileUrl
        self.bio = bio

        // Default optional values
        self.following = nil
        self.chatRequest = false
        self.newChat = false
        self.following = nil
        self.profileUrl = nil
        self.profileMiniUrl = nil
        self.deleted = false
    }
    
    // 1️⃣ Full initializer (for your ChatHelper mock data)
        init(
            username: String,
            followers: Int,
            followings: Int,
            thoughts: Int,
            chatRequest: Bool,
            newChat: Bool,
            bio: String?,
            registeredAt: Date,
            darkMode: Bool,
            following: [String]?,
            profileUrl: String?,
            profileMiniUrl: String?,
            deleted: Bool
        ) {
            self.username = username
            self.followers = followers
            self.followings = followings
            self.thoughts = thoughts
            self.chatRequest = chatRequest
            self.newChat = newChat
            self.bio = bio
            self.registeredAt = registeredAt
            self.darkMode = darkMode
            self.following = following
            self.profileUrl = profileUrl
            self.profileMiniUrl = profileMiniUrl
            self.deleted = deleted
        }
        
}

struct Chat: Identifiable, Codable {
    @DocumentID var id: String?
    
    // Core structure
    let chatUsers: [String]
    let startedAt: Date
    
    // Optional during the "Empty" or "Pending" phase
    var acceptedBy: [String]?
    var allAccepted: Bool?
    var lastMessage: String?
    var lastMessagedAt: Date?
    var lastMessagedBy: String?
    var newMessageFrom: String?
    var startedBy: String?
    var empty: Bool?
    
    // UI Local state
    var imageURL: String?

    // Logic to find the other person
    func otherUser(currentUsername: String) -> String {
        chatUsers.first(where: { $0 != currentUsername }) ?? "~unknown"
    }
}


struct Message: Identifiable, Hashable, Codable {
    @DocumentID var id: String?
    let message: String
    let messagedBy: String
    let messagedAt: Date
    var loved: Bool
    
    let assetType: String?
    let assetUrl: String?
    let posterUrl: String?
    
    var bunnyVideoId: String?
    var videoAspect: Double?
    var assetWidth: Int?
    var assetHeight: Int?
    // Add these optional properties
    var attachedImage: String?
    var attachedVideoURL: URL?
    
    // 3. Define CodingKeys mapping ONLY the actual Firestore database fields
    enum CodingKeys: String, CodingKey {
        case id
        case message
        case messagedBy
        case messagedAt
        case loved
        case assetType
        case assetUrl
        case posterUrl
        case bunnyVideoId
        case videoAspect
        case assetWidth
        case assetHeight
    }
    
    // Conformance for Hashable (needed for ScrollView logic usually)
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: Message, rhs: Message) -> Bool {
        return lhs.id == rhs.id
    }
}

extension Message {
    var resolvedAspect: Double? {
        if let videoAspect { return videoAspect }
        if let w = assetWidth, let h = assetHeight, h > 0 { return Double(w) / Double(h) }
        return nil
    }
}

let mockThought = Thought(
    createdAt: Date(timeIntervalSince1970: 1734296943), // Converted from "December 14, 2024 at 11:49:03 AM UTC-5"
    createdBy: "nik",
    message: "It doesn’t help thodea.com that a billionaire google.com buys a social network. Now billionaires are managing all social networks, each one their own. Regular population will find it hard to relate themselves with the owners of social network, even Facebook is more of Ivy League story than a normal human can imagine how to pass through admissions. Do people use social networks to connect with their friends or it’s just another news channel for a few to be heard? It’s hard to imagine that a regular person is thinking same thing as these billionaires who have enormous power over population.",
    postId: -6,
    loved: true,
    loveCount: 1,
    lovedAt: nil, // No lovedAt provided
    commentCount: 0,
    seenCount: 3,
    clickCount: 0,
    mentions: [], // Empty array
    imageURL: "https://storage.googleapis.com/thodea_assets/user/nik/asset_1732579544022.webp",
    assetUrl: "https://storage.googleapis.com/thodea_assets/thoughts/-6/asset.jpg",
    assetType: "image/webp",
    posterUrl: "", // No posterUrl provided
    newAssetUrl: "https://storage.googleapis.com/thodea_assets/thoughts/-6/asset.webp",
    newPosterUrl: "", // No newPosterUrl provided
    urlDescription: "", // No urlDescription provided
    urlTitle: "", // No urlTitle provided
    firstUrl: nil, // Null maps to nil in Swift
    profileDeleted: nil // No profileDeleted info provided
)


struct GlobalOverlayView: View {
    @Binding var isUploading: Bool
    @Binding var isDeleting: Bool
    var progress: Double = 0.0 // New: Pass progress here
    
    var body: some View {
        if isUploading || isDeleting {
            ZStack {
                Color(red: 17/255, green: 24/255, blue: 39/255)
                    .ignoresSafeArea()
                    .opacity(0.8)

                VStack(spacing: 16) {
                    if isUploading {
                        // Next.js style Text logic
                        Text(progress < 1.0 ? "Uploading: \(Int(progress * 100))%" : "Finalizing...")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.blue) // Matches text-sky-500
                        
                        // Progress Bar Container
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.gray.opacity(0.3))
                                .frame(width: 150, height: 8)
                            
                            Capsule()
                                .fill(Color.blue)
                                .frame(width: 150 * CGFloat(progress), height: 8)
                                .animation(.easeOut(duration: 0.3), value: progress)
                        }
                    } else {
                        // Deleting State
                        HStack(spacing: 12) {
                            ProgressView()
                                .progressViewStyle(.circular)
                            // Use a light color for visibility against the dark background
                                .tint(.white)
                            
                            Text("Deleting").font(.headline).foregroundColor(.white)
                        }
                    }
                }
                .padding()
                .cornerRadius(16)
                .shadow(color: .black.opacity(0.3), radius: 20)
            }
            .transition(.opacity)
        }
    }
}


struct ProfileUserInfo: Identifiable, Codable {
    var id: String { username } // Swift needs an ID for Lists
    let username: String
    var imageURL: String?
    var deleted: Bool?
    var followers: Int?
    var thoughts: Int?
    var followedAt: Date?
}


struct ProfileInfo: Identifiable, Codable {
    var id: String { username } // Swift needs an ID for Lists
    var username: String
    var bio: String?
    var profileUrl: String?
    var profileMiniUrl: String?
    var followers: Int
    var following: Int
    var thoughts: Int // Assuming this exists based on your UI
    var isFollowing: Bool = false
}


// MARK: - DateWithFormattedTimeView
struct DateWithFormattedTimeView: View {
    
    // 1. Input: The initial date. This could be a Swift Date or a Unix timestamp (Double).
    // Assuming the input is a Date object, which is cleaner in Swift.
    // If your backend gives you an object with a 'seconds' property (like Firebase Timestamps),
    // you'll need a small wrapper struct or to convert it to a Date beforehand.
    // For this example, we'll assume it's a standard Swift Date object.
    let date: Date
    
    // 2. State: The displayed time string, updated by the timer.
    @State private var elapsedTimeString: String = ""
    
    // 3. Timer: Used to trigger the update function every second.
    // We use a custom timer publisher.
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    // Initializer to set the initial state when the view is created
    init(date: Date) {
        self.date = date
        // Initialize the state variable immediately upon creation
        _elapsedTimeString = State(initialValue: formatElapsedTime(since: date))
    }
    
    var body: some View {
        Text(elapsedTimeString)
            // Apply styling similar to the original component's className
            .font(.caption) // Smaller font
            .italic()       // Italic text
            .frame(alignment: .trailing) // Adjust alignment if needed
        
        // 4. Timer Handling:
        // When the timer fires, the .onReceive block executes updateTime().
        // This is equivalent to the setInterval logic in React's useEffect.
            .onReceive(timer) { _ in
                updateTime()
            }
            // Use .onAppear to ensure the initial value is calculated correctly,
            // though we already did this in the init. It's good practice.
            .onAppear {
                updateTime()
            }
    }
    
    // MARK: - Helper Functions
    
    /// Updates the `elapsedTimeString` state property with the new formatted time.
    private func updateTime() {
        self.elapsedTimeString = formatElapsedTime(since: self.date)
    }
    
    /// Converts the elapsed time into a human-readable "time ago" string.
    /// - Parameter date: The original date/time of the comment.
    /// - Returns: A string like "5 minutes ago".
    private func formatElapsedTime(since date: Date) -> String {
        // TimeInterval is a Double representing the time in seconds between two Dates.
        let timeInterval = Date().timeIntervalSince(date)
        let seconds = Int(timeInterval)
        
        // The original logic handles cases by checking from largest to smallest unit.
        
        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24
        
        if days > 0 {
            return days == 1 ? "\(days) day ago" : "\(days) days ago"
        } else if hours > 0 {
            return hours == 1 ? "\(hours) hour ago" : "\(hours) hours ago"
        } else if minutes > 0 {
            return minutes == 1 ? "\(minutes) minute ago" : "\(minutes) minutes ago"
        } else {
            return seconds == 1 ? "\(seconds) second ago" : "\(seconds) seconds ago"
        }
    }
}


struct ContinuousProgressView: View {
    @State private var isAnimating = false
    
    var body: some View {
        ZStack {
            // 1. The background ring (Gray-200/Opacity 30 equivalent)
            Circle()
                .stroke(lineWidth: 4)
                .opacity(0.3)
                .foregroundColor(Color(uiColor: .systemGray4))
            
            // 2. The spinning "indicator" (The fill-slate-300 / blue path)
            Circle()
                .trim(from: 0, to: 0.25) // This creates the short "arc"
                .stroke(style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .foregroundColor(.blue.opacity(0.3)) // You can change this to match your tint
                .rotationEffect(Angle(degrees: isAnimating ? 360 : 0))
                .onAppear {
                    withAnimation(Animation.linear(duration: 1).repeatForever(autoreverses: false)) {
                        isAnimating = true
                    }
                }
        }
        .frame(width: 28, height: 28) // Equivalent to w-8 h-8
        .padding(.top, 8) // Equivalent to mt-2
        .padding(.bottom, 8)
    }
}

struct ShimmerView: View {
    @State private var startPoint = UnitPoint(x: -1.5, y: -0.5)
    @State private var endPoint = UnitPoint(x: 0.0, y: 0.5)
    
    // Translucent tones that look gorgeous on dark backgrounds
    private let shimmerColors = [
        Color.white.opacity(0.06),
        Color.white.opacity(0.18),
        Color.white.opacity(0.06)
    ]
    
    var body: some View {
        LinearGradient(
            colors: shimmerColors,
            startPoint: startPoint,
            endPoint: endPoint
        )
        .onAppear {
            withAnimation(
                .linear(duration: 1.3)
                .repeatForever(autoreverses: false)
            ) {
                // Shift the gradient across the boundaries to create the reflection sweep
                startPoint = UnitPoint(x: 1.5, y: 0.5)
                endPoint = UnitPoint(x: 3.0, y: 1.5)
            }
        }
    }
}


// --- 1. NEW: High-Performance Solid Line Activity Spinner ---
struct SolidCircularProgressViewStyle: ProgressViewStyle {
    @State private var isAnimating = false
    
    func makeBody(configuration: Configuration) -> some View {
        Circle()
            .trim(from: 0.0, to: 0.7) // Clean 70% solid arc segment
            .stroke(
                Color.gray.opacity(0.6), // Solid gray hue
                style: StrokeStyle(lineWidth: 3, lineCap: .round)
            )
            .frame(width: 30, height: 30)
            .rotationEffect(Angle(degrees: isAnimating ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
                    isAnimating = true
                }
            }
    }
}


struct ScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = .zero
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
