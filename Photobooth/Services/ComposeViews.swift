import MessageUI
import SwiftUI

/// SwiftUI wrapper for `MFMailComposeViewController`. Only present when `canSendMail` is true.
struct MailComposeView: UIViewControllerRepresentable {
    let request: ComposeRequest
    let onFinish: (ComposeOutcome) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([request.method.recipient])
        controller.setSubject(request.subject)
        controller.setMessageBody(request.body, isHTML: false)
        controller.addAttachmentData(
            request.attachment, mimeType: Constants.Compose.attachmentMIMEType,
            fileName: Constants.Compose.attachmentFileName)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (ComposeOutcome) -> Void

        init(onFinish: @escaping (ComposeOutcome) -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?
        ) {
            if let error {
                AppLog.compose.error("Mail compose failed: \(error.localizedDescription, privacy: .public)")
            }
            switch result {
            case .sent: onFinish(.sent)
            case .failed: onFinish(.failed)
            default: onFinish(.cancelled)
            }
        }
    }
}

/// SwiftUI wrapper for `MFMessageComposeViewController`. Only present when texts with attachments are available.
struct MessageComposeView: UIViewControllerRepresentable {
    let request: ComposeRequest
    let onFinish: (ComposeOutcome) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.messageComposeDelegate = context.coordinator
        controller.recipients = [request.method.recipient]
        controller.body = request.body
        controller.addAttachmentData(
            request.attachment, typeIdentifier: Constants.Compose.attachmentUTI,
            filename: Constants.Compose.attachmentFileName)
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: (ComposeOutcome) -> Void

        init(onFinish: @escaping (ComposeOutcome) -> Void) {
            self.onFinish = onFinish
        }

        func messageComposeViewController(
            _ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult
        ) {
            switch result {
            case .sent: onFinish(.sent)
            case .failed: onFinish(.failed)
            default: onFinish(.cancelled)
            }
        }
    }
}

/// Picks the right compose sheet for a request.
struct ComposeSheet: View {
    let request: ComposeRequest
    let onFinish: (ComposeOutcome) -> Void

    var body: some View {
        switch request.method {
        case .email: MailComposeView(request: request, onFinish: onFinish).ignoresSafeArea()
        case .text: MessageComposeView(request: request, onFinish: onFinish).ignoresSafeArea()
        }
    }
}
