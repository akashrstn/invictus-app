import PhotosUI
import SwiftData
import SwiftUI
import UIKit

/// What the + menu offers, and how the sheet then opens.
enum CaptureStart: String, CaseIterable, Identifiable {
    case task, thought, image, eat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .task: return "Task"
        case .thought: return "Thought"
        case .image: return "Screenshot or photo"
        case .eat: return "What should I eat?"
        }
    }

    var symbol: String {
        switch self {
        case .task: return "checkmark.circle"
        case .thought: return "text.bubble"
        case .image: return "photo"
        case .eat: return "fork.knife"
        }
    }
}

/// The + sheet, live (N6 task 4; design pick 6B, write first): the type switch above the text,
/// the text area taking the sheet, Save at the foot. A task can take an area (without one it
/// waits in Ideas to sort); a screenshot or photo comes from the library or the camera.
/// A task can also go straight onto a day: he taps When, or types it ("call mum tomorrow 14:30"),
/// and Add puts it there and leaves the sheet ready for the next one.
/// Works during the 22:00 lock too: the + stays over the night screen.
struct CaptureSheet: View {
    /// What he chose in the + menu; nil (the Action button, Control Centre) opens on a thought.
    var start: CaptureStart?

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @Query private var blocks: [Block]
    @Query private var syncStates: [SyncState]
    @Query private var settings: [Setting]
    @Query private var dayRows: [DaySetting]

    @State private var kind: CaptureKind = .thought
    @State private var draft = WhenDraft(now: AppClock.now())
    /// Something went onto a day from this sheet, so its toast shows here and Done is offered.
    @State private var hasAdded = false
    @State private var detent: PresentationDetent = .medium
    @State private var text = ""
    @State private var area: String?
    @State private var photo: PhotosPickerItem?
    /// What happened to a photo, while the sheet stays open.
    @State private var photoNote: String?
    /// The kind he last typed as in this sheet. Nil while only the picture choices have been open.
    @State private var textKind: CaptureKind?
    @State private var showingCamera = false
    @State private var loadingPhoto = false
    @State private var showingWhatToEat = false
    @FocusState private var textFocused: Bool

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    // N12: "What should I eat?" opens in place of the + sheet's form. Close closes the sheet: going
    // back to the form put the keyboard up over a screen he did not ask for (testers, 5 Dec).
    var body: some View {
        Group {
            if showingWhatToEat || start == .eat {
                WhatToEatSheet(meals: model.meals, onClose: { dismiss() })
            } else {
                form
            }
        }
        // A task opens the sheet fully: the When chips stay above the keyboard.
        .presentationDetents([.medium, .large], selection: $detent)
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                header
                // N12: the next planned meal, or what the Pantry can make.
                // The + menu has its own row for it.
                if start == nil {
                    Button("What should I eat?") { textFocused = false; showingWhatToEat = true }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("capture.whattoeat")
                }
                kindSwitch
                if let photoNote {
                    Text(photoNote)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("capture.photo.note")
                }
                if kind == .photo {
                    photoChoices
                } else {
                    textArea
                    if kind == .task {
                        if canPlace { whenSection }
                        areaChips
                    } else {
                        saveButton("Save", enabled: !trimmed.isEmpty)
                    }
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .scrollDismissesKeyboard(.interactively)
        // For a task the button stays above the keyboard, with where it lands.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if kind == .task { taskFoot }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
        .onAppear {
            switch start {
            case .task: kind = .task
            case .image: kind = .photo
            default: break
            }
            if kind != .photo {
                textFocused = true
                textKind = kind
            }
            if text.isEmpty { text = model.capture.unsent }
        }
        .onDisappear { model.capture.saveUnsent() }
        .onChange(of: text) { _, now in
            model.capture.unsent = now
            photoNote = nil
            readWords()
        }
        .task(id: text) {
            // A pause in the typing, not every letter, takes a half-typed time away again.
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { draft.settle(today: openDay, now: AppClock.now()) }
        }
        .onChange(of: kind) { _, now in
            if now != .photo { textKind = now }
            guard now == .task else { return }
            detent = .large
            readWords()
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            loadingPhoto = true
            photoNote = nil
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    loadingPhoto = false
                    photo = nil
                    photoAdded(data, fromCamera: false)
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { data in
                showingCamera = false
                if let data { photoAdded(data, fromCamera: true) }
            }
            .ignoresSafeArea()
        }
    }

    /// Closes the sheet, unless he has typed something too: a photo never takes his words with it.
    private func photoAdded(_ data: Data?, fromCamera: Bool) {
        guard let data, model.capture.addImage(data, fromCamera: fromCamera) else {
            say("That photo could not be opened. One that is only in iCloud needs a connection.")
            Haptics.play(.error)
            return
        }
        guard !trimmed.isEmpty, let typed = textKind else {
            dismiss()
            return
        }
        kind = typed
        say("Photo added. Your text is still here.")
    }

    private func say(_ line: String) {
        photoNote = line
        AccessibilityNotification.Announcement(line).post()
    }

    // MARK: - Onto a day

    /// Only a server with the planner's tasks can put one on a day; without it, or before pairing,
    /// the row is not there.
    private var canPlace: Bool {
        kind == .task && model.engine != nil && syncStates.first?.plannerTasksEnabled == true
    }

    /// The day he has open, as on Today: "today" and "tomorrow" are counted from it.
    private var openDay: String {
        let now = AppClock.now()
        let shown = OpenDay.shown(setting: settings.first { $0.key == OpenDay.settingKey }?.value,
                                  wake: dayRows.first { $0.day == DayKey.key(for: now) }?.wakeTime, now: now)
        // Up before the wake time he set, Today still shows the old day, which takes nothing more.
        return max(shown, DayKey.key(for: now))
    }

    /// When his morning starts on a day. 09:00 where no wake time is known.
    private var morning: QuickWhen.Morning {
        let book = DayTimes(rows: dayRows, settings: settings)
        return { book.wake($0) }
    }

    /// Where the task would land, in words, and whether Add can put it there.
    private struct Landing {
        let start: Date?
        let line: String
        var note: String? = nil
        var fits: Bool { start != nil }
    }

    private func landing() -> Landing? {
        guard canPlace, draft.when != .none else { return nil }
        let now = AppClock.now(), today = openDay
        let title = draft.title(for: text)
        guard let start = draft.when.start(minutes: draft.minutes, picked: draft.picked, blocks: blocks, today: today,
                                           now: now, morning: morning, timer: model.focus.timer) else {
            return Landing(start: nil, line: draft.when.noRoom(picked: draft.picked, today: today))
        }
        if title.utf16.count > CaptureSheet.longestTitle {
            return Landing(start: nil, line: "The name is over 200 letters. Shorten it, or choose No time.")
        }
        if QuickWhen.isOn(blocks, title: title, day: DayKey.key(for: start)) {
            return Landing(start: nil, line: "Already added to that day. Change the name a little to add it again.")
        }
        return Landing(start: start, line: QuickWhen.span(start, minutes: draft.minutes, today: today),
                       note: draft.when.moved(from: draft.picked, to: start, now: now))
    }

    /// The planner takes a title of up to 200 characters.
    private static let longestTitle = 200

    private func readWords() {
        guard kind == .task else { return }
        draft.typed(text, today: openDay, now: AppClock.now(), morning: morning)
    }

    private var whenSection: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            if draft.shortensTitle { readRow }
            WhenPicker(when: Binding(get: { draft.when },
                                     set: { draft.choose($0, today: openDay, now: AppClock.now()) }),
                       minutes: Binding(get: { draft.minutes }, set: { draft.choose(minutes: $0) }),
                       picked: Binding(get: { draft.picked }, set: { draft.choose(picked: $0) }))
        }
    }

    /// The words he typed became the time, so this says what is left of the task.
    private var readRow: some View {
        HStack(spacing: Tokens.Space.s3) {
            Text("Adds \u{201C}\(draft.title(for: text))\u{201D}")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("capture.words")
            Spacer(minLength: 0)
            Button("Keep as typed") { draft.keepAsTyped() }
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.ink)
                .buttonStyle(TextButtonStyle())
                .accessibilityIdentifier("capture.words.keep")
        }
    }

    private var taskFoot: some View {
        // The next free time moves on while the sheet is open.
        TimelineView(.everyMinute) { _ in
            taskFootContent(landing())
        }
    }

    private func taskFootContent(_ landing: Landing?) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            if let landing { landingLines(landing) }
            // Add has nothing to do until he types again, so the toast takes its place.
            if hasAdded, trimmed.isEmpty, let toast = model.undo.toast {
                ToastLine(text: toast.line, id: "capture.added", actionTitle: toast.canUndo ? "Undo" : nil, action: {
                    Haptics.play(.undo)
                    model.undo.undo()
                })
            } else {
                saveButton(landing == nil ? "Save" : "Add", enabled: !trimmed.isEmpty && landing?.fits != false)
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.paper)
    }

    private func landingLines(_ landing: Landing) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            Text(landing.line)
                .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("capture.when.line")
            if let note = landing.note {
                Text(note)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Onto the day, and ready for the next one: the sheet and the keyboard stay.
    private func addToDay() {
        // Half a time at the end of the text: show him what it comes to before anything is added.
        // And worked out again, as a minute may have gone by.
        let wasHeld = draft.isHeld
        draft.settle(today: openDay, now: AppClock.now())
        guard !wasHeld, let start = landing()?.start else {
            Haptics.play(.error)
            return
        }
        let title = draft.title(for: text)
        guard let added = model.addToDay(title: title, area: area, start: start, minutes: draft.minutes) else {
            Haptics.play(.error)
            return
        }
        Haptics.play(.drop)
        let app = model
        app.undo.show(QuickWhen.added(title, start: start, today: openDay), about: title) { app.engine?.takeBack(added) }
        hasAdded = true
        draft.added()
        text = ""
        area = nil
        textFocused = true
    }

    // MARK: - Pieces

    private var header: some View {
        HStack {
            Text("Add")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.capture")
            Spacer(minLength: 0)
            if hasAdded {
                Button("Done") { dismiss() }
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .buttonStyle(TextButtonStyle())
                    .accessibilityIdentifier("capture.done")
            }
        }
    }

    private func saveButton(_ title: String, enabled: Bool) -> some View {
        Button(title, action: save)
            .buttonStyle(PillButtonStyle())
            .disabled(!enabled)
            .accessibilityIdentifier("capture.save")
    }

    private var kindSwitch: some View {
        // At the largest text sizes three in a row leaves no room for the words.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s1))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s1))
        return layout {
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
        // Shorter for a task, so the chips fit above the keyboard.
        .frame(maxWidth: .infinity, minHeight: kind == .task ? 96 : 160)
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
            .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
    }

    private var areaChips: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(areaTitle)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.muted)
            if typeSize.isAccessibilitySize {
                let half = GridItem(.flexible(), spacing: Tokens.Space.s2)
                LazyVGrid(columns: [half, half], spacing: Tokens.Space.s2) {
                    ForEach(SmallTaskRules.areas, id: \.self) { areaChip($0) }
                }
            } else {
                HStack(spacing: Tokens.Space.s2) {
                    ForEach(SmallTaskRules.areas, id: \.self) { areaChip($0) }
                }
            }
        }
    }

    private func areaChip(_ name: String) -> some View {
        let selected = area == name
        return Button {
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

    /// With a time it goes to the to-do list either way; without one the area decides.
    private var areaTitle: String {
        if canPlace, draft.when != .none { return "Area (optional)" }
        return area == nil ? "Area (or leave it in Ideas to sort)" : "Area"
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
        .card(fill: palette.paper3)
        .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card))
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        if canPlace, draft.when != .none {
            addToDay()
            return
        }
        model.capture.add(kind: kind, text: trimmed, area: kind == .task ? area : nil)
        model.capture.unsent = ""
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
