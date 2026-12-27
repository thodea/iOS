//
//  ThoughtView.swift
//  thodea
//
//  Created by Nikolay Pevnev on 1/7/25.
//

import SwiftUI
import SafariServices
import FirebaseDatabase
import Kingfisher

struct ThoughtView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let mentionRegex = try? NSRegularExpression(pattern: "(?:^|\\s)@([a-zA-Z0-9]+)")

    
    let thought: Thought
    var showMoreMenu: Bool = false
    var onTogglePin: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    @State private var isHeartTapped = false
    @State private var heartScale: CGFloat = 1.0
    @State private var heartColor: Color = Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255)
    @State private var showSafariView = false
    @State private var urlToOpen: URL?
    @State private var localClickCount: Int
    @State private var localLoveCount: Int
    @State private var previewImageURL: URL? = nil
    @State private var isLinkCopied = false
    @State private var copyFeedbackID = UUID()
    @State private var showDeleteConfirmation = false
    @State private var selectedMentionUsername: String? = nil

    init(
        thought: Thought,
        showMoreMenu: Bool = false,
        onTogglePin: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil
    ) {
        self.thought = thought
        self.showMoreMenu = showMoreMenu
        self.onTogglePin = onTogglePin
        self.onDelete = onDelete
        _isHeartTapped = State(initialValue: thought.loved)
        _localClickCount = State(initialValue: thought.clickCount ?? 0)
        _localLoveCount = State(initialValue: thought.loveCount)
    }
    
    func findURLs(in text: String) -> [String] {
       let matches = Self.linkDetector?.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)) ?? []
       
       return matches.compactMap { match in
           return (text as NSString).substring(with: match.range)
       }
    }
    
    // Function to highlight URLs and verified @mentions in text
    func highlightText(_ text: String) -> AttributedString {
        var attributedString = AttributedString(text)
        let urls = findURLs(in: text)
        for url in urls {
            if let range = attributedString.range(of: url) {
                attributedString[range].foregroundColor = .blue
                if let parsedURL = URL(string: url) {
                    attributedString[range].link = parsedURL
                }
            }
        }

        if !thought.mentions.isEmpty, let regex = Self.mentionRegex {
            let mentionSet = Set(thought.mentions.map { $0.lowercased() })
            let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)

            for match in regex.matches(in: text, options: [], range: fullRange) {
                let nameRange = match.range(at: 1)
                guard nameRange.location != NSNotFound,
                      let swiftNameRange = Range(nameRange, in: text) else { continue }

                let username = String(text[swiftNameRange])
                guard mentionSet.contains(username.lowercased()) else { continue }

                // Include the '@' character immediately before the username
                let atRange = NSRange(location: nameRange.location - 1, length: nameRange.length + 1)
                guard let swiftAtRange = Range(atRange, in: text),
                      let attrStart = AttributedString.Index(swiftAtRange.lowerBound, within: attributedString),
                      let attrEnd = AttributedString.Index(swiftAtRange.upperBound, within: attributedString) else { continue }

                let attrRange = attrStart..<attrEnd
                attributedString[attrRange].foregroundColor = .blue
                if let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                   let profileURL = URL(string: "thodea://profile/\(encoded)") {
                    attributedString[attrRange].link = profileURL
                }
            }
        }

        return attributedString
    }
    
    private func formatRelativeTime(from createdAt: Date, at now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(createdAt)))
        if seconds < 60 {
            return seconds == 1 ? "1 second ago" : "\(seconds) seconds ago"
        } else if seconds < 3600 {
            let minutes = seconds / 60
            return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago"
        } else if seconds < 86400 {
            let hours = seconds / 3600
            return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
        } else {
            let days = seconds / 86400
            return days == 1 ? "1 day ago" : "\(days) days ago"
        }
    }
    
    private var imageRatio: CGFloat {
        let raw = CGFloat(thought.assetAspect ?? 0)   // adapt if optional / see note below
        guard raw > 0 else { return 4.0 / 5.0 }  // fallback if no aspect stored
        return min(max(raw, 9.0 / 16.0), 1.91)
    }
    
    var body: some View {
        //let _ = print("DEBUG message:", thought.message)

        //Color.green.edgesIgnoringSafeArea(.all)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let imageURL = thought.imageURL {
                    ImageView(imageURL: imageURL, size: 24)
                }
                Text(thought.profileDeleted == true ? "Deleted User" : thought.createdBy)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .offset(y: -0.5)

                HStack(spacing: 16) {
                    Menu {
                        Button {
                            copyShareURL()
                        } label: {
                            Label("Copy link", systemImage: "doc.on.doc")
                        }

                        if let shareURL {
                            ShareLink(
                                item: shareURL,
                                subject: Text(thought.createdBy),
                                message: shareText.isEmpty ? nil : Text(shareText)
                            ) {
                                Label("Share via…", systemImage: "square.and.arrow.up")
                            }
                        }
                    } label: {
                        Image(systemName: isLinkCopied ? "checkmark" : "square.and.arrow.up")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(isLinkCopied ? .green : Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255))
                            .frame(width: 24, height: 24, alignment: .trailing)
                            .offset(x: 2, y: isLinkCopied ? -1 : -1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isLinkCopied ? "Link copied" : "Share thought")

                    if showMoreMenu {
                        Menu {
                            if let onTogglePin {
                                Button {
                                    onTogglePin()
                                } label: {
                                    Label(
                                        thought.pinned ? "Unpin" : "Pin",
                                        systemImage: thought.pinned ? "pin.slash" : "pin"
                                    )
                                }
                            }

                            Button(role: .destructive) {
                                showDeleteConfirmation = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        } label: {
                            HStack(spacing: 2) {
                                ForEach(0..<3, id: \.self) { _ in
                                    Circle()
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .foregroundColor(Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255))
                            .frame(width: 24, height: 24, alignment: .trailing)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("More options")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.top, 4)
            //.border(.red, width: 2)
            
            let message = thought.message.trimmingCharacters(in: .whitespacesAndNewlines)
            if !message.isEmpty {
                Text(highlightText(message))
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                    .lineLimit(5) // Limit to 2 lines
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.openURL, OpenURLAction { url in
                        if url.scheme == "thodea", url.host == "profile" {
                            let targetUser = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            if !targetUser.isEmpty {
                                selectedMentionUsername = targetUser
                            }
                            return .handled
                        }

                        handleLinkClick()
                        self.urlToOpen = url
                        self.showSafariView = true
                        return .handled
                    })
                    .navigationDestination(item: $selectedMentionUsername) { mentionedUser in
                        ProfileUserView(username: mentionedUser)
                    }
                    .sheet(isPresented: $showSafariView) {
                        VStack(spacing: 0) {
                            ZStack {
                                if self.urlToOpen != nil {
                                    FullScreenModalView(url: urlToOpen!)  // Use safely unwrapped url
                                } /*else {
                                   Text("Invalid URL").onAppear(){
                                   print("Invalid URL: \(String(describing: urlToOpen!))")
                                   
                                   }
                                   }*/
                            }
                        }
                        
                    }
            }
            
            if thought.firstUrl != nil, (!thought.urlTitle.isEmpty || !thought.urlDescription.isEmpty) {
                HStack(alignment: .top, spacing: 4) {
                    Rectangle()
                        .fill(Color(red: 30/255, green: 58/255, blue: 138/255))
                        .frame(width: 2)

                    VStack(alignment: .leading, spacing: 1) {
                        if !thought.urlTitle.isEmpty {
                            Text(thought.urlTitle)
                                .font(.footnote)
                                .fontWeight(.semibold)
                                .foregroundColor(.gray)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if !thought.urlDescription.isEmpty {
                            Text(thought.urlDescription)
                                .font(.caption)
                                .foregroundColor(.gray)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.top, 2)
                .contentShape(Rectangle())
                .onTapGesture {
                    if let urlString = thought.firstUrl, let url = URL(string: urlString) {
                        handleLinkClick()
                        self.urlToOpen = url
                        self.showSafariView = true
                    }
                }
                //.border(.green, width: 2)
            }
            
            
            if !thought.assetUrl.isEmpty, let assetURL = URL(string: thought.assetUrl) {
                if thought.assetType.contains("video") {
                    // Reuses the exact video component from ContentMessageView
                    FeedVideoView(
                       url: assetURL,
                       posterUrl: thought.posterUrl.isEmpty ? nil : URL(string: thought.posterUrl),
                       aspect: thought.assetAspect
                   )
                   .padding(.horizontal, 8)
                   .padding(.top, 4)
                    //.frame(maxWidth: .infinity, alignment: .center) // Centers the 300x350 video nicely in a feed
                    //.padding(.horizontal, 8)
                    //.padding(.top, 4)
                    
                } else if thought.assetType.contains("image") {
                    
                    // Reuses Kingfisher for aggressive memory/disk caching
                    KFImage(assetURL)
                        .placeholder {
                            ShimmerView()
                                .frame(maxWidth: .infinity) // 🪄 1. Stretches to fill the entire width
                                .aspectRatio(1.0, contentMode: .fill) 
                        }
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: UIScreen.main.bounds.width * (16.0 / 9.0)) // 🪄 NEW: Caps height exactly to the 9:16 video max
                        .clipped()
                        .cornerRadius(10)
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal, 8)
                        .padding(.top, 4)
                        .onTapGesture {
                            authViewModel.globalPreviewImage = assetURL
                            authViewModel.isGlobalPreviewOpen = true
                        }
                }
            }
                //.border(.red, width: 2)
                       
                /*.fullScreenCover(isPresented: $showSafariView) {
                    if urlToOpen != nil {
                        WebView(url: urlToOpen!).edgesIgnoringSafeArea(.all)
                    }
                }*/
            
           
            
            HStack(spacing: 0){
                HStack(spacing: 0) {
                    Image(systemName: isHeartTapped ? "heart.fill" : "heart")
                        .font(.system(size: 20))
                        .foregroundColor(isHeartTapped ? .red : Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255)) // Set color based on tapped state
                        .scaleEffect(heartScale) // Apply scaling effect
                        .onTapGesture {
                            handleHeartTap()
                        }
                    Text(formatNumber(localLoveCount))
                        .font(.system(size: 16))
                        .fontWeight(.semibold)
                        .padding(.leading, 4)
                }
                HStack(spacing: 0) {
                    Image(systemName: "text.bubble.rtl")
                         // You can set the color to red to represent a like
                        .font(.system(size: 20))
                    Text("\(formatNumber(thought.commentCount))")
                        .font(.system(size: 16))
                        .fontWeight(.semibold)
                        .padding(.leading, 4)
                }.padding(.leading, 12)
                
            }
            .foregroundColor(Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.top, 4)

            HStack(spacing: 0){
                
                HStack(spacing: 0) {
                    Text("\(formatNumber(thought.seenCount))")
                        .font(.system(size: 14))
                    
                    Image(systemName: "eye") // Use "eye.fill" for a filled eye icon
                            .foregroundColor(.gray)
                            .opacity(0.75)
                            .font(.system(size: 13)) // Adjust the size as
                            .padding(.leading, 4)
                }
                
                if thought.firstUrl != nil {
                    HStack(spacing: 0) {
                        //Text("\(formatNumber(thought.clickCount ?? 0))")
                        Text("\(formatNumber(localClickCount))")
                            .font(.system(size: 14))
                        
                        Image(systemName: "link") // Apple's native chain link icon
                            .foregroundColor(.gray)
                            .opacity(0.75)
                            .font(.system(size: 11, weight: .semibold)) 
                            .padding(.leading, 4)
                    }
                    .padding(.leading, 12) // Gives it nice breathing room from the eye icon
                }
            
                Spacer()

                HStack(spacing: 4) {
                    if thought.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.gray)
                    }
                    if let createdAt = thought.createdAt {
                        TimelineView(RelativeTimeSchedule(createdAt: createdAt)) { context in
                            Text(formatRelativeTime(from: createdAt, at: context.date))
                                .italic()
                        }
                    }
                }
            }
            .font(.system(size: 14))
            .foregroundColor(.gray)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
           
        }
        .alert("Delete Thought?", isPresented: $showDeleteConfirmation) {
                Button("Delete", role: .destructive) {
                    onDelete?()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This action cannot be undone.")
            }
        .onChange(of: urlToOpen) { _, newURL in
            if newURL != nil {
                //print("New URL: \(newURL.absoluteString)")
            } else {
                //print("URL was reset.")
            }
        }
        .background(Color(red: 17/255, green: 24/255, blue: 39/255))
        .cornerRadius(5)
        .shadow(color: .black, radius: 2, x: 1, y: 2)
        .overlay(
            RoundedRectangle(cornerRadius: 5) // Apply rounded corners
                .stroke(Color(red: 31/255, green: 41/255, blue: 55/255), lineWidth: 1) // Border with blue color
        )
        .foregroundColor(.white) // Apply white color to all Text views
        .padding(.horizontal, 0)
        .padding(.vertical, 6) // Outer padding for the entire VStack
        .onReceive(NotificationCenter.default.publisher(for: .thoughtUpdated)) { notification in
            guard let userInfo = notification.userInfo,
                  let incomingPostId = userInfo["postId"],
                  let updateType = userInfo["type"] as? String else { return }
            
            // Safely compare IDs (converting both to String ensures no Int vs String mismatch)
            if String(describing: incomingPostId) == String(describing: thought.postId) {
                
                if updateType == "love" {
                    if let newLoved = userInfo["isHeartTapped"] as? Bool,
                       let newCount = userInfo["loveCount"] as? Int {
                        // Prevent infinite loop triggers by checking if it actually differs
                        if self.isHeartTapped != newLoved {
                            self.isHeartTapped = newLoved
                            self.localLoveCount = newCount
                        }
                    }
                } else if updateType == "click" {
                    if let newClickCount = userInfo["clickCount"] as? Int {
                        self.localClickCount = newClickCount
                    }
                }
            }
        }
    }
    
    private func handleLinkClick() {
        // 1. Optimistic UI update (Instant feedback)
        localClickCount += 1
        
        // BROADCAST the update
        NotificationCenter.default.post(
            name: .thoughtUpdated,
            object: nil,
            userInfo: [
                "postId": thought.postId,
                "type": "click",
                "clickCount": localClickCount
            ]
        )
        
        // 2. Database Update (Background fire-and-forget)
        // NOTE: Replace `thought.postId` with whatever your ID property is named.
        let ref = Database.database().reference().child("thoughts/\(thought.postId)/clicked")
        
        ref.runTransactionBlock({ (currentData: MutableData) -> TransactionResult in
            let currentCount = currentData.value as? Int ?? 0
            currentData.value = currentCount + 1
            return TransactionResult.success(withValue: currentData)
        }) { error, _, _ in
            if let error = error {
                print("Failed to update click count: \(error.localizedDescription)")
            }
        }
    }
    
    private func handleHeartTap() {
        let previouslyLoved = isHeartTapped
        if (!isHeartTapped) {
            // 1. Make it slightly larger so the fast pop is visible
            heartScale = 1.15
            
            // 2. Drop the delay to 0.05 (just enough to register the frame)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                // 3. Use a fast, bouncy spring instead of easeInOut
                withAnimation(.spring(response: 0.2, dampingFraction: 0.5)) {
                    heartScale = 1.0
                }
            }
        }
        
        isHeartTapped.toggle()
        localLoveCount += isHeartTapped ? 1 : -1 // Adjust local count optimistically
        
        // BROADCAST the update
        NotificationCenter.default.post(
            name: .thoughtUpdated,
            object: nil,
            userInfo: [
                "postId": thought.postId,
                "type": "love",
                "isHeartTapped": isHeartTapped,
                "loveCount": localLoveCount
            ]
        )
        
        // FIRE AND FORGET THE BACKEND UPDATE
        if let currentUser = authViewModel.currentUser {
            let username = currentUser.username
            let email = authViewModel.userSession?.email ?? ""
            
            Task {
                await ThoughtActionService.shared.toggleLove(
                    postId: thought.postId,
                    createdBy: thought.createdBy,
                    postedAt: thought.createdAt,
                    isCurrentlyLoved: previouslyLoved, // Send what it WAS before they tapped
                    currentUsername: username,
                    currentUserEmail: email
                )
            }
        }
    }
    
    private var shareURL: URL? {
        let encodedUser = thought.createdBy.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? thought.createdBy
        return URL(string: "https://www.thodea.com/thought/\(encodedUser)/\(thought.postId)")
    }

    private var shareText: String {
        String(thought.message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
    }

    private func copyShareURL() {
        guard let shareURL else { return }
        UIPasteboard.general.string = shareURL.absoluteString
        let token = UUID()
        copyFeedbackID = token
        isLinkCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copyFeedbackID == token {
                isLinkCopied = false
            }
        }
    }
    private struct RelativeTimeSchedule: TimelineSchedule {
        let createdAt: Date

        func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
            Entries(createdAt: createdAt, startDate: startDate)
        }

        struct Entries: Sequence, IteratorProtocol {
            let createdAt: Date
            var current: Date

            init(createdAt: Date, startDate: Date) {
                self.createdAt = createdAt
                self.current = startDate
            }

            mutating func next() -> Date? {
                let entry = current
                let elapsed = Swift.max(0, entry.timeIntervalSince(createdAt))
                let step: TimeInterval
                if elapsed < 60 {
                    step = 1
                } else if elapsed < 3600 {
                    step = 60
                } else if elapsed < 86400 {
                    step = 3600
                } else {
                    step = 86400
                }

                let nextIndex = floor(elapsed / step) + 1
                var nextDate = createdAt.addingTimeInterval(nextIndex * step)
                if nextDate <= entry {
                    nextDate = entry.addingTimeInterval(1)
                }
                current = nextDate
                return entry
            }
        }
    }
}
