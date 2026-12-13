import PhotosUI
import SwiftUI

/// Sheet for adding a card: choose how, then fill in the form.
struct AddCardFlowView: View {
    @Environment(\.dismiss) private var dismiss

    /// The photos the form starts from; empty for a card typed in by hand.
    @State private var startingPhotos: [CardFormView.NewPhoto]?
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var photoFailed = false

    var body: some View {
        // The form replaces the options inside the same sheet. Stacking a sheet per step
        // meant one had to open while another closed, and iOS dropped it.
        if let startingPhotos {
            CardFormView(photos: startingPhotos)
        } else {
            options
        }
    }

    private var options: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    Image(systemName: "plus.rectangle.on.rectangle.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: "#818CF8")!, Color(hex: "#C084FC")!],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 96, height: 96)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(.top, 40)

                    VStack(spacing: 6) {
                        Text("Add to Vault")
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)

                        Text("Photos are read on this device and never leave it")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                    }

                    if isLoadingPhoto {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Loading the photo…")
                        }
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                    }

                    VStack(spacing: 16) {
                        optionButton(
                            icon: "camera.fill",
                            title: "Scan with Camera",
                            subtitle: "Scan the front, then the back if you want it, and tap Save",
                            gradient: [Color(hex: "#2563EB")!, Color(hex: "#4F46E5")!]
                        ) { showCamera = true }

                        optionButton(
                            icon: "photo.fill",
                            title: "Choose a Photo",
                            subtitle: "Crops the card and reads its details",
                            gradient: [Color(hex: "#9333EA")!, Color(hex: "#C026D3")!]
                        ) { showLibrary = true }

                        optionButton(
                            icon: "square.and.pencil",
                            title: "Enter Manually",
                            subtitle: "Type in the details yourself",
                            gradient: [Color(hex: "#059669")!, Color(hex: "#0D9488")!]
                        ) { startingPhotos = [] }
                    }
                    // A photo stored in iCloud can take a while
                    .disabled(isLoadingPhoto)
                    .opacity(isLoadingPhoto ? 0.5 : 1)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Color(red: 0.05, green: 0.05, blue: 0.11).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .cardCamera(isPresented: $showCamera) { pages in
                startingPhotos = zip([.front, .back], pages).map { .init(side: $0, source: .scan($1)) }
            }
            .photosPicker(isPresented: $showLibrary, selection: $libraryItem, matching: .images)
            .onChange(of: libraryItem) { _, item in
                guard let item else { return }
                libraryItem = nil
                isLoadingPhoto = true
                Task {
                    defer { isLoadingPhoto = false }
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        startingPhotos = [.init(side: .front, source: .library(data))]
                    } else {
                        photoFailed = true
                    }
                }
            }
            .alert("Couldn't Load Photo", isPresented: $photoFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("If it is stored in iCloud, check your connection and try again.")
            }
        }
    }

    private func optionButton(
        icon: String, title: String, subtitle: String, gradient: [Color], action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(
                        LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 14)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(.white.opacity(0.12), lineWidth: 1)
            )
        }
    }
}
