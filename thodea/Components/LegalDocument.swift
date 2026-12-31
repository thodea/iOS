//
//  LegalDocument.swift
//  thodea
//
//  Created by Nikolay Pevnev on 12/30/26.
//


//
//  LegalDocumentView.swift
//  thodea
//

import SwiftUI

enum LegalDocument: String, Identifiable {
    case terms
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms: "Terms of Use"
        case .privacy: "Privacy Policy"
        }
    }

    var effectiveDate: String {
        switch self {
        case .terms: "Effective November 9, 2026."
        case .privacy: "Effective November 8, 2020."
        }
    }

    var sections: [LegalSection] {
        switch self {
        case .terms: LegalDocumentContent.terms
        case .privacy: LegalDocumentContent.privacy
        }
    }
}

struct LegalSection {
    let heading: String?
    let isSubheading: Bool
    let paragraphs: [String]

    init(heading: String? = nil, isSubheading: Bool = false, paragraphs: [String]) {
        self.heading = heading
        self.isSubheading = isSubheading
        self.paragraphs = paragraphs
    }
}

struct LegalDocumentView: View {
    @State private var currentDocument: LegalDocument
    @State private var webURLToPresent: URL?
    @Environment(\.dismiss) private var dismiss

    init(document: LegalDocument) {
        _currentDocument = State(initialValue: document)
    }

    private let backgroundColor = Color(red: 17/255, green: 24/255, blue: 39/255)

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Color.clear
                            .frame(height: 0)
                            .id("top")

                        Text(currentDocument.effectiveDate)
                            .font(.subheadline)
                            .foregroundStyle(.gray)

                        ForEach(Array(currentDocument.sections.enumerated()), id: \.offset) { _, section in
                            VStack(alignment: .leading, spacing: 10) {
                                if let heading = section.heading {
                                    Text(heading)
                                        .font(section.isSubheading ? .headline : .title3.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.top, section.isSubheading ? 2 : 6)
                                }

                                ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                                    Text(formattedMarkdown(paragraph))
                                        .font(.body)
                                        .foregroundStyle(.white.opacity(0.85))
                                        .tint(.blue)
                                        .lineSpacing(4)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .background(backgroundColor)
                .navigationTitle(currentDocument.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbarBackground(backgroundColor, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        .accessibilityLabel("Close")
                    }
                }
                .environment(\.openURL, OpenURLAction { url in
                    switch url.absoluteString {
                    case "https://thodea.com/policy/privacy":
                        currentDocument = .privacy
                        withAnimation { proxy.scrollTo("top", anchor: .top) }
                        return .handled
                    case "https://thodea.com/policy/terms":
                        currentDocument = .terms
                        withAnimation { proxy.scrollTo("top", anchor: .top) }
                        return .handled
                    default:
                        if url.scheme?.lowercased() == "http" || url.scheme?.lowercased() == "https" {
                            webURLToPresent = url
                            return .handled
                        }
                        return .systemAction // Keeps mailto:team@thodea.com opening Mail safely
                    }
                })
                .sheet(item: $webURLToPresent) { url in
                    FullScreenModalView(url: url)
                }
            }
        }
    }


    private func formattedMarkdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
