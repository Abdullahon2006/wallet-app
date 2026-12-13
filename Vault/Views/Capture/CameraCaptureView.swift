import AVFoundation
import SwiftUI
import VisionKit

extension View {
    /// Opens the document camera when `isPresented` becomes true, asking for permission first.
    /// `onCapture` gets the pages once the camera has closed, so it can safely show something new.
    func cardCamera(isPresented: Binding<Bool>, onCapture: @escaping ([UIImage]) -> Void) -> some View {
        modifier(CardCamera(isRequested: isPresented, onCapture: onCapture))
    }
}

private struct CardCamera: ViewModifier {
    @Binding var isRequested: Bool
    let onCapture: ([UIImage]) -> Void

    @Environment(\.openURL) private var openURL
    @State private var isShowingCamera = false
    @State private var pages: [UIImage] = []
    @State private var problem: Problem?
    /// Shown once the camera has closed, since iOS drops an alert that appears during the transition.
    @State private var cameraFailed = false

    private enum Problem {
        case noPermission, unavailable, failed

        var message: String {
            switch self {
            case .noPermission: return "Vault isn't allowed to use the camera. You can turn it on in Settings."
            case .unavailable:  return "Scanning isn't available on this device. You can choose a photo instead."
            case .failed:       return "The camera stopped unexpectedly. Try again, or choose a photo instead."
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isRequested) { _, requested in
                guard requested else { return }
                isRequested = false
                Task { await open() }
            }
            .fullScreenCover(isPresented: $isShowingCamera, onDismiss: {
                if cameraFailed {
                    cameraFailed = false
                    problem = .failed
                }
                guard !pages.isEmpty else { return }
                let captured = pages
                pages = []
                onCapture(captured)
            }) {
                DocumentCamera { result in
                    switch result {
                    case .success(let images): pages = images
                    case .failure:             cameraFailed = true
                    }
                    isShowingCamera = false
                }
                .ignoresSafeArea()
            }
            .alert("Can't Scan", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            ), presenting: problem) { problem in
                if problem == .noPermission {
                    Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                }
                Button("OK", role: .cancel) {}
            } message: { problem in
                Text(problem.message)
            }
    }

    private func open() async {
        guard VNDocumentCameraViewController.isSupported else { return problem = .unavailable }
        guard await AVCaptureDevice.requestAccess(for: .video) else { return problem = .noPermission }
        isShowingCamera = true
    }
}

/// Wraps `VNDocumentCameraViewController`, which finds the card and straightens it.
private struct DocumentCamera: UIViewControllerRepresentable {
    /// Called once, with no pages if the user cancelled.
    let onFinish: (Result<[UIImage], Error>) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        private let onFinish: (Result<[UIImage], Error>) -> Void

        init(onFinish: @escaping (Result<[UIImage], Error>) -> Void) {
            self.onFinish = onFinish
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            // First page = front, second page (if any) = back
            onFinish(.success((0..<min(scan.pageCount, 2)).map(scan.imageOfPage)))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish(.success([]))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            print("[Camera] Failed: \(error.localizedDescription)")
            onFinish(.failure(error))
        }
    }
}
