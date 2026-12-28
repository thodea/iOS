import SwiftUI

struct Footer: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @Binding var selectedNavItem: String
    
    var body: some View {
        HStack {
            // Post button
            Button(action: {
                if selectedNavItem == "post" {
                    NotificationCenter.default.post(name: .focusPostInput, object: nil)
                } else {
                    selectedNavItem = "post"
                }
            }) {
                HStack {
                    PostIcon(selected: selectedNavItem == "post")
                        .frame(width: 55, height: 55) // Make sure the icon is small enough
                        .padding(.horizontal, 14)
                        .padding(.vertical, 2)
                }
                .background(
                    selectedNavItem == "post" ? Color.blue.opacity(0.2) : Color.clear
                )
                .clipShape(Capsule())
                .opacity(0.5) // Optional to mimic `opacity-50`
            }
            Spacer()
            // Feed button
            Button(action: { selectedNavItem = "feed" }) {
                HStack {
                    FeedIcon(selected: selectedNavItem == "feed")
                        .frame(width: 55, height: 55) // Make sure the icon is small enough
                        .padding(.horizontal, 14)
                        .padding(.vertical, 2)
                }
                .background(
                    selectedNavItem == "feed" ? Color.blue.opacity(0.2) : Color.clear
                )
                .clipShape(Capsule())
                .opacity(0.5) // Optional to mimic `opacity-50`
            }
            Spacer()
            // Search button
            Button(action: { selectedNavItem = "search" }) {
                HStack {
                    SearchIcon(selected: selectedNavItem == "search")
                        .frame(width: 55, height: 55) // Make sure the icon is small enough
                        .padding(.horizontal, 14)
                        .padding(.vertical, 2)
                }
                .background(
                    selectedNavItem == "search" ? Color.blue.opacity(0.2) : Color.clear
                )
                .clipShape(Capsule())
                .opacity(0.5) // Optional to mimic `opacity-50`
            }
            Spacer()
            // Profile button
            let hasUnreadChat = authViewModel.currentUser?.newChat == true
            Button(action: {
                if selectedNavItem == "profile" {
                    NotificationCenter.default.post(name: .openProfileChats, object: nil)
                } else {
                    selectedNavItem = "profile"
                }
            }) {
                HStack {
                    ProfileIcon(
                        selected: selectedNavItem == "profile",
                        hasUnreadChat: hasUnreadChat
                    )
                        .frame(width: 55, height: 55)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 2)
                }
                .background(
                    (selectedNavItem == "profile" ? Color.blue.opacity(0.2) : Color.clear)
                        .opacity(0.5)
                )
                .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color.clear)
        .cornerRadius(0)
        .shadow(radius: 5)
        .padding(.bottom, 26)
        .padding(.horizontal, 16)
        .addTabHaptic(trigger: selectedNavItem)
        //.border(Color.green, width: 2)
    }
}



// Post Icon (SVG-like)
struct PostIcon: View {
    var selected: Bool
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                            .frame(width: 4, height: 40)
                            .foregroundColor(.gray.opacity(0.5))
            
            RoundedRectangle(cornerRadius: 8)
                            .frame(width: 40, height: 4)
                            .foregroundColor(.gray.opacity(0.5))
        }
        //.border(Color.green, width: 2)
    }
}

struct FeedIcon: View {
    var selected: Bool
    
    var body: some View {
        ZStack {
            // Vertical Line 1
            RoundedRectangle(cornerRadius: 8)
                .frame(width: 4, height: 32)
                .position(x: 15, y: 27)
                .foregroundColor(.gray.opacity(0.5))
            
            // Vertical Line 2
            RoundedRectangle(cornerRadius: 8)
                .frame(width: 4, height: 45)
                .position(x: 27.5, y: 27)
                .foregroundColor(.gray.opacity(0.5))
            
            // Vertical Line 3
            RoundedRectangle(cornerRadius: 8)
                .frame(width: 4, height: 32)
                .position(x: 40, y: 27)
                .foregroundColor(.gray.opacity(0.5))
        }
    }
}

// Search Icon (SVG-like)
struct SearchIcon: View {
    var selected: Bool
    
    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.gray.opacity(0.5), lineWidth: 4)
                .frame(width: 40, height: 40)
            
            Circle()
                .fill(Color.gray.opacity(0.5))
                .frame(width: 16, height: 16)
        }
    }
    
}

struct ProfileIcon: View {
    var selected: Bool
    var hasUnreadChat: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    hasUnreadChat
                    ? AnyShapeStyle(
                        LinearGradient(
                            colors: [
                                Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255), // amber-400
                                Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255)   // amber-600
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    : AnyShapeStyle(Color.gray.opacity(0.25))
                )
                .frame(width: 4, height: 40)
                .position(x: 28, y: 27)
                .opacity(hasUnreadChat ? 0.85 : 1.0)
                .shadow(
                    color: hasUnreadChat ? Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255).opacity(0.45) : .clear,
                    radius: 4
                )
        }
    }
}
