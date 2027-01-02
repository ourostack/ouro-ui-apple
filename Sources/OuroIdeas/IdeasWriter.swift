import OuroHX
import PhotosUI
import SwiftUI

/// The paper at the top of the board, and the line under it that says who sees what's sent.
struct IdeasWriter: View {
    @Bindable var ideas: Ideas
    enum Part { case words, picture }
    @FocusState private var part: Part?
    /// The person is choosing a picture, which takes the keyboard away from the paper.
    @State private var isPicking = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: IdeasPaper.clearance) {
            VStack(alignment: .leading, spacing: 12) {
                field
                Group {
                    if typeSize >= .xxLarge {
                        VStack(alignment: .leading, spacing: 4) { picture; send }
                    } else {
                        HStack { picture; Spacer(minLength: 8); send }
                    }
                }
                // The paper is pale in dark mode too, so what's on it is drawn for light.
                .environment(\.colorScheme, .light)
            }
            .padding(16)
            .ideasPaper()
            .disabled(ideas.isSending)
            if let problem = ideas.problem(of: .send) { IdeasProblem(text: problem) }
            if !ideas.draft.isEmpty || ideas.isRewording {
                Text(ideas.isRewording ? "This replaces what you sent." : ideas.beforeSend)
                    .font(.footnote)
                    .ideasQuiet()
                    .fixedSize(horizontal: false, vertical: true)
                    .ouroTransition(.opacity)
            }
        }
        .ouroAnimation(.base, value: ideas.draft.isEmpty)
        .task(id: part != nil || isPicking) {
            guard part == nil, !isPicking else { return ideas.takePaper() }
            // Going from the words to the picture and back isn't leaving.
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            ideas.leavePaper()
        }
        .onDisappear { ideas.leavePaper() }
    }

    private var field: some View {
        TextField("Your idea", text: $ideas.draft, prompt: Text(verbatim: ""), axis: .vertical)
            .textFieldStyle(.plain)
            .labelsHidden()
            .lineLimit(2...8)
            .font(IdeasPaper.writing)
            .foregroundStyle(IdeasPaper.ink)
            .tint(IdeasPaper.pin)
            .focused($part, equals: .words)
            .accessibilityLabel("Your idea")
            .background(alignment: .topLeading) {
                if ideas.draft.isEmpty { IdeasQuestion(questions: ideas.words.questions, isStill: part == .words) }
            }
    }

    @ViewBuilder private var picture: some View {
        // New words replace old ones, and the picture sent with them stays as it was.
        if !ideas.isRewording { IdeasPhotoButton(ideas: ideas, isPicking: $isPicking, part: $part) }
    }

    private var send: some View {
        OuroButton("Send", systemImage: "arrow.up", loading: ideas.isSending, loadingLabel: "Sending") {
            part = nil
            Task { await ideas.send() }
        }
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!ideas.canSend && !ideas.isSending)
    }
}

/// A real question on the empty paper, a new one every few seconds until the person starts. VoiceOver reads the
/// field's name, so the changing question never interrupts it.
private struct IdeasQuestion: View {
    let questions: [String]
    let isStill: Bool
    @State private var index = 0
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if questions.indices.contains(index) {
                Text(questions[index])
                    .font(IdeasPaper.writing)
                    .foregroundStyle(IdeasPaper.question(contrast))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .id(index)
                    .transition(.opacity)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: isStill) {
            guard !isStill, !reduceMotion, questions.count > 1 else { return }
            while (try? await Task.sleep(for: .seconds(4.5))) != nil {
                withOuroAnimation(.slow, reduceMotion: reduceMotion) { index = (index + 1) % questions.count }
            }
        }
    }
}

private struct IdeasPhotoButton: View {
    let ideas: Ideas
    @Binding var isPicking: Bool
    let part: FocusState<IdeasWriter.Part?>.Binding
    @State private var chosen: PhotosPickerItem?
    /// The paper the picture is being picked for.
    @State private var paper: UUID?
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if ideas.photo == nil {
                Button {
                    paper = ideas.paper.key
                    isPicking = true
                } label: {
                    HStack(spacing: 10) { Image(systemName: "photo.badge.plus").accessibilityHidden(true); Text("Add a picture") }.frame(minHeight: 44).contentShape(.rect)
                }
                .focused(part, equals: .picture)
            } else {
                Button {
                    ideas.photo = nil
                    if part.wrappedValue == nil { ideas.leavePaper() }
                } label: {
                    HStack(spacing: 10) { Image(systemName: "xmark").accessibilityHidden(true); Text("Take the picture off") }.frame(minHeight: 44).contentShape(.rect)
                }
                .focused(part, equals: .picture)
                Text("Added. Only we see it.").font(.footnote)
            }
            if ideas.paper.pictureFailed { Text("That picture didn't open. Try another.").font(.footnote) }
        }
        .buttonStyle(.plain)
        .font(.subheadline)
        // It sits on the paper, which is the same in light and dark.
        .foregroundStyle(IdeasPaper.question(contrast))
        .photosPicker(isPresented: $isPicking, selection: $chosen, matching: .images)
        .onChange(of: chosen) {
            guard let chosen, let paper else { return }
            self.chosen = nil
            ideas.addPicture(to: paper) {
                (try? await chosen.loadTransferable(type: Data.self)).flatMap { IdeasPictures.plain($0) }
            }
        }
    }
}
