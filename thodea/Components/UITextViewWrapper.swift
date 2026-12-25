//
//  UITextViewWrapper.swift
//  thodea
//
//  Created by Nikolay Pevnev on 12/24/24.
//

import SwiftUI
import UIKit

fileprivate struct UITextViewWrapper: UIViewRepresentable {
    typealias UIViewType = UITextView

    static let fontSize: CGFloat = 20 // Matches Next.js text-lg
    static let verticalInset: CGFloat = 8
    static var minHeight: CGFloat {
        ceil(UIFont.systemFont(ofSize: fontSize).lineHeight) + verticalInset * 2
    }
    static var maxHeight: CGFloat {
        ceil(UIFont.systemFont(ofSize: fontSize).lineHeight * 12) + verticalInset * 2 // Matches Next.js maxRows={12}
    }

    @Binding var text: String
    @Binding var calculatedHeight: CGFloat
    var focusTrigger: UUID? = nil
    var onDone: (() -> Void)?

    func makeUIView(context: UIViewRepresentableContext<UITextViewWrapper>) -> UITextView {
        let textField = UITextView()
        textField.delegate = context.coordinator

        textField.isEditable = true
        textField.font = UIFont.systemFont(ofSize: Self.fontSize)
        textField.isSelectable = true
        textField.isUserInteractionEnabled = true
        textField.isScrollEnabled = true
        textField.backgroundColor = UIColor.clear
        textField.textColor = UIColor(red: 229/255, green: 231/255, blue: 235/255, alpha: 1.0)
        textField.clipsToBounds = true
        textField.textContainer.lineFragmentPadding = 0
        textField.textContainerInset = UIEdgeInsets(top: Self.verticalInset, left: 0, bottom: Self.verticalInset, right: 0)
        textField.contentInset = .zero
        if nil != onDone {
            textField.returnKeyType = .done
        }

        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return textField
    }

    func updateUIView(_ uiView: UITextView, context: UIViewRepresentableContext<UITextViewWrapper>) {
        if uiView.text != self.text {
            if uiView.markedTextRange != nil {
                uiView.unmarkText()
            }
            uiView.text = self.text
            context.coordinator.syncTextCheckingState(for: uiView)
            UITextViewWrapper.recalculateHeight(view: uiView, result: $calculatedHeight)
        }
        if let focusTrigger, context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            if uiView.window != nil {
                uiView.becomeFirstResponder()
            }
        }
    }

    fileprivate static func recalculateHeight(view: UIView, result: Binding<CGFloat>) {
        guard view.frame.size.width > 0 else { return }
        let newSize = view.sizeThatFits(CGSize(width: view.frame.size.width, height: CGFloat.greatestFiniteMagnitude))
        let clamped = max(minHeight, min(ceil(newSize.height), maxHeight))
        if abs(result.wrappedValue - clamped) > 0.5 {
            DispatchQueue.main.async {
                result.wrappedValue = clamped
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        return Coordinator(text: $text, height: $calculatedHeight, onDone: onDone)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        var calculatedHeight: Binding<CGFloat>
        var onDone: (() -> Void)?
        var lastFocusTrigger: UUID?
        private var isMentionMode = false

        init(text: Binding<String>, height: Binding<CGFloat>, onDone: (() -> Void)? = nil) {
            self.text = text
            self.calculatedHeight = height
            self.onDone = onDone
        }

        func textViewDidChange(_ uiView: UITextView) {
            if uiView.text.count > 750 {
                uiView.text = String(uiView.text.prefix(750))
            }

            syncTextCheckingState(for: uiView)
            text.wrappedValue = uiView.text
            UITextViewWrapper.recalculateHeight(view: uiView, result: calculatedHeight)
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if let onDone = self.onDone, text == "\n" {
                textView.resignFirstResponder()
                onDone()
                return false
            }

            // Turn off word check immediately as "@" is typed (before the next character)
            if text == "@" {
                setMentionMode(true, on: textView)
            } else if text.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
                setMentionMode(false, on: textView)
            }

            return true
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            syncTextCheckingState(for: textView)
        }

        func syncTextCheckingState(for textView: UITextView) {
            setMentionMode(isCursorInMentionWord(textView), on: textView)
        }

        private func isCursorInMentionWord(_ textView: UITextView) -> Bool {
            let nsText = (textView.text ?? "") as NSString
            let cursor = max(0, min(textView.selectedRange.location, nsText.length))
            var start = cursor
            while start > 0 {
                let codeUnit = nsText.character(at: start - 1)
                if let scalar = UnicodeScalar(codeUnit), CharacterSet.whitespacesAndNewlines.contains(scalar) {
                    break
                }
                start -= 1
            }
            guard cursor > start else { return false }
            return nsText.character(at: start) == 64 // '@'
        }

        private func setMentionMode(_ enabled: Bool, on textView: UITextView) {
            guard enabled != isMentionMode else { return }
            isMentionMode = enabled

            if enabled {
                if textView.markedTextRange != nil {
                    textView.unmarkText()
                }
                textView.autocorrectionType = .no
                textView.spellCheckingType = .no
                textView.autocapitalizationType = .none
                if #available(iOS 17.0, *) {
                    textView.inlinePredictionType = .no
                }
            } else {
                textView.autocorrectionType = .default
                textView.spellCheckingType = .default
                textView.autocapitalizationType = .sentences
                if #available(iOS 17.0, *) {
                    textView.inlinePredictionType = .default
                }
            }
            textView.reloadInputViews()
        }
    }
}

struct MultilineTextField: View {
    private var placeholder: String
    private var focusTrigger: UUID?
    private var onCommit: (() -> Void)?

    @Binding private var text: String
    @State private var dynamicHeight: CGFloat = UITextViewWrapper.minHeight

    init(_ placeholder: String = "", text: Binding<String>, focusTrigger: UUID? = nil, onCommit: (() -> Void)? = nil) {
        self.placeholder = placeholder
        self.focusTrigger = focusTrigger
        self.onCommit = onCommit
        self._text = text
    }

    var body: some View {
        UITextViewWrapper(text: $text, calculatedHeight: $dynamicHeight, focusTrigger: focusTrigger, onDone: onCommit)
            .frame(minHeight: dynamicHeight, maxHeight: dynamicHeight)
            .overlay(
                VStack {
                    Spacer()
                    Rectangle()
                        .fill(Color(red: 30/255, green: 58/255, blue: 138/255))
                        .frame(height: 2)
                }
            )
            .background(placeholderView, alignment: .topLeading)
    }

    var placeholderView: some View {
        Group {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: UITextViewWrapper.fontSize))
                    .foregroundColor(.gray)
                    .padding(.leading, 0)
                    .padding(.top, UITextViewWrapper.verticalInset)
                    .allowsHitTesting(false)
            }
        }
    }
}

#if DEBUG
struct MultilineTextField_Previews: PreviewProvider {
    static var test: String = ""
    static var testBinding = Binding<String>(get: { test }, set: { test = $0 })

    static var previews: some View {
        VStack(alignment: .leading) {
            Text("Description:")
            MultilineTextField("Thought", text: testBinding, onCommit: {
                print("Final text: \(test)")
            })
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black))
            Text("Something static here...")
            Spacer()
        }
        .padding()
    }
}
#endif
