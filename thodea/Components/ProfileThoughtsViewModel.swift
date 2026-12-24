//
//  ProfileThoughtsViewModel.swift
//  thodea
//
//  Created by Nikolay Pevnev on 9/12/26.
//

import Foundation
import FirebaseFirestore
import FirebaseDatabase

@MainActor
class ProfileThoughtsViewModel: ObservableObject {
    @Published var thoughts: [Thought] = []
    @Published var pinnedThought: Thought? = nil
    @Published var isLoading: Bool = false
    @Published var hasMore: Bool = true

    var displayThoughts: [Thought] {
        if let pinned = pinnedThought {
            return [pinned] + thoughts.filter { $0.postId != pinned.postId }
        }
        return thoughts
    }

    private var lastDocument: DocumentSnapshot?
    private let maxLimit: Int = 7
    private let absoluteMaxLimit: Int = 100

    init(username: String? = nil) {
        if let username, !username.isEmpty,
           let cachedData = ThoughtsCache.shared.get(username: username) {
            self.thoughts = cachedData.thoughts
            self.lastDocument = cachedData.lastDocument
            self.hasMore = cachedData.hasMore
            // Next.js parity: if unpinned in an earlier visit, drop undo window on revisit
            self.pinnedThought = cachedData.pinnedThought?.pinned == true ? cachedData.pinnedThought : nil
        }

        NotificationCenter.default.addObserver(
            forName: .thoughtUpdated,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let incomingKey = notification.userInfo?["postId"].map { String(describing: $0) }
            let updateType = notification.userInfo?["type"] as? String
            let newLoved = notification.userInfo?["isHeartTapped"] as? Bool
            let newLoveCount = notification.userInfo?["loveCount"] as? Int
            let newClickCount = notification.userInfo?["clickCount"] as? Int

            Task { @MainActor in
                guard let self = self,
                      let incomingKey,
                      let updateType else { return }

                var profileOwner: String? = nil

                if let index = self.thoughts.firstIndex(where: { String(describing: $0.postId) == incomingKey }) {
                    if updateType == "love", let newLoved, let newLoveCount {
                        self.thoughts[index].loved = newLoved
                        self.thoughts[index].loveCount = newLoveCount
                    } else if updateType == "click", let newClickCount {
                        self.thoughts[index].clickCount = newClickCount
                    }
                    profileOwner = self.thoughts[index].createdBy
                }

                if var pinned = self.pinnedThought, String(describing: pinned.postId) == incomingKey {
                    if updateType == "love", let newLoved, let newLoveCount {
                        pinned.loved = newLoved
                        pinned.loveCount = newLoveCount
                    } else if updateType == "click", let newClickCount {
                        pinned.clickCount = newClickCount
                    }
                    self.pinnedThought = pinned
                    profileOwner = profileOwner ?? pinned.createdBy
                }

                if let profileOwner {
                    ThoughtsCache.shared.save(
                        username: profileOwner,
                        thoughts: self.thoughts,
                        lastDoc: self.lastDocument,
                        hasMore: self.hasMore,
                        pinnedThought: self.pinnedThought
                    )
                }
            }
        }
    }

    func fetchThoughts(for createdBy: String, currentUserName: String) async {
        guard !isLoading, hasMore else { return }
        guard thoughts.count < absoluteMaxLimit else {
            self.hasMore = false
            return
        }

        if self.thoughts.isEmpty, let cachedData = ThoughtsCache.shared.get(username: createdBy) {
            self.thoughts = cachedData.thoughts
            self.lastDocument = cachedData.lastDocument
            self.hasMore = cachedData.hasMore
            self.pinnedThought = cachedData.pinnedThought?.pinned == true ? cachedData.pinnedThought : nil
            return
        }

        isLoading = true
        let isFirstPage = (lastDocument == nil && thoughts.isEmpty)
        let fetchLimit = min(maxLimit, absoluteMaxLimit - thoughts.count)

        let db = Firestore.firestore()

        do {
            let baseQuery: Query = db.collectionGroup("thoughts")
                .whereField("createdBy", isEqualTo: createdBy)
                .order(by: "createdAt", descending: true)
                .limit(to: fetchLimit)

            let finalQuery = lastDocument.map { baseQuery.start(afterDocument: $0) } ?? baseQuery

            // Fetch user profile doc once alongside page query
            async let profileSnapTask = db.collection("user").document(createdBy).getDocument()
            async let querySnapTask = finalQuery.getDocuments()

            let profileSnap = try? await profileSnapTask
            let querySnapshot = try await querySnapTask
            let profileData = profileSnap?.data()
            let profileMiniUrl = profileData?["profileMiniUrl"] as? String
            let profileDeleted = profileData?["deleted"] as? Bool
            let pinnedPostId = (profileData?["pinnedPostId"] as? NSNumber)?.intValue
            self.lastDocument = querySnapshot.documents.last

            let fetchedThoughts = try await withThrowingTaskGroup(of: Thought?.self) { group in
                for document in querySnapshot.documents {
                    group.addTask {
                        await Self.hydrateThought(
                            document: document,
                            createdBy: createdBy,
                            currentUserName: currentUserName,
                            profileMiniUrl: profileMiniUrl,
                            profileDeleted: profileDeleted
                        )
                    }
                }

                var results: [Thought] = []
                for try await thought in group {
                    if let thought = thought { results.append(thought) }
                }
                return results.sorted { ($0.createdAt ?? Date.distantPast) > ($1.createdAt ?? Date.distantPast) }
            }

            if isFirstPage {
                if let pinnedPostId {
                    if var existing = fetchedThoughts.first(where: { $0.postId == pinnedPostId }) {
                        existing.pinned = true
                        self.pinnedThought = existing
                    } else if let pinnedDoc = try? await db.document("user/\(createdBy)/thoughts/\(pinnedPostId)").getDocument(),
                              pinnedDoc.exists,
                              var fetchedPinned = await Self.hydrateThought(
                                  document: pinnedDoc,
                                  createdBy: createdBy,
                                  currentUserName: currentUserName,
                                  profileMiniUrl: profileMiniUrl,
                                  profileDeleted: profileDeleted
                              ) {
                        fetchedPinned.pinned = true
                        self.pinnedThought = fetchedPinned
                    } else {
                        self.pinnedThought = nil
                    }
                } else {
                    self.pinnedThought = nil
                }
            }

            self.thoughts.append(contentsOf: fetchedThoughts)

            if self.thoughts.count >= absoluteMaxLimit || fetchedThoughts.count < fetchLimit {
                self.hasMore = false
            }

            ThoughtsCache.shared.save(
                username: createdBy,
                thoughts: self.thoughts,
                lastDoc: self.lastDocument,
                hasMore: self.hasMore,
                pinnedThought: self.pinnedThought
            )
        } catch {
            print("Error fetching thoughts: \(error)")
        }

        self.isLoading = false
    }

    nonisolated private static func hydrateThought(
        document: DocumentSnapshot,
        createdBy: String,
        currentUserName: String,
        profileMiniUrl: String?,
        profileDeleted: Bool?
    ) async -> Thought? {
        guard let data = document.data() else { return nil }
        let postId = data["postId"] as? Int ?? 0

        let db = Firestore.firestore()
        let rtdb = Database.database().reference()

        async let lovedDoc = db.document("user/\(createdBy)/thoughts/\(postId)/loves/\(currentUserName)").getDocument()
        async let lovesSnap = rtdb.child("thoughts/\(postId)/loves").getData()
        async let commentsSnap = rtdb.child("thoughts/\(postId)/comments").getData()
        async let clicksSnap = rtdb.child("thoughts/\(postId)/clicked").getData()
        async let seenSnap = rtdb.child("thoughts/\(postId)/seen").getData()

        let lovedSnap = try? await lovedDoc
        let lovesCount = (try? await lovesSnap)?.value as? Int ?? 0
        let commentsCount = (try? await commentsSnap)?.value as? Int ?? 0
        let clicksCount = (try? await clicksSnap)?.value as? Int ?? 0
        let seenRaw = (try? await seenSnap)?.value as? Int ?? 0

        var aspect: CGFloat? = nil
        if let w = (data["assetWidth"] as? NSNumber)?.doubleValue,
           let h = (data["assetHeight"] as? NSNumber)?.doubleValue, w > 0, h > 0 {
            aspect = CGFloat(w / h)
        }

        return Thought(
            createdAt: (data["createdAt"] as? Timestamp)?.dateValue(),
            createdBy: createdBy,
            message: data["message"] as? String ?? "",
            postId: postId,
            loved: lovedSnap?.exists ?? false,
            loveCount: lovesCount,
            lovedAt: (lovedSnap?.data()?["lovedAt"] as? Timestamp)?.dateValue(),
            commentCount: commentsCount,
            seenCount: seenRaw == 0 ? 1 : seenRaw,
            clickCount: clicksCount,
            mentions: data["mentions"] as? [String] ?? [],
            imageURL: profileMiniUrl,
            assetUrl: data["assetUrl"] as? String ?? "",
            assetType: data["assetType"] as? String ?? "",
            posterUrl: data["posterUrl"] as? String ?? "",
            newAssetUrl: data["newAssetUrl"] as? String ?? "",
            newPosterUrl: data["newPosterUrl"] as? String ?? "",
            urlDescription: data["urlDescription"] as? String ?? "",
            urlTitle: data["urlTitle"] as? String ?? "",
            firstUrl: data["firstUrl"] as? String,
            profileDeleted: profileDeleted,
            assetAspect: aspect,
            pinned: false
        )
    }

    nonisolated private static func persistPinnedPostId(_ postId: Int?, for username: String) async throws {
        let value: Any = postId ?? FieldValue.delete()
        try await Firestore.firestore()
            .collection("user")
            .document(username)
            .updateData(["pinnedPostId": value])
    }

    func togglePin(for thought: Thought, username: String) {
        let prevPinned = pinnedThought
        let willPin = !thought.pinned
        let newPinnedPostId: Int? = willPin ? thought.postId : nil

        var updated = thought
        updated.pinned = willPin
        pinnedThought = updated
        ThoughtsCache.shared.save(
            username: username,
            thoughts: thoughts,
            lastDoc: lastDocument,
            hasMore: hasMore,
            pinnedThought: pinnedThought
        )

        Task {
            do {
                try await Self.persistPinnedPostId(newPinnedPostId, for: username)
            } catch {
                print("Pin update failed: \(error.localizedDescription)")
                await MainActor.run {
                    self.pinnedThought = prevPinned
                    ThoughtsCache.shared.save(
                        username: username,
                        thoughts: self.thoughts,
                        lastDoc: self.lastDocument,
                        hasMore: self.hasMore,
                        pinnedThought: self.pinnedThought
                    )
                }
            }
        }
    }

    func clearUnpinnedUndoWindow(for username: String) {
        if let pinned = pinnedThought, !pinned.pinned {
            pinnedThought = nil
            ThoughtsCache.shared.save(
                username: username,
                thoughts: thoughts,
                lastDoc: lastDocument,
                hasMore: hasMore,
                pinnedThought: nil
            )
        }
    }

    func refreshThoughts(for username: String, currentUserName: String) async {
        ThoughtsCache.shared.invalidate(username: username)
        lastDocument = nil
        hasMore = true
        pinnedThought = nil
        thoughts = []
        await fetchThoughts(for: username, currentUserName: currentUserName)
    }

    func removeThoughtLocally(postId: Int, username: String) {
        thoughts.removeAll { $0.postId == postId }
        if pinnedThought?.postId == postId {
            pinnedThought = nil
        }
        ThoughtsCache.shared.save(
            username: username,
            thoughts: thoughts,
            lastDoc: lastDocument,
            hasMore: hasMore,
            pinnedThought: pinnedThought
        )
    }
}
