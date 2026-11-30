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

struct PostView: View {
    @Environment(\.colorScheme) var colorScheme
    @Binding var selectedNavItem: String
    @State private var message: String = ""
    @State private var postIsUploading: Bool = false
    @State private var canPost: Bool = false
    @State private var image: UIImage? = nil
    @State private var videoURL: URL? = nil
    @State private var videoThumb: UIImage? = nil
    @State private var dropDownUsers: [User] = [] // Replace `User` with your model
    @State private var selectedOption: Int? = nil
    @State private var isLengthExceeded: Bool = false
    @State private var selectedItem: PhotosPickerItem? = nil // <-- ADD THIS
    @State private var videoAspectRatio: CGFloat = 16 / 9
    @State private var player: AVPlayer? = nil
    
    var body: some View {
        
        // 📍 1. Fixed Top Bar (Always visible)
        
        ScrollView(showsIndicators: false) {
            VStack(spacing: 4) {
                // Uploading overlay
                //.border(Color.green, width: 2)
                Button(action: {
                    selectedNavItem = "feed"
                }) {
                    BarIcon()
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .frame(maxWidth: .infinity, maxHeight: 30)
                .padding(.horizontal)
                .padding(.top, 4)
                
                MultilineTextField("Thought", text: $message)
                
                VStack {
                    HStack {
                        PhotosPicker(selection: $selectedItem, matching: .any(of: [.images, .videos])) {
                            AssetSVGView()
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .onChange(of: selectedItem) { _, newItem in
                            Task {
                                await handleMediaSelection(newItem)
                            }
                        }
                        //Text("img").font(.title3).frame(maxWidth: .infinity, alignment: .leading)
                        
                        if message.count >= 750 {
                            Text("750 char limit")
                                .frame(maxWidth: .infinity, alignment: .center)
                                .foregroundColor(Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255))
                        }
                        
                        if !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            
                            ResetText()
                                .onTapGesture {
                                    message = "" // Remove the message when tapped
                                }
                        } else {
                            Text("").frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: 25, alignment: .trailing)
                    .padding(.top, 2)
                    .padding(.bottom, 2)
                    //.border(Color.green, width: 2)
                }
                .padding(.top, 5)
                .frame(maxWidth: .infinity, maxHeight: 30)
                
                //SuperTextField(placeholder: Text("Thought"), text: $message, isLengthExceeded: $isLengthExceeded)
                //.border(Color.gray, width: 1) // Optional border for visibility
                
                
                if !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil || videoURL != nil {
                    VStack {
                        Button(action: handlePost) {
                            Text("POST")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                                .padding(.top, 5)
                                .padding(.bottom, 5)
                                .frame(maxWidth: .infinity)
                            // 👇 1. Gradient (dark:from-blue-500 dark:to-blue-800)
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
                            // 👇 2. Dynamic Shadow (dark:shadow-black shadow-slate-300)
                                .shadow(
                                    color: colorScheme == .dark
                                    ? Color.black.opacity(0.8)
                                    : Color(red: 203/255, green: 213/255, blue: 225/255),
                                    radius: 4,
                                    x: 0,
                                    y: 2
                                )
                        }
                    }.padding(.top, 10)
                }
                
                if postIsUploading {
                    ZStack {
                        VStack {
                            Text("Posting")
                                .font(.headline)
                                .padding()
                                .background(Color.blue.opacity(0.2))
                                .cornerRadius(8)
                            ProgressView()
                                .scaleEffect(1.5)
                        }
                    }
                }
                
                
                // Preview Section
                
                if image != nil || videoURL != nil {
                    ZStack(alignment: .topTrailing) {
                        // Image Case
                        if let image = image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .cornerRadius(10)
                        }
                        // Video Case
                        if let player = player {
                            VideoPlayer(player: player)
                                .aspectRatio(videoAspectRatio, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .cornerRadius(10)
                                .disabled(true)
                        }
                        
                        // The "X" Remove Button
                        Button(action: {
                            image = nil
                            videoURL = nil
                            selectedItem = nil
                            self.player = nil
                            videoAspectRatio = 16 / 9
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white, .gray)
                                .background(Circle().fill(Color.black))
                                .font(.system(size: 24))
                        }
                        .padding(8) // Keeps the X cleanly positioned inside the top-right corner
                    }
                    .padding(.vertical, 8)
                }
                
                // Post Button
                Spacer()
            }
            .padding()
            .frame(maxHeight: .infinity, alignment: .top)
        }.scrollDismissesKeyboard(.interactively)
    }


    func handlePost() {
        // Post logic here
    }
    
    private func handleMediaSelection(_ item: PhotosPickerItem?) async {
        guard let item = item else { return }
        
        // 1. Check for Video
        if item.supportedContentTypes.contains(.movie) || item.supportedContentTypes.contains(.video) || item.supportedContentTypes.contains(.quickTimeMovie) {
            
            do {
                // Note: Make sure VideoPickerTransferable is accessible.
                // You can extract it out of UserChatView into a shared swift file.
                if let movie = try await item.loadTransferable(type: VideoPickerTransferable.self) {
                    await checkAndTrimVideo(url: movie.url)
                }
            } catch {
                print("Failed to load video: \(error.localizedDescription)")
            }
            
        // 2. Check for Image
        } else if let data = try? await item.loadTransferable(type: Data.self),
                  let uiImage = UIImage(data: data) {
            await MainActor.run {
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
            
            if seconds > 60 { // Same 60 sec limit as UserChatView
                await MainActor.run {
                    // Implement an alert state here if you wish (e.g. showVideoLengthAlert = true)
                    image = nil
                    videoURL = nil
                    selectedItem = nil
                }
                return
            }
            
            var calculatedRatio: CGFloat = 16 / 9
            if let track = try? await asset.loadTracks(withMediaType: .video).first {
                let size = (try? await track.load(.naturalSize)) ?? CGSize(width: 16, height: 9)
                let transform = (try? await track.load(.preferredTransform)) ?? .identity
                let isPortrait = transform.a == 0 && abs(transform.b) == 1.0
                let width = isPortrait ? size.height : size.width
                let height = isPortrait ? size.width : size.height
                if height > 0 {
                    calculatedRatio = width / height
                }
            }

            // Update both simultaneously in ONE render pass:
            await MainActor.run {
                self.videoAspectRatio = calculatedRatio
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
    @State static var previewNavItem = "feed" // Add a State variable for the preview
    static var previews: some View {
        PostView(selectedNavItem: $previewNavItem)
    }
}


struct BarIcon: View {
    var body: some View {
        HStack(spacing: 3) {
            // First Bar
            RoundedRectangle(cornerRadius: 5)
                .frame(width: 5, height: 20) // Adjust dimensions for a 0.67 width scaled
                .foregroundColor(Color.gray.opacity(0.8))

            // Middle Bar
            RoundedRectangle(cornerRadius: 5)
                .frame(width: 5, height: 25)
                .foregroundColor(Color.gray.opacity(0.8))

            // Third Bar
            RoundedRectangle(cornerRadius: 5)
                .frame(width: 5, height: 20)
                .foregroundColor(Color.gray.opacity(0.8))
        }
        .frame(width: 20, height: 20, alignment: .center)
        .contentShape(Rectangle())
        .background(.clear)
    }
}


struct ResetText: View {
    var body: some View {
        HStack {
            Text("reset")
                .font(.title3)
                .frame(maxWidth: .infinity, alignment: .trailing) // Align to the trailing edge
            
            Circle()
                .fill(Color.blue) // Set the color of the circle to blue
                .frame(width: 13, height: 13) // Set the size of the circle
        }
    }
}


struct AssetSVGView: View {
    var body: some View {
        ZStack {
            // First path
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
            
                        
            // Second path
            Path { path in
                path.move(to: CGPoint(x: 3, y: 3))
                path.addRoundedRect(in: CGRect(x: 0, y: 0, width: 24, height: 24), cornerSize: CGSize(width: 0, height: 0))
                path.addRect(CGRect(x: 3, y: 3, width: 18, height: 18))
            }
            .fill(Color.clear) // fill-blue-400 equivalent
     
            RoundedRectangle(cornerRadius: 2)
               .frame(width: 28, height: 18) // Adjust the height to show only half
               .rotationEffect(.degrees(45)) // Rotate the rectangle
               .offset(x: 10, y: 14) // Position it at the bottom
               .foregroundColor(Color(red: 59/255, green: 130/255, blue: 246/255))
            
            //3rd element
            RoundedRectangle(cornerRadius: 2)
                .frame(width: 25, height: 15.5) // Adjust the height to show only half
               .rotationEffect(.degrees(45)) // Rotate the rectangle
               .offset(x: 10, y: 15) // Position it at the bottom
               .foregroundColor(Color(red: 17/255, green: 24/255, blue: 39/255))
        }
        .border(Color(red: 59/255, green: 130/255, blue: 246/255), width: 2.5)
        .frame(width: 27, height: 20)
        .cornerRadius(2)
        //.clipShape(RoundedRectangle(cornerRadius: 8))
    }
    
}
