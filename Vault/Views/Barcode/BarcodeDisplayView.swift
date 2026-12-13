import SwiftUI

/// Full-screen barcode/QR display optimized for in-store scanning.
/// Automatically maximizes screen brightness on appear.
struct BarcodeDisplayView: View {
    let data: String
    let format: BarcodeFormat
    let cardName: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var barcodeImage: UIImage?
    @State private var hasDrawn = false
    @State private var lockManager = LockManager.shared
    @State private var previousBrightness: CGFloat?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()

                // Card name
                Text(cardName)
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.7))

                // Barcode image
                if let barcodeImage {
                    Image(uiImage: barcodeImage)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: 360, maxHeight: 360)
                        .padding(.horizontal, 12)
                } else if hasDrawn {
                    ContentUnavailableView(
                        "Could not generate barcode",
                        systemImage: "exclamationmark.triangle",
                        description: Text("The barcode data may be invalid for this format.")
                    )
                    .foregroundStyle(.white)
                }

                // Format label
                Text(format.displayName)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.4))

                // Data (truncated), for typing in when a scanner fails
                Text(data)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 40)

                Spacer()

                // Dismiss button
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 48)
                        .padding(.vertical, 14)
                        .background(.white, in: Capsule())
                }
                .padding(.bottom, 40)
            }
        }
        .onAppear {
            barcodeImage = BarcodeGenerator.generate(from: data, format: format)
            hasDrawn = true
            brighten()
        }
        .onDisappear { restoreBrightness() }
        .onChange(of: scenePhase) { _, phase in
            // A changed brightness outlives the app, so put it back when the user leaves
            if phase == .active { brighten() } else { restoreBrightness() }
        }
        .onChange(of: lockManager.isLocked) { _, isLocked in
            // This screen stays open under the lock screen
            if isLocked { restoreBrightness() } else if scenePhase == .active { brighten() }
        }
        .statusBarHidden(true)
    }

    private func brighten() {
        guard previousBrightness == nil, !lockManager.isLocked else { return }
        previousBrightness = UIScreen.main.brightness
        UIScreen.main.brightness = 1.0
    }

    private func restoreBrightness() {
        guard let previousBrightness else { return }
        UIScreen.main.brightness = previousBrightness
        self.previousBrightness = nil
    }
}
