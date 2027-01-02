//
//  LoginView.swift
//  thodea
//
//  Created by Nikolay Pevnev on 2/28/25.
//


import SwiftUI
import WebKit
import GoogleSignIn
import GoogleSignInSwift

struct LoginView: View {
    @State private var email: String = ""
    @State private var emailCopy: String = ""
    @State private var emailSent: Bool = false
    @State private var webURLToPresent: URL? // Use an Optional URL
    @State private var activeLegalDoc: LegalDocument?
    @State private var isError: Bool = false
    @State private var errorMessage: String = ""
    @State private var isSigningIn: Bool
    @EnvironmentObject var viewModel: AuthViewModel
    
    init(isSigningIn: Bool = false) {
        _isSigningIn = State(initialValue: isSigningIn)
        // Note: The '_isSigningIn' syntax is required to initialize a State property
    }
    
    var body: some View {
        ZStack {
            Color(red: 17/255, green: 24/255, blue: 39/255)
                .ignoresSafeArea()
                .overlay {
                    VStack(spacing: 12) {
                        if !emailSent {
                            VStack {
                                HStack(spacing: 8) {
                                    Text("Log In")
                                        .foregroundStyle(
                                            LinearGradient(
                                                colors: [
                                                    Color(red: 96/255, green: 165/255, blue: 250/255),
                                                    Color(red: 34/255, green: 211/255, blue: 238/255)
                                                ],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                    Text("/")
                                        .fontWeight(.light)
                                        .foregroundStyle(Color(red: 37/255, green: 99/255, blue: 235/255))
                                    Text("Sign Up")
                                        .foregroundStyle(
                                            LinearGradient(
                                                colors: [
                                                    Color(red: 192/255, green: 132/255, blue: 252/255),
                                                    Color(red: 244/255, green: 114/255, blue: 182/255)
                                                ],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                }
                                .font(.title2)
                                .padding(.top, 12)
                                .padding(.bottom, 8)
                                
                                HStack(spacing: 20) {
                                    SocialLoginButton(imageName: "microsoft", iconScale: 0.85) {
                                        signIn(provider: "microsoft")
                                    }
                                    Spacer()
                                    SocialLoginButton(imageName: "google", iconScale: 1.2) {
                                        signIn(provider: "google")
                                    }
                                    Spacer()
                                    SocialLoginButton(imageName: "yahoo", iconScale: 0.9) {
                                        signIn(provider: "yahoo")
                                    }
                                }.frame(maxWidth: .infinity, minHeight: 75)
                                    .padding(.horizontal)
                                
                                HStack {
                                    ZStack {
                                        Divider().frame(height: 1)
                                            .background(Color(red: 17/255, green: 93/255, blue: 180/255))
                                    }
                                    
                                    Text("Or")
                                        .padding(.vertical, 10)
                                        .foregroundColor(Color(red: 17/255, green: 93/255, blue: 180/255))
                                    
                                    ZStack {
                                        Divider().frame(height: 1)
                                            .background(Color(red: 17/255, green: 93/255, blue: 180/255))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                                .padding(.horizontal)
                                
                                TextField(
                                    "",
                                    text: $email,
                                    prompt: Text(isError ? errorMessage : "Email")
                                        .foregroundColor(isError ? Color(red: 255/255, green: 131/255, blue: 131/255) : .gray)
                                        .font(.title2)
                                )
                                .font(.title2)
                                .frame(maxWidth: .infinity)
                                .padding(.bottom, 8)
                                .foregroundColor(.white.opacity(0.85))
                                .padding(.horizontal)
                                // ----------------------------------------------------
                                // ✨ New Modifiers for Lowercase Input ✨
                                // ----------------------------------------------------
                                // 1. Prevents the device's keyboard from capitalizing the first letter
                                .textInputAutocapitalization(.never)
                                // 2. Converts the input to lowercase every time the text changes
                                .onChange(of: email) { _, newValue in
                                    // This closure receives the new value after the text changes
                                    email = newValue.lowercased()
                                }
                                // ----------------------------------------------------
                                .overlay(
                                    VStack {
                                        Spacer()
                                        Rectangle()
                                            .fill(Color(red: 30 / 255, green: 58 / 255, blue: 138 / 255))
                                            .frame(height: 3)
                                    }
                                    .padding(.horizontal)
                                )
                                .padding(.bottom, 12)
                                //TextField("", text: $email)
                                
                                
                                
                                Button(action: {
                                    userLogIn()
                                }) {
                                    Text("Continue with Email")
                                        .font(.title2)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 4)
                                        .background(Color(red: 30/255, green: 58/255, blue: 138/255))
                                        .foregroundColor(.white)
                                        .cornerRadius(5)
                                        .padding(.horizontal)
                                }.padding(.bottom, 18)
                                
                            }
                            .background(Color(red: 17/255, green: 24/255, blue: 39/255)) // Ensure background to prevent transparency
                            .clipShape(RoundedRectangle(cornerRadius: 4)) // Clips the view properly
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color.gray.opacity(0.5), lineWidth: 1)
                                
                            )
                            .shadow(color: Color.black.opacity(1), radius: 4, x: 1, y: 2)
                        
                            
                            Text("By entering you agree to")
                                    .font(.system(size: 18))
                                    .foregroundColor(.gray)
                                    .padding(.top, 8)
                                
                                HStack {
                                    Text("Terms of Use")
                                        .onTapGesture {
                                            activeLegalDoc = .terms
                                        }
                                        .foregroundColor(.blue)
                                    
                                    Text("and").foregroundColor(.gray)
                                        .font(.system(size: 18))
                                    
                                    Text("Privacy Policy")
                                        .onTapGesture {
                                            activeLegalDoc = .privacy
                                        }
                                        .foregroundColor(.blue)
                                }
                                .sheet(item: $activeLegalDoc) { doc in
                                    LegalDocumentView(document: doc)
                                        .presentationDragIndicator(.visible)
                                }
                                
                                Button {
                                    webURLToPresent = URL(string: "https://thodea.com/preview")
                                } label: {
                                    Text("Browse feed")
                                        .font(.title2)
                                        .foregroundStyle(Color(red: 209/255, green: 213/255, blue: 219/255))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            LinearGradient(
                                                colors: [
                                                    Color(red: 30/255, green: 64/255, blue: 175/255),
                                                    Color(red: 55/255, green: 48/255, blue: 163/255)
                                                ],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .shadow(color: .black, radius: 4, x: 1, y: 2)
                                }
                                .padding(.top, 8)
                                
                                Button {
                                    webURLToPresent = URL(string: "https://thodea.com/about")
                                } label: {
                                    Text("About")
                                        .font(.title2)
                                        .foregroundStyle(Color(red: 209/255, green: 213/255, blue: 219/255))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Color(red: 17/255, green: 24/255, blue: 39/255))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [
                                                            Color(red: 71/255, green: 85/255, blue: 105/255),
                                                            Color(red: 30/255, green: 58/255, blue: 138/255)
                                                        ],
                                                        startPoint: .leading,
                                                        endPoint: .trailing
                                                    ),
                                                    lineWidth: 2
                                                )
                                        )
                                        .shadow(color: .black, radius: 4, x: 1, y: 2)
                                }
                                .padding(.top, 4)
                            } else {
                                VStack(spacing: 16) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 26))
                                            .foregroundStyle(.green)
                                        Text("Check email to log in")
                                            .font(.title2.weight(.semibold))
                                            .foregroundStyle(.white.opacity(0.9))
                                    }

                                    VStack(spacing: 14) {
                                        // Status Notice
                                        (
                                            Text("Sign-in link sent to ")
                                                .foregroundColor(Color(red: 209/255, green: 213/255, blue: 219/255))
                                            + Text(emailCopy.isEmpty ? "your email" : emailCopy)
                                                .fontWeight(.semibold)
                                                .foregroundColor(Color(red: 96/255, green: 165/255, blue: 250/255))
                                        )
                                        .font(.subheadline)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)

                                        // Email Metadata Card
                                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                                            GridRow {
                                                Text("From:")
                                                    .foregroundStyle(.gray)
                                                Text(verbatim: "thodea.com <thodea.team@gmail.com>")
                                                    .fontWeight(.semibold)
                                                    .foregroundStyle(.white.opacity(0.9))
                                            }
                                            GridRow {
                                                Text("Subject:")
                                                    .foregroundStyle(.gray)
                                                Text("Welcome to thodea.com!")
                                                    .fontWeight(.semibold)
                                                    .foregroundStyle(Color(red: 34/255, green: 211/255, blue: 238/255))
                                            }
                                        }
                                        .font(.system(.caption, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(12)
                                        .background(Color(red: 31/255, green: 41/255, blue: 55/255).opacity(0.8))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
                                        )

                                        // Delay & Spam Warning Callout
                                        HStack(alignment: .top, spacing: 10) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .font(.subheadline)
                                                .foregroundStyle(Color(red: 251/255, green: 191/255, blue: 36/255))
                                                .padding(.top, 2)

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Check your Spam or Junk folder")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(Color(red: 252/255, green: 211/255, blue: 77/255))

                                                Text("Delivery can take **1–3 minutes**. Because this is an automated magic link, it may land in your **Spam** or **Promotions** folder. Once found, open the email and click the **Log In** button to continue.")
                                                    .font(.footnote)
                                                    .foregroundStyle(Color(red: 209/255, green: 213/255, blue: 219/255))
                                                    .lineSpacing(2)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(12)
                                        .background(Color(red: 245/255, green: 158/255, blue: 11/255).opacity(0.1))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(Color(red: 245/255, green: 158/255, blue: 11/255).opacity(0.35), lineWidth: 1)
                                        )

                                        Divider()
                                            .overlay(Color.gray.opacity(0.3))
                                            .padding(.top, 2)

                                        VStack(spacing: 10) {
                                            Text("While you wait for your link:")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(.gray)

                                            HStack(spacing: 12) {
                                                Button {
                                                    webURLToPresent = URL(string: "https://thodea.com/preview")
                                                } label: {
                                                    Text("Browse feed")
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(.white)
                                                        .frame(maxWidth: .infinity)
                                                        .padding(.vertical, 9)
                                                        .background(
                                                            LinearGradient(
                                                                colors: [
                                                                    Color(red: 37/255, green: 99/255, blue: 235/255),
                                                                    Color(red: 79/255, green: 70/255, blue: 229/255)
                                                                ],
                                                                startPoint: .leading,
                                                                endPoint: .trailing
                                                            )
                                                        )
                                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                                        .shadow(color: Color.blue.opacity(0.25), radius: 4, x: 0, y: 2)
                                                }

                                                Button {
                                                    webURLToPresent = URL(string: "https://thodea.com/about")
                                                } label: {
                                                    Text("About")
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(Color(red: 209/255, green: 213/255, blue: 219/255))
                                                        .frame(maxWidth: .infinity)
                                                        .padding(.vertical, 9)
                                                        .background(Color.clear)
                                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 6)
                                                                .stroke(Color.gray.opacity(0.4), lineWidth: 1)
                                                        )
                                                }
                                            }
                                        }
                                    }
                                    .padding(16)
                                    .background(Color(red: 17/255, green: 24/255, blue: 39/255))
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(Color.gray.opacity(0.35), lineWidth: 1)
                                    )
                                    .shadow(color: .black.opacity(0.7), radius: 6, x: 0, y: 3)

                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            email = emailCopy
                                            emailSent = false
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "chevron.left")
                                                .font(.subheadline.weight(.semibold))
                                            Text("Back to log in")
                                                .font(.subheadline.weight(.medium))
                                        }
                                        .foregroundStyle(Color(red: 96/255, green: 165/255, blue: 250/255))
                                        .padding(.top, 4)
                                    }
                                }
                            }
                        }
                    .padding()
                }
                .sheet(item: $webURLToPresent) { url in
                    // Use the url from the binding unwrapped as 'url'
                    FullScreenModalView(url: url)
                        // .presentationDetents is good for a partial slide up,
                        // but SFSafariViewController is typically Full Screen
                }
                
                .overlay {
                    if isSigningIn {
                        LoaderView() // <-- Calls the custom LoaderView below
                    }
                }
        }
    }
    
    
    func signIn(provider: String) {
        print("Sign in with \(provider)")
            
        switch provider.lowercased() {
        case "google":
            Task {
                await viewModel.signInWithGoogle()
            }
        case "microsoft":
            Task {
                await viewModel.signInWithMicrosoft()
            }
        case "yahoo":
            Task {
                await viewModel.signInWithYahoo()
            }
        default:
            print("❌ Unsupported provider:", provider)
        }
    }
    
    
    func userLogIn() {
        // 1. Convert the email to lowercase for consistent validation and usage
        let lowercaseEmail = email.lowercased()
        
        let emailRegex = "^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        // Note: The regex is case-insensitive by default in NSPredicate when using the standard pattern,
        // but converting the input to lowercase is still best practice for comparison/storage.
        let emailPredicate = NSPredicate(format: "SELF MATCHES %@", emailRegex)
        
        // 2. Use the lowercaseEmail for evaluation
        if emailPredicate.evaluate(with: lowercaseEmail) {
            emailCopy = lowercaseEmail
            withAnimation(.easeInOut(duration: 0.2)) {
                emailSent = true
            }
            isError = false
            
            // Use the lowercaseEmail for the actual API call/email sending
            Task {
                await viewModel.sendEmail(to: lowercaseEmail)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    // Keep 'email' as the original input or set it to lowercase if you prefer the UI to reflect the lowercase version
                    email = ""
                }
            }
        } else {
            // ... (Error handling remains the same)
            emailCopy = email // The original, potentially mixed-case input is saved here
            email = ""
            isError = true
            errorMessage = "Enter a valid email"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                isError = false
                errorMessage = ""
                email = emailCopy
            }
        }
    }
    
}
    /*func sendEmail(email: String) async {
        sendSignInLink(to: email.lowercased())
           // Simulated async email function
           print("Sending email to \(email.lowercased())")
       }
}*/

struct SocialLoginButton: View {
    let imageName: String
    var iconScale: CGFloat = 1.0
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Image(imageName) // This looks in Assets.xcassets
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40) // Standard touch target size
                .scaleEffect(iconScale)
        }
    }
}

struct LoginView_Previews: PreviewProvider {
    static var previews: some View {
        LoginView()
    }
}


struct LoaderView: View {
    
    // State to control the dot animation index (0, 1, or 2)
    @State private var dotIndex: Int = 0
    // Timer to update the dotIndex every 0.3 seconds
    private let timer = Timer.publish(every: 0.3, on: .main, in: .common).autoconnect()

    var body: some View {
        // 1. Muting Background Layer
        ZStack {
            Color.black.opacity(0.4) // Adjust opacity for "muting" effect

            
            // 2. Centered Loader
            HStack(spacing: 8) {
                // Dot 1
                Circle()
                    .fill(.white)
                    .frame(width: 10, height: 10)
                    .opacity(dotIndex == 0 ? 1.0 : 0.3)
                
                // Dot 2
                Circle()
                    .fill(.white)
                    .frame(width: 10, height: 10)
                    .opacity(dotIndex == 1 ? 1.0 : 0.3)

                // Dot 3
                Circle()
                    .fill(.white)
                    .frame(width: 10, height: 10)
                    .opacity(dotIndex == 2 ? 1.0 : 0.3)
            }
            .onReceive(timer) { _ in
                // Cycle the dotIndex (0 -> 1 -> 2 -> 0 -> ...)
                withAnimation(.easeInOut(duration: 0.3)) {
                    dotIndex = (dotIndex + 1) % 3
                }
            }
        }.ignoresSafeArea()
    }
}

// Extension to conform URL to Identifiable for the .sheet(item:) modifier
extension URL: @retroactive Identifiable {
    public var id: String {
        self.absoluteString
    }
}
