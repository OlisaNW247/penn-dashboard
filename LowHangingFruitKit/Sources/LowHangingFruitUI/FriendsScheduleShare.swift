import SwiftUI
import LowHangingFruitKit
import CoreTransferable
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

// The shareable schedule card (friends growth, 2026-12-19): the wordmark, the
// term, the student's class codes as coloured chips and one line, as a 9:16
// picture for a story or a group chat. Only codes: no names, times, rooms or
// difficulty, because the picture leaves the phone. The layout model is
// `FriendsScheduleCard` (Kit, pure); this file only draws it and hands the
// picture to the share sheet.

/// The card, laid out for 360 x 640 points. Rendered at scale 3 it is the
/// 1080 x 1920 story size. Light colours on purpose: the picture is read in
/// somebody else's app, whatever the student's appearance is.
struct FriendsScheduleCardView: View {
    let model: FriendsScheduleCard

    var body: some View {
        VStack(spacing: 0) {
            Text("Smooth")
                .font(.lhfWordmark(40))
                .foregroundStyle(Color.smoothInk)
                .padding(.top, 72)
            Spacer(minLength: 24)
            Text(model.termLabel)
                .font(.lhfSerif(44))
                .foregroundStyle(Color.smoothInk)
            VStack(spacing: 12) {
                ForEach(rows.indices, id: \.self) { index in
                    HStack(spacing: 12) {
                        ForEach(rows[index], id: \.self) { code in chip(code) }
                    }
                }
            }
            .padding(.top, 28)
            .padding(.horizontal, 24)
            Spacer(minLength: 24)
            Text(FriendsCopy.scheduleTagline)
                .font(.lhfSans(15, weight: .semibold))
                .foregroundStyle(Color.smoothMuted)
                .multilineTextAlignment(.center)
                .padding(.bottom, 72)
        }
        .frame(width: 360, height: 640)
        .background(Color.smoothPaper)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
    }

    /// Two chips to a row, so eight codes stay inside the width.
    private var rows: [[String]] {
        stride(from: 0, to: model.codes.count, by: 2).map { Array(model.codes[$0..<min($0 + 2, model.codes.count)]) }
    }

    private func chip(_ code: String) -> some View {
        Text(code)
            .font(.lhfCourseCode(15))
            .foregroundStyle(courseAccentInk(for: code))
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(courseAccent(for: code).opacity(0.35), in: Capsule())
    }
}

#if os(iOS)
/// The picture as a `Transferable`: PNG data, cut once off the main actor's
/// render. A struct of `Data` so `ShareLink` can hold it.
struct FriendsScheduleImage: Transferable, Equatable {
    let png: Data
    let message: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
    }

    /// Draws the card with `ImageRenderer`; nil when there is nothing to draw
    /// or the renderer gives no image.
    @MainActor
    static func render(_ model: FriendsScheduleCard, message: String) -> FriendsScheduleImage? {
        guard !model.isEmpty else { return nil }
        let renderer = ImageRenderer(content: FriendsScheduleCardView(model: model))
        renderer.scale = 3
        guard let png = renderer.uiImage?.pngData() else { return nil }
        return FriendsScheduleImage(png: png, message: message)
    }
}

/// "share schedule": renders in a `.task` (never in `body`) and shows nothing
/// until the picture exists, so a tap always opens the share sheet.
struct FriendsScheduleShareButton<Label: View>: View {
    @EnvironmentObject private var state: AppState
    let termCode: String
    let codes: [String]
    @ViewBuilder let label: () -> Label

    @State private var image: FriendsScheduleImage?

    private struct Input: Hashable { let termCode: String; let codes: [String]; let hidden: [String] }

    var body: some View {
        Group {
            if state.friendsAvailable, let image {
                ShareLink(item: image, message: Text(image.message),
                          preview: SharePreview(FriendsCopy.shareSchedule)) {
                    label()
                }
            }
        }
        .task(id: Input(termCode: termCode, codes: codes, hidden: state.friendsSetup.hiddenCourses)) {
            guard state.friendsAvailable else { image = nil; return }
            let model = FriendsScheduleCard.model(term: termCode, codes: codes, hidden: state.friendsSetup.hiddenCourses)
            let link = state.friendsInviteLink(code: nil)
            image = FriendsScheduleImage.render(model, message: FriendsCopy.scheduleMessage(link: link))
        }
    }
}
#else
/// The Mac has no story to share: the same call sites draw nothing.
struct FriendsScheduleShareButton<Label: View>: View {
    let termCode: String
    let codes: [String]
    @ViewBuilder let label: () -> Label

    var body: some View { EmptyView() }
}
#endif
