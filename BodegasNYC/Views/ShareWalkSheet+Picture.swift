import LinkPresentation
import SwiftUI
import UIKit

/// The form's preview (#177 DS4): the picture itself, 4:5, 12 pt radius, on
/// `secondarySystemBackground`. While a picture is made the last one shows
/// at 40% under a spinner and "Making the picture…"; a failure shows its
/// line and Retry instead; with no blocks or too many there is no picture.
/// VoiceOver reads the picture as one image, "Map of the walk you're
/// sharing.", valued with the dates, counts, distance and estimate status.
struct ShareWalkPicturePanel: View {
    let form: ShareWalkForm
    let retry: () -> Void

    var body: some View {
        let phase = form.phase
        ZStack {
            Color(.secondarySystemBackground)
            if let picture = form.picture, phase == .making || phase == .ready {
                Image(uiImage: picture.image)
                    .resizable()
                    .scaledToFit()
                    .opacity(phase == .making ? 0.4 : 1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(AppCopy.ShareWalk.pictureLabel.copy.text)
                    .accessibilityValue(AppCopy.sharedWalkPictureValue(picture.walk).text)
                    .accessibilityAddTraits(.isImage)
                    .accessibilityHidden(phase == .making)
                    .accessibilityIdentifier("shareWalk.picture")
            }
            switch phase {
            case .making:
                VStack(spacing: 8) {
                    ProgressView()
                    Text(AppCopy.ShareWalk.makingPicture.withTrailingEllipsis)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
                .accessibilityElement(children: .combine)
            case .failed:
                VStack(spacing: 12) {
                    Text(AppCopy.ShareWalk.pictureFailed.copy.text)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(AppCopy.retryAction.copy.text, action: retry)
                        .buttonStyle(.bordered)
                }
                .padding(16)
            case .ready, .noBlocks, .tooManyBlocks:
                EmptyView()
            }
        }
        .aspectRatio(SharedWalkCard.size.width / SharedWalkCard.size.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity)
    }
}

/// Presents the system share sheet (#177 DS5) from a zero-size controller
/// behind the form while `picture` is set, with three items in order: the
/// picture, titled "Walk, Nov 3–9, 2026" for the sheet's header, the text
/// line, and the walk's link (#177 PR 2). `onFinish` gets whether a destination completed.
struct ShareSheetPresenter: UIViewControllerRepresentable {
    @Binding var picture: SharedWalkPicture?
    let onFinish: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.finish = { completed in
            picture = nil
            onFinish(completed)
        }
        guard let picture, !coordinator.isPresenting else { return }
        guard let items = Self.items(for: picture) else {
            Task { @MainActor in coordinator.finish(false) }
            return
        }
        coordinator.isPresenting = true
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            Task { @MainActor in coordinator.didFinish(completed: completed) }
        }
        host.present(controller, animated: true)
    }

    /// The share's items, in order (DS5, #177 PR 2): the picture, the text,
    /// then the link, all made from the picture's own frozen walk, so what
    /// the link opens is what the picture shows. `nil` when no link can be
    /// made: then nothing is shared (never the picture without its link,
    /// never the link alone). A walk outside New York City carries no link
    /// until #249 PR 3b: the picture and the text only.
    static func items(for picture: SharedWalkPicture) -> [Any]? {
        let picked: [Any] = [
            SharedWalkImageItem(image: picture.image, title: AppCopy.sharedWalkLinkTitle(picture.walk).text),
            AppCopy.sharedWalkText(picture.walk).text
        ]
        guard ShareWalkForm.carriesLink(picture.walk) else { return picked } // #249 PR 3b: version 2 links
        guard let link = ShareWalkForm.link(for: picture.walk) else { return nil }
        return picked + [link]
    }

    final class Coordinator {
        var isPresenting = false
        var finish: (Bool) -> Void = { _ in }

        func didFinish(completed: Bool) {
            isPresenting = false
            finish(completed)
        }
    }
}

/// The picture as a share item with link metadata, so the sheet's header
/// reads "Walk, Nov 3–9, 2026" over the picture rather than "PNG Image".
nonisolated final class SharedWalkImageItem: NSObject, UIActivityItemSource {
    let image: UIImage
    let title: String

    init(image: UIImage, title: String) {
        self.image = image
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        image
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        image
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        metadata.imageProvider = NSItemProvider(object: image)
        metadata.iconProvider = NSItemProvider(object: image)
        return metadata
    }
}
