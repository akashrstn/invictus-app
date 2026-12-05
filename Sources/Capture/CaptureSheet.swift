import PhotosUI
import SwiftUI
import UIKit

/// The + sheet, live (N6 task 4; design pick 6B, write first): the type switch above the text,
/// the text area taking the sheet, Save at the foot. A task can take an area (without one it
/// waits in the review inbox); a screenshot or photo comes from the library or the camera.
/// Works during the 22:00 lock too: the + stays over the night screen.
struct CaptureSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var kind: CaptureKind = .thought
    @State private var text = ""
    @State private var area: String?
    @State private var photo: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var loadingPhoto = false
    @State private var showingWhatToEat = false
    @FocusState private var textFocused: Bool

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    // N12: "What should I eat?" opens in place of the + sheet's form. Close closes the sheet: going
    // back to the form put the keyboard up over a screen he did not ask for (testers, 5 Dec).
    var body: some View {
        if showingWhatToEat {
            WhatToEatSheet(meals: model.meals, onClose: { dismiss() })
        } else {
            form
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                Text("Add")
                    .scaledDisplay(Tokens.Text.xl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.capture")
                // N12: the next planned meal, or what the Pantry can make.
                Button("What should I eat?") { textFocused = false; showingWhatToEat = true }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("capture.whattoeat")
                kindSwitch
                if kind == .photo {
                    photoChoices
                } else {
                    textArea
                    if kind == .task { areaChips }
                    Button("Save", action: save)
                        .buttonStyle(PillButtonStyle())
                        .disabled(trimmed.isEmpty)
                        .accessibilityIdentifier("capture.save")
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
        .onAppear { textFocused = true }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            loadingPhoto = true
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    loadingPhoto = false
                    photo = nil
                    if let data {
                        model.capture.addImage(data, fromCamera: false)
                        dismiss()
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { data in
                showingCamera = false
                if let data {
                    model.capture.addImage(data, fromCamera: true)
                    dismiss()
                }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - Pieces

    private var kindSwitch: some View {
        HStack(spacing: Tokens.Space.s1) {
            ForEach(CaptureKind.allCases) { item in
                let selected = item == kind
                Button {
                    kind = item
                    if item != .photo { textFocused = true }
                } label: {
                    HStack(spacing: Tokens.Space.s1) {
                        Image(systemName: item.symbol)
                        Text(item == .photo ? "Image" : item.title)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(selected ? palette.buttonInk : palette.ink)
                    .padding(.horizontal, Tokens.Space.s3)
                    .frame(minHeight: Tokens.Size.target)
                    .background(Capsule().fill(selected ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("capture.kind.\(item.rawValue)")
            }
        }
    }

    private var textArea: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2)
            if text.isEmpty {
                Text(kind == .task ? "What needs doing?" : "What's on your mind? A link works too.")
                    .scaledFont(Tokens.Text.lg)
                    .foregroundStyle(palette.muted)
                    .padding(Tokens.Space.s4)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .scaledFont(Tokens.Text.lg)
                .foregroundStyle(palette.ink)
                .scrollContentBackground(.hidden)
                .focused($textFocused)
                .padding(Tokens.Space.s3)
                .accessibilityLabel(kind == .task ? "Task" : "Thought")
                .accessibilityIdentifier("capture.text")
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
            .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
    }

    private var areaChips: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(area == nil ? "Area (or leave it for the review inbox)" : "Area")
                .scaledFont(Tokens.Text.sm, weight: .bold)
                .foregroundStyle(palette.muted)
            HStack(spacing: Tokens.Space.s2) {
                ForEach(SmallTaskRules.areas, id: \.self) { name in
                    let selected = area == name
                    Button {
                        area = selected ? nil : name
                    } label: {
                        Text(name)
                            .scaledFont(Tokens.Text.sm, weight: .semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(selected ? palette.buttonInk : palette.ink)
                            .padding(.horizontal, Tokens.Space.s2)
                            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                            .background(Capsule().fill(selected ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("capture.area.\(name)")
                }
            }
        }
    }

    private var photoChoices: some View {
        VStack(spacing: Tokens.Space.s3) {
            PhotosPicker(selection: $photo, matching: .images) {
                choiceLabel("Choose a screenshot or photo", symbol: "photo.on.rectangle")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("capture.pick")
            if CameraPicker.isAvailable {
                Button { showingCamera = true } label: {
                    choiceLabel("Take a photo", symbol: "camera")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("capture.camera")
            }
            if loadingPhoto {
                ProgressView()
                    .accessibilityIdentifier("capture.loading")
            }
            Text("Text on a screenshot is read on the phone, so a shift or a date can be filed at once.")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
        }
    }

    private func choiceLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: Tokens.Space.s3) {
            Image(systemName: symbol)
                .frame(width: 24)
            Text(title)
            Spacer(minLength: 0)
        }
        .scaledFont(Tokens.Text.md, weight: .semibold)
        .foregroundStyle(palette.ink)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.control)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper3))
        .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card))
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        model.capture.add(kind: kind, text: trimmed, area: kind == .task ? area : nil)
        dismiss()
    }
}

/// The camera, for "Take a photo". Hands back the photo's JPEG, or nil when cancelled.
struct CameraPicker: UIViewControllerRepresentable {
    let onDone: (Data?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (Data?) -> Void
        init(onDone: @escaping (Data?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            onDone(image?.jpegData(compressionQuality: 0.9))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onDone(nil)
        }
    }
}
