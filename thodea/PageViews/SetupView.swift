import SwiftUI
import WebKit
import FirebaseFirestore // 👈 Add Firestore import
import FirebaseDatabase // 👈 Add Realtime Database import

struct SetupView: View {
    @State private var username: String = ""
    @State private var birthMonth: String = ""
    @State private var birthDay: String = ""
    @State private var birthYear: String = ""
    @State private var usernameError: String = ""
    @State private var ageError: String = ""
    @State private var highlightUsername: Bool = false
    @State private var highlightDob: Bool = false
    @State private var isLoading: Bool = false // 👈 For "isProcessing"
    @FocusState private var isUsernameFieldFocused: Bool // 👈 To control focus
    @EnvironmentObject var authViewModel: AuthViewModel // Add this
    @Environment(\.presentationMode) var presentationMode

    private let errorColor = Color(red: 248/255, green: 113/255, blue: 113/255) // red-400
    private let highlightColor = Color(red: 250/255, green: 204/255, blue: 21/255) // yellow-400
    private let primaryBorderColor = Color(red: 30/255, green: 58/255, blue: 138/255)

    private static let months: [(val: String, label: String)] = [
        ("01", "January"), ("02", "February"), ("03", "March"), ("04", "April"),
        ("05", "May"), ("06", "June"), ("07", "July"), ("08", "August"),
        ("09", "September"), ("10", "October"), ("11", "November"), ("12", "December")
    ]
    private static let years: [String] = {
        let currentYear = Calendar.current.component(.year, from: Date())
        return (0..<100).map { String(currentYear - $0) }
    }()

    private var dob: String {
        (!birthMonth.isEmpty && !birthDay.isEmpty && !birthYear.isEmpty)
            ? "\(birthYear)-\(birthMonth)-\(birthDay)"
            : ""
    }

    private var daysInMonth: Int {
        guard let m = Int(birthMonth) else { return 31 }
        var comps = DateComponents()
        comps.year = Int(birthYear) ?? 2024
        comps.month = m
        guard let date = Calendar.current.date(from: comps),
              let range = Calendar.current.range(of: .day, in: .month, for: date) else {
            return 31
        }
        return range.count
    }

    private var isFormReady: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty && !dob.isEmpty
    }

    var body: some View {
        Color(red: 17/255, green: 24/255, blue: 39/255)
        .ignoresSafeArea()
        .overlay {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Create profile")
                            .font(.system(size: 26))
                            .foregroundColor(.white.opacity(0.9))
                        Spacer()
                        Button(action: {
                            authViewModel.signOut()
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            Image(systemName: "arrow.left.to.line.square")
                                .resizable()
                                .frame(width: 26, height: 26)
                                .foregroundColor(Color(red: 37/255, green: 99/255, blue: 235/255))
                        }
                        .disabled(isLoading)
                    }

                    Text("Choose a username and your date of birth to continue.")
                        .font(.system(size: 14))
                        .foregroundColor(Color(red: 156/255, green: 163/255, blue: 175/255))
                }
                .padding(.horizontal)

                VStack(spacing: 4) {
                    TextField(
                        "",
                        text: $username,
                        prompt: Text("username")
                            .foregroundColor(.gray)
                            .font(.title2)
                    )
                    .focused($isUsernameFieldFocused)
                    .onChange(of: username) { _, newValue in
                        let filtered = String(newValue.lowercased().prefix(14))
                            .filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
                        if username != filtered {
                            username = filtered
                        }
                        usernameError = ""
                        highlightUsername = false
                    }
                    .font(.title2)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
                    .foregroundColor(.white.opacity(0.85))
                    .padding(.horizontal)
                    .overlay(
                        VStack {
                            Spacer()
                            Rectangle()
                                .fill(highlightUsername ? highlightColor : primaryBorderColor)
                                .frame(height: 3)
                        }
                        .padding(.horizontal)
                    )
                    .autocapitalization(.none)
                    .autocorrectionDisabled()

                    Text(usernameError.isEmpty ? "a-z, 0-9, _ only 14 char max" : usernameError)
                        .font(.system(size: 14))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundColor(usernameError.isEmpty ? .gray : errorColor)
                        .padding(.bottom, 8)
                        .padding(.horizontal)
                }

                VStack(spacing: 4) {
                    HStack(spacing: 10) {
                        // Month Selector
                        Menu {
                            ForEach(Self.months, id: \.val) { month in
                                Button {
                                    isUsernameFieldFocused = false
                                    birthMonth = month.val
                                    ageError = ""
                                    clampBirthDay()
                                    if !birthDay.isEmpty && !birthYear.isEmpty { highlightDob = false }
                                } label: {
                                    if birthMonth == month.val {
                                        Label(month.label, systemImage: "checkmark")
                                    } else {
                                        Text(month.label)
                                    }
                                }
                            }
                        } label: {
                            dobMenuLabel(
                                text: Self.months.first(where: { $0.val == birthMonth })?.label ?? "Month",
                                isPlaceholder: birthMonth.isEmpty,
                                isHighlighted: highlightDob && birthMonth.isEmpty
                            )
                        }
                        .frame(maxWidth: .infinity)

                        // Day Selector
                        Menu {
                            ForEach(1...daysInMonth, id: \.self) { day in
                                let formatted = String(format: "%02d", day)
                                Button {
                                    isUsernameFieldFocused = false
                                    birthDay = formatted
                                    ageError = ""
                                    if !birthMonth.isEmpty && !birthYear.isEmpty { highlightDob = false }
                                } label: {
                                    if birthDay == formatted {
                                        Label("\(day)", systemImage: "checkmark")
                                    } else {
                                        Text("\(day)")
                                    }
                                }
                            }
                        } label: {
                            dobMenuLabel(
                                text: Int(birthDay).map(String.init) ?? "Day",
                                isPlaceholder: birthDay.isEmpty,
                                isHighlighted: highlightDob && birthDay.isEmpty
                            )
                        }
                        .frame(width: 82)

                        // Year Selector
                        Menu {
                            ForEach(Self.years, id: \.self) { year in
                                Button {
                                    isUsernameFieldFocused = false
                                    birthYear = year
                                    ageError = ""
                                    clampBirthDay()
                                    if !birthMonth.isEmpty && !birthDay.isEmpty { highlightDob = false }
                                } label: {
                                    if birthYear == year {
                                        Label(year, systemImage: "checkmark")
                                    } else {
                                        Text(year)
                                    }
                                }
                            }
                        } label: {
                            dobMenuLabel(
                                text: birthYear.isEmpty ? "Year" : birthYear,
                                isPlaceholder: birthYear.isEmpty,
                                isHighlighted: highlightDob && birthYear.isEmpty
                            )
                        }
                        .frame(width: 96)
                    }
                    .padding(.horizontal)

                    Text(ageError.isEmpty ? "Date of birth (Must be 13 or older)" : ageError)
                        .font(.system(size: 14))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundColor(ageError.isEmpty ? .gray : errorColor)
                        .padding(.bottom, 12)
                        .padding(.horizontal)
                }

                Button(action: handleNextClick) {
                    Group {
                        if isLoading {
                            HStack(spacing: 10) {
                                Text("Creating")
                                ProgressView()
                                    .tint(.white.opacity(0.7))
                                    .frame(width: 24, height: 24)
                            }
                        } else {
                            Text("Next")
                        }
                    }
                    .font(.title2.weight(isLoading ? .semibold : .regular))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(isFormReady ? primaryBorderColor : Color(red: 31/255, green: 41/255, blue: 55/255))
                    .foregroundColor(isFormReady ? .white : .gray)
                    .cornerRadius(5)
                    .padding(.horizontal)
                }
                .disabled(isLoading)
                .padding(.bottom, 18)

                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 22)
            .frame(maxWidth: .infinity, alignment: .top)
            .foregroundColor(.white)
        }
    }

    @ViewBuilder
    private func dobMenuLabel(text: String, isPlaceholder: Bool, isHighlighted: Bool) -> some View {
        HStack(spacing: 4) {
            Text(text)
                .font(.system(size: 16))
                .foregroundColor(isPlaceholder ? .gray : .white.opacity(0.85))
                .lineLimit(1)
            Spacer(minLength: 2)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.gray)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(Color(red: 17/255, green: 24/255, blue: 39/255))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(isHighlighted ? highlightColor : primaryBorderColor)
                .frame(height: 2.5)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.gray.opacity(0.25), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func clampBirthDay() {
        guard let dayInt = Int(birthDay), dayInt > daysInMonth else { return }
        birthDay = String(format: "%02d", daysInMonth)
    }

    private func getAge(from dobString: String) -> Int {
        let parts = dobString.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return 0 }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        guard let birthDate = Calendar.current.date(from: comps) else { return 0 }
        let today = Calendar.current.startOfDay(for: Date())
        return Calendar.current.dateComponents([.year], from: birthDate, to: today).year ?? 0
    }

    private func handleNextClick() {
        guard !isLoading else { return }
        isUsernameFieldFocused = false

        if !isFormReady {
            if username.trimmingCharacters(in: .whitespaces).isEmpty {
                highlightUsername = true
            }
            if dob.isEmpty {
                highlightDob = true
            }
            return
        }

        if getAge(from: dob) < 13 {
            ageError = "You must be at least 13 years old to register."
            return
        }

        ageError = ""
        Task {
            await nextButtonTapped()
        }
    }

    private func nextButtonTapped() async {
        isLoading = true

        let fdb = Firestore.firestore()
        let docRef = fdb.collection("user").document(username)

        do {
            let docSnap = try await docRef.getDocument()

            if docSnap.exists {
                usernameError = "This username is already taken."
                isLoading = false
                isUsernameFieldFocused = true
            } else {
                guard let userEmail = authViewModel.userSession?.email else {
                    usernameError = "An error occurred. Please try again."
                    isLoading = false
                    return
                }
                await handleUserRegistration(username: username, userEmail: userEmail)
            }
        } catch {
            usernameError = "Error: \(error.localizedDescription)"
            isLoading = false
        }
    }

    private func handleUserRegistration(username: String, userEmail: String) async {
        let fdb = Firestore.firestore()
        let db = Database.database().reference() // Realtime DB root

        let userRef = fdb.collection("user").document(username)
        let realtimeRef = db.child("user").child(username)

        // Data for Firestore
        let firestoreData: [String: Any] = [
            "registeredAt": Timestamp(date: Date()),
            "darkMode": true,
            "username": username,
            "email": userEmail,
            "dob": dob,
            "ageVerified": true
        ]

        // Data for Realtime Database
        let realtimeData: [String: Any] = [
            "followers": 0,
            "following": 0,
            "thoughts": 0,
            "registeredAt": Date().timeIntervalSince1970 * 1000
        ]

        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await userRef.setData(firestoreData)
                }
                group.addTask {
                    try await realtimeRef.setValue(realtimeData)
                }
                try await group.waitForAll()
            }

            await authViewModel.fetchUser()
        } catch {
            usernameError = "Registration failed. Please try again."
            isLoading = false
        }
    }
}

struct SetupView_Previews: PreviewProvider {
    static var previews: some View {
        SetupView()
            .environmentObject(AuthViewModel())
    }
}
