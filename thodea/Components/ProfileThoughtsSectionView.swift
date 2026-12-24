//
//  ProfileThoughtsSectionView.swift
//  thodea
//
//  Created by Nikolay Pevnev on 9/12/26.
//

import SwiftUI

struct ProfileThoughtsSectionView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @ObservedObject var viewModel: ProfileThoughtsViewModel

    // Pass these in from your parent ProfileBasicView
    let profileUsername: String
    let currentLoggedUser: String
    var emptyText: String = "No thoughts yet."
    var isThoughtsTab: Bool = false

    var body: some View {
        LazyVStack(spacing: 5) {
            // 1. Render Thoughts
            ForEach(Array(viewModel.displayThoughts.enumerated()), id: \.element.postId) { index, thought in
                let canManageThought = isThoughtsTab
                    && !currentLoggedUser.isEmpty
                    && profileUsername == currentLoggedUser
                    && thought.createdBy == currentLoggedUser

                ThoughtView(
                    thought: thought,
                    showMoreMenu: canManageThought,
                    onTogglePin: canManageThought ? {
                        viewModel.togglePin(for: thought, username: profileUsername)
                    } : nil,
                    onDelete: {
                        let email = authViewModel.userSession?.email ?? ""
                        let wasPinned = thought.pinned
                        viewModel.removeThoughtLocally(postId: thought.postId, username: profileUsername)
                        authViewModel.currentUser?.thoughts = max(0, (authViewModel.currentUser?.thoughts ?? 1) - 1)
                        Task {
                            _ = await ThoughtActionService.shared.deletePost(
                                postId: thought.postId,
                                createdBy: thought.createdBy,
                                currentUserEmail: email,
                                isPinned: wasPinned
                            )
                        }
                    }
                )
                .onAppear {
                    let prefetchThreshold = max(0, viewModel.displayThoughts.count - 3)
                    if index >= prefetchThreshold && viewModel.hasMore {
                        Task {
                            await viewModel.fetchThoughts(for: profileUsername, currentUserName: currentLoggedUser)
                        }
                    }
                }
            }

            // 2. Exact requested Spinner logic
            if viewModel.isLoading {
                VStack {
                    ContinuousProgressView()

                    Spacer()
                }
            }
            if viewModel.thoughts.isEmpty && !viewModel.isLoading && !viewModel.hasMore {
                Text(emptyText)
                    .foregroundColor(Color(red: 156/255, green: 163/255, blue: 175/255))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
            }
        }
        .onAppear {
            viewModel.clearUnpinnedUndoWindow(for: profileUsername)
            if viewModel.thoughts.isEmpty {
                Task {
                    await viewModel.fetchThoughts(for: profileUsername, currentUserName: currentLoggedUser)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .thoughtCreated)) { notification in
            guard let createdBy = notification.userInfo?["username"] as? String,
                  createdBy == profileUsername else { return }
            Task {
                await viewModel.refreshThoughts(for: profileUsername, currentUserName: currentLoggedUser)
            }
        }
    }
}
