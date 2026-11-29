import SwiftUI

/// Tap the avatar: edit your name, see the fridge crew, share the invite code.
struct ProfileSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// The fridge whose trash button was tapped, waiting for confirmation.
    @State private var leaving: Fridge?
    @State private var joinCode = ""
    @State private var busy = false
    @State private var fridgeError: String?
    @State private var confirmDelete = false
    @State private var deleteError: String?
    @State private var previewOnboarding = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("EDIT YOUR FRIDGE CREW").eyebrowStyle()
                        Spacer()
                        Button {
                            save()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(Palette.card))
                                .overlay(Circle().stroke(Palette.ink, lineWidth: 2))
                        }
                        .accessibilityLabel("Close")
                        .tutorialTarget(.profileClose)
                    }
    
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(text: "Your name")
                        TextField("Your name", text: $name)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .onSubmit(save)
                            .fieldStyle()
                    }
    
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(text: "Fridge crew")
                        if store.roommates.isEmpty {
                            Text("Just you for now. Send the code below to add roommates.")
                                .font(AppFont.rounded(13, .semibold))
                                .foregroundStyle(Palette.muted)
                        }
                        ForEach(store.roommates) { roommate in
                            HStack(spacing: 10) {
                                Text(String(roommate.name.prefix(1)).uppercased())
                                    .font(AppFont.rounded(12, .black))
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(Palette.roommate))
                                    .overlay(Circle().stroke(Palette.ink, lineWidth: 1.5))
                                Text(roommate.name).font(AppFont.rounded(15, .heavy))
                            }
                        }
                    }
    
                    if let code = store.fridge?.inviteCode {
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel(text: "Invite code")
                            InviteCodeCard(code: code)
                        }
                        .tutorialTarget(.profileInvite)
                    }
    
                    fridgesSection
                        .tutorialTarget(.profileFridges)
    
                    Button {
                        save()
                        dismiss()
                        store.replayTutorial()
                    } label: {
                        Label("Show app tutorial", systemImage: "questionmark.circle")
                    }
                    .buttonStyle(SecondaryButtonStyle(fill: Palette.mint))

                    #if DEBUG
                    // Only in builds run from Xcode, not TestFlight: look at the new-user screens again.
                    Button {
                        save()
                        previewOnboarding = true
                    } label: {
                        Label("Preview welcome screens", systemImage: "sparkles")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    #endif

                    Button("Delete my account and data") { confirmDelete = true }
                        .font(AppFont.rounded(12, .bold))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity)

                    if let deleteError {
                        Text(deleteError)
                            .font(AppFont.rounded(12, .bold))
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(22)
                .foregroundStyle(Palette.ink)
            }
            .guideAutoScroll(proxy)
        }
        .background(LinearGradient(colors: [Color(hex: 0xDFF1E9), Palette.cream], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .onAppear { name = store.userName }
        .task { await store.loadMyFridges() }
        .guideHost(.profile)
        .disabled(busy)
        .confirmationDialog(
            leavingTitle,
            isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
            titleVisibility: .visible,
            presenting: leaving
        ) { item in
            Button(isShared(item) ? "Leave" : "Delete", role: .destructive) {
                let isLast = store.fridgeIds.count <= 1
                if isLast { dismiss() }
                Task { await store.leaveFridge(item.id) }
            }
        } message: { item in
            Text(leavingMessage(item))
        }
        .fullScreenCover(isPresented: $previewOnboarding) {
            OnboardingView(onPreviewClose: { previewOnboarding = false })
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { deleteAccount() }
        } message: {
            Text("Your food is removed from every fridge and you leave all your fridges. Messages you already sent stay in the chat. This can't be undone.")
        }
    }

    // MARK: Fridges

    /// Every fridge I belong to: switch between them, join another, or start a new one.
    /// Joining no longer replaces the fridge you already have.
    private var fridgesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(text: "Your fridges")
            ForEach(store.myFridges, id: \.id) { item in
                let isCurrent = item.id == store.currentFridgeId
                // Green = the fridge on screen. Tap a row to switch; trash to leave or delete it.
                HStack(spacing: 0) {
                    Button {
                        guard !isCurrent else { return }
                        Task { await store.switchFridge(to: item.id) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "refrigerator")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Palette.fridgeBlue))
                            Text(item.displayName(for: store.uid))
                                .font(AppFont.rounded(14, .heavy))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 10)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button { leaving = item } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.danger)
                            .frame(width: 44, height: 46)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isShared(item) ? "Leave this fridge" : "Delete this fridge")
                }
                .foregroundStyle(Palette.ink)
                .background(RoundedRectangle(cornerRadius: 12).fill(isCurrent ? Palette.mint : .white))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(isCurrent ? Color(hex: 0x3D896D) : Palette.lightBorder, lineWidth: 1.5))
            }

            HStack(spacing: 8) {
                TextField("Invite code", text: $joinCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .fieldStyle()
                Button("Join") { join() }
                    .buttonStyle(SecondaryButtonStyle(fill: Palette.mint))
                    .frame(width: 90)
                    .disabled(joinCode.trimmingCharacters(in: .whitespaces).count < 6)
            }
            .padding(.top, 4)

            Button {
                run { try await store.createFridge(name: store.userName) }
            } label: {
                Label("Start a new fridge", systemImage: "plus")
            }
            .buttonStyle(SecondaryButtonStyle())

            if let fridgeError {
                Text(fridgeError)
                    .font(AppFont.rounded(12, .bold))
                    .foregroundStyle(Palette.danger)
            }
        }
    }

    private func isShared(_ item: Fridge) -> Bool {
        item.memberIds.contains { $0 != store.uid }
    }

    private var leavingTitle: String {
        guard let leaving else { return "" }
        return isShared(leaving) ? "Leave this fridge?" : "Delete this fridge?"
    }

    private func leavingMessage(_ item: Fridge) -> String {
        let others = item.memberIds.filter { $0 != store.uid }.map { item.memberNames[$0] ?? "Roommate" }
        var text = others.isEmpty
            ? "The fridge, its food and its chat will be deleted. This can't be undone."
            : "\(ListFormatter.localizedString(byJoining: others)) will keep the fridge and its food."
        if store.fridgeIds.count <= 1 {
            text += " It's your only fridge, so you'll start or join a new one next."
        }
        return text
    }

    private func join() {
        let code = joinCode
        run {
            try await store.joinFridge(name: store.userName, code: code)
            joinCode = ""
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        fridgeError = nil
        busy = true
        Task {
            do { try await work() } catch { fridgeError = AppStore.friendly(error) }
            await store.loadMyFridges()
            busy = false
        }
    }

    private func deleteAccount() {
        deleteError = nil
        busy = true
        Task {
            do {
                try await store.deleteAccount()
            } catch {
                deleteError = AppStore.friendly(error)
                busy = false
            }
        }
    }

    private func save() {
        guard name.trimmingCharacters(in: .whitespaces) != store.userName else { return }
        Task { await store.updateName(name) }
    }
}
