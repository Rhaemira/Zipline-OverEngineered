//
//  ZipBoardImportView.swift
//  Zipline
//

import Foundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CoreTransferable

// MARK: - Import

private struct ZipPhotoFileTransfer: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            ZipPhotoFileTransfer(
                data: try Data(contentsOf: received.file, options: [.mappedIfSafe])
            )
        }
    }
}

struct ZipBoardImportView: View {

    @Environment(\.dismiss) private var dismiss

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isCameraPresented = false
    @State private var isFileImporterPresented = false
    @State private var isLoading = false
    @State private var loadedImage: ZipLoadedImage?
    @State private var errorMessage: String?

    let onCreate: (ZipPuzzle) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(
                        selection: $selectedPhoto,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label(
                            "Choose a photo or screenshot",
                            systemImage: "photo.on.rectangle.angled"
                        )
                    }

                    Button {
                        isFileImporterPresented = true
                    } label: {
                        Label("Browse Files…", systemImage: "folder")
                    }

                    Button {
                        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                            errorMessage = "Camera capture is unavailable on this device."
                            return
                        }
                        isCameraPresented = true
                    } label: {
                        Label("Take a picture", systemImage: "camera")
                    }
                } footer: {
                    Text("Screenshots recognize fastest. When using the camera, keep the full puzzle square and evenly lit.")
                }
            }
            .navigationTitle("Import a Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
            .overlay {
                if isLoading {
                    loadingOverlay
                }
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }

                Task {
                    do {
                        // Photo providers may expose either raw bytes or a file
                        // representation. Try both, since some compatibility
                        // providers reject Data transfer but allow file transfer.
                        var photoData: Data?
                        do {
                            photoData = try await item.loadTransferable(type: Data.self)
                        } catch {
                            photoData = nil
                        }

                        if photoData?.isEmpty != false {
                            let fileTransfer = try await item.loadTransferable(
                                type: ZipPhotoFileTransfer.self
                            )
                            photoData = fileTransfer?.data
                        }

                        guard let data = photoData, !data.isEmpty else {
                            throw ZipBoardRecognitionError.invalidImage
                        }
                        await load(data)
                    } catch {
                        errorMessage = "This photo provider did not return readable image data. Use Browse Files… and select the original picture from your device storage. (\(error.localizedDescription))"
                    }
                    selectedPhoto = nil
                }
            }
            .sheet(isPresented: $isCameraPresented) {
                ZipCameraPicker(
                    onCapture: { data in
                        isCameraPresented = false
                        Task { await load(data) }
                    },
                    onCancel: {
                        isCameraPresented = false
                    }
                )
                .ignoresSafeArea()
            }
            .fileImporter(
                isPresented: $isFileImporterPresented,
                allowedContentTypes: [.image],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    Task { await loadFile(from: url) }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .navigationDestination(item: $loadedImage) { loaded in
                ZipBoardCropView(loaded: loaded, onCreate: onCreate)
            }
            .alert(
                "Couldn't open the picture",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {
                    errorMessage = nil
                }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    @MainActor
    private func load(_ data: Data) async {
        guard !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let prepared = try await Task.detached(priority: .userInitiated) {
                try ZipBoardRecognitionService.prepare(imageData: data)
            }.value

            loadedImage = ZipLoadedImage(prepared: prepared)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadFile(from url: URL) async {
        guard !isLoading else { return }

        do {
            let data = try await Task.detached(priority: .userInitiated) {
                let didStartAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if didStartAccess {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                return try Data(contentsOf: url, options: [.mappedIfSafe])
            }.value
            await load(data)
        } catch {
            errorMessage = "Could not read the selected image file: \(error.localizedDescription)"
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)

                Text("Opening picture…")
                    .font(.subheadline.weight(.medium))
            }
            .padding(24)
            .background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: 20)
            )
        }
    }
}

// MARK: - Loaded image

struct ZipLoadedImage: Identifiable, Hashable {

    let id = UUID()
    let cgImage: CGImage
    let uiImage: UIImage
    let quad: ZipQuad
    let estimatedSize: Int

    init(prepared: ZipPreparedImage) {
        cgImage = prepared.image
        uiImage = UIImage(cgImage: prepared.image)
        quad = prepared.quad
        estimatedSize = prepared.estimatedSize
    }

    static func == (lhs: ZipLoadedImage, rhs: ZipLoadedImage) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Alignment

struct ZipBoardCropView: View {

    private enum Corner: CaseIterable {
        case topLeft, topRight, bottomRight, bottomLeft
    }

    @EnvironmentObject private var settings: ZipSettings

    let loaded: ZipLoadedImage
    let onCreate: (ZipPuzzle) -> Void

    @State private var quad: ZipQuad
    @State private var boardSize: Int
    @State private var isReading = false
    @State private var isDetecting = false
    @State private var recognized: RecognizedBoard?
    @State private var errorMessage: String?
    @State private var activeTask: Task<Void, Never>?

    init(
        loaded: ZipLoadedImage,
        onCreate: @escaping (ZipPuzzle) -> Void
    ) {
        self.loaded = loaded
        self.onCreate = onCreate

        _quad = State(initialValue: loaded.quad)
        _boardSize = State(initialValue: loaded.estimatedSize)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Align the grid corners with the board.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.top, 4)

            alignmentArea
                .padding(.horizontal, 12)

            VStack(spacing: 10) {
                HStack {
                    Stepper(
                        "Grid: \(boardSize) × \(boardSize)",
                        value: $boardSize,
                        in: 4...8
                    )

                    Button {
                        autoAlign()
                    } label: {
                        if isDetecting {
                            ProgressView()
                        } else {
                            Label("Auto", systemImage: "wand.and.stars")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isDetecting || isReading)
                    .accessibilityLabel("Auto-align")
                }

                Button {
                    readBoard()
                } label: {
                    HStack {
                        if isReading {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "text.viewfinder")
                        }

                        Text(isReading ? "Scanning Board…" : "Scan Board")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isReading || isDetecting)

                Button("Enter numbers manually") {
                    enterByHand()
                }
                .font(.footnote)
                .disabled(isReading)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .navigationTitle("Align Board")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            activeTask?.cancel()
            activeTask = nil
        }
        .navigationDestination(item: $recognized) { board in
            ZipBoardEditorView(
                initialSize: board.size,
                initialCheckpoints: board.checkpoints,
                initialWalls: board.walls,
                notes: board.notes,
                onCreate: onCreate
            )
        }
        .alert(
            "Couldn't read the board",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Alignment area

    private var alignmentArea: some View {
        GeometryReader { geometry in
            let imageRect = fittedRect(in: geometry.size)

            ZStack {
                Image(uiImage: loaded.uiImage)
                    .resizable()
                    .frame(width: imageRect.width, height: imageRect.height)
                    .position(x: imageRect.midX, y: imageRect.midY)

                Canvas { context, _ in
                    drawOverlay(&context, imageRect: imageRect)
                }
                .allowsHitTesting(false)

                ForEach(Corner.allCases, id: \.self) { corner in
                    handle(for: corner, imageRect: imageRect)
                }
            }
            .coordinateSpace(name: "alignment")
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func handle(for corner: Corner, imageRect: CGRect) -> some View {
        let position = viewPoint(for: self[corner], imageRect: imageRect)

        return Circle()
            .fill(settings.accent.color)
            .overlay(Circle().strokeBorder(.white, lineWidth: 3))
            .frame(width: 26, height: 26)
            .frame(width: 52, height: 52)
            .contentShape(Circle())
            .position(position)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("alignment"))
                    .onChanged { value in
                        let x = (value.location.x - imageRect.minX) / imageRect.width
                        let y = (value.location.y - imageRect.minY) / imageRect.height

                        set(
                            corner,
                            to: CGPoint(
                                x: min(max(x, 0), 1),
                                y: min(max(y, 0), 1)
                            )
                        )
                    }
            )
    }

    private subscript(corner: Corner) -> CGPoint {
        switch corner {
        case .topLeft: quad.topLeft
        case .topRight: quad.topRight
        case .bottomRight: quad.bottomRight
        case .bottomLeft: quad.bottomLeft
        }
    }

    private func set(_ corner: Corner, to point: CGPoint) {
        switch corner {
        case .topLeft: quad.topLeft = point
        case .topRight: quad.topRight = point
        case .bottomRight: quad.bottomRight = point
        case .bottomLeft: quad.bottomLeft = point
        }
    }

    private func fittedRect(in container: CGSize) -> CGRect {
        let imageWidth = CGFloat(loaded.cgImage.width)
        let imageHeight = CGFloat(loaded.cgImage.height)

        guard imageWidth > 0, imageHeight > 0,
              container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }

        let scale = min(container.width / imageWidth, container.height / imageHeight)
        let width = imageWidth * scale
        let height = imageHeight * scale

        return CGRect(
            x: (container.width - width) / 2,
            y: (container.height - height) / 2,
            width: width,
            height: height
        )
    }

    private func viewPoint(for normalized: CGPoint, imageRect: CGRect) -> CGPoint {
        CGPoint(
            x: imageRect.minX + normalized.x * imageRect.width,
            y: imageRect.minY + normalized.y * imageRect.height
        )
    }

    private func drawOverlay(_ context: inout GraphicsContext, imageRect: CGRect) {
        let corners = [
            quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft
        ].map { viewPoint(for: $0, imageRect: imageRect) }

        var dim = Path(imageRect)
        dim.move(to: corners[0])
        dim.addLine(to: corners[1])
        dim.addLine(to: corners[2])
        dim.addLine(to: corners[3])
        dim.closeSubpath()

        context.fill(
            dim,
            with: .color(.black.opacity(0.45)),
            style: FillStyle(eoFill: true)
        )

        var grid = Path()

        for line in 1..<boardSize {
            let fraction = CGFloat(line) / CGFloat(boardSize)

            grid.move(to: viewPoint(for: quad.point(u: fraction, v: 0), imageRect: imageRect))
            grid.addLine(to: viewPoint(for: quad.point(u: fraction, v: 1), imageRect: imageRect))

            grid.move(to: viewPoint(for: quad.point(u: 0, v: fraction), imageRect: imageRect))
            grid.addLine(to: viewPoint(for: quad.point(u: 1, v: fraction), imageRect: imageRect))
        }

        context.stroke(
            grid,
            with: .color(settings.accent.color.opacity(0.95)),
            lineWidth: 1.5
        )

        var outline = Path()
        outline.move(to: corners[0])
        outline.addLine(to: corners[1])
        outline.addLine(to: corners[2])
        outline.addLine(to: corners[3])
        outline.closeSubpath()

        context.stroke(
            outline,
            with: .color(.white),
            lineWidth: 2.5
        )
    }

    // MARK: Actions

    private func autoAlign() {
        guard !isDetecting, !isReading else { return }
        isDetecting = true
        activeTask?.cancel()

        let image = loaded.cgImage

        activeTask = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (ZipQuad, Int)? in
                guard !Task.isCancelled,
                      let detected = ZipBoardRecognitionService.detectQuad(in: image) else {
                    return nil
                }

                let size = ZipBoardRecognitionService.estimateBoardSize(
                    in: image,
                    quad: detected
                )

                return (detected, size ?? 6)
            }.value

            guard !Task.isCancelled else { return }

            if let result {
                quad = result.0
                boardSize = result.1
            } else {
                errorMessage = "No board was found automatically. Drag the corners into place by hand."
            }

            isDetecting = false
        }
    }

    private func readBoard() {
        guard !isReading else { return }
        isReading = true
        activeTask?.cancel()

        let image = loaded.cgImage
        let selectedQuad = quad
        let size = boardSize

        activeTask = Task {
            defer { isReading = false }

            do {
                let board = try await Task.detached(priority: .userInitiated) {
                    try await ZipBoardRecognitionService.recognize(
                        image: image,
                        quad: selectedQuad,
                        boardSize: size
                    )
                }.value

                guard !Task.isCancelled else { return }
                recognized = board
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func enterByHand() {
        recognized = RecognizedBoard(
            size: boardSize,
            checkpoints: [:],
            walls: [],
            notes: ["Place the numbers and walls yourself."]
        )
    }
}

// MARK: - Camera

private struct ZipCameraPicker: UIViewControllerRepresentable {

    let onCapture: (Data) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(
        context: Context
    ) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(
        _ controller: UIImagePickerController,
        context: Context
    ) {}

    final class Coordinator: NSObject,
        UIImagePickerControllerDelegate,
        UINavigationControllerDelegate {

        let parent: ZipCameraPicker

        init(parent: ZipCameraPicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard let image = info[.originalImage] as? UIImage,
                  let data = image.jpegData(compressionQuality: 0.95) ?? image.pngData() else {
                picker.dismiss(animated: true) {
                    self.parent.onCancel()
                }
                return
            }

            picker.dismiss(animated: true) {
                self.parent.onCapture(data)
            }
        }

        func imagePickerControllerDidCancel(
            _ picker: UIImagePickerController
        ) {
            picker.dismiss(animated: true) {
                self.parent.onCancel()
            }
        }
    }
}
