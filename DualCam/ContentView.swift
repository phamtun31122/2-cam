import AVFoundation
import SwiftUI

struct ContentView: View {
    @StateObject private var camera = DualCameraManager()
    @State private var dragOffset: CGSize = .zero
    @State private var showPreviewSheet = false
    @State private var shutterFlash = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 14) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                viewfinder
                    .padding(.horizontal, 8)

                bottomControls
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)
            }

            if camera.saveSuccessToast {
                VStack {
                    Text("Đã lưu vào Thư viện Ảnh")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 60)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.35), value: camera.saveSuccessToast)
            }
        }
        .onAppear {
            camera.checkPermissionsAndStart()
        }
        .onDisappear {
            camera.stopSession()
        }
        .sheet(isPresented: $showPreviewSheet) {
            if let image = camera.lastCapturedImage {
                CapturedPhotoView(image: image)
            }
        }
        .alert("Thông báo", isPresented: Binding(
            get: { camera.errorMessage != nil },
            set: { if !$0 { camera.errorMessage = nil } }
        )) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(camera.errorMessage ?? "")
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            Button {
                camera.toggleFlash()
            } label: {
                Image(systemName: flashIconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(camera.flashMode == .off ? .white : .yellow)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.14), in: Circle())
            }

            Spacer()

            // Layout Picker (PiP vs 50/50)
            HStack(spacing: 4) {
                ForEach(DualCamLayout.allCases, id: \.self) { mode in
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            camera.layout = mode
                        }
                    } label: {
                        Text(mode.rawValue)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(camera.layout == mode ? .black : .white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(camera.layout == mode ? Color.white : Color.clear)
                            )
                    }
                }
            }
            .padding(3)
            .background(.white.opacity(0.14), in: Capsule())

            Spacer()

            Button {
                camera.saveOriginalsToo.toggle()
            } label: {
                Image(systemName: camera.saveOriginalsToo ? "photo.stack.fill" : "photo.stack")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(camera.saveOriginalsToo ? .yellow : .white)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .accessibilityLabel("Lưu thêm ảnh gốc")
        }
    }

    // MARK: - Viewfinder

    private var viewfinder: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = width * (4.0 / 3.0)

            ZStack {
                if camera.layout == .pip {
                    pipViewfinder(width: width, height: height)
                } else {
                    splitViewfinder(width: width, height: height)
                }

                if shutterFlash {
                    Color.black.opacity(0.55)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func pipViewfinder(width: CGFloat, height: CGFloat) -> some View {
        let primaryLayer = camera.isSwapped ? camera.frontPreviewLayer : camera.backPreviewLayer
        let secondaryLayer = camera.isSwapped ? camera.backPreviewLayer : camera.frontPreviewLayer

        let pipWidth = width * 0.28
        let pipHeight = pipWidth * (4.0 / 3.0)
        let margin: CGFloat = 14
        let basePos = pipPosition(corner: camera.pipCorner, containerWidth: width, containerHeight: height, pipWidth: pipWidth, pipHeight: pipHeight, margin: margin)

        return ZStack(alignment: .topLeading) {
            CameraPreviewView(previewLayer: primaryLayer)
                .frame(width: width, height: height)

            CameraPreviewView(previewLayer: secondaryLayer)
                .frame(width: pipWidth, height: pipHeight)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(.white.opacity(0.9), lineWidth: 2)
                )
                .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)
                .offset(x: basePos.x + dragOffset.width, y: basePos.y + dragOffset.height)
                .onTapGesture {
                    withAnimation(.spring(response: 0.3)) {
                        camera.isSwapped.toggle()
                    }
                }
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            dragOffset = value.translation
                        }
                        .onEnded { value in
                            let finalX = basePos.x + value.translation.width + pipWidth / 2
                            let finalY = basePos.y + value.translation.height + pipHeight / 2
                            let isRight = finalX > width / 2
                            let isBottom = finalY > height / 2

                            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                                switch (isRight, isBottom) {
                                case (false, false): camera.pipCorner = .topLeft
                                case (true, false): camera.pipCorner = .topRight
                                case (false, true): camera.pipCorner = .bottomLeft
                                case (true, true): camera.pipCorner = .bottomRight
                                }
                                dragOffset = .zero
                            }
                        }
                )
        }
    }

    private func splitViewfinder(width: CGFloat, height: CGFloat) -> some View {
        let topLayer = camera.isSwapped ? camera.frontPreviewLayer : camera.backPreviewLayer
        let bottomLayer = camera.isSwapped ? camera.backPreviewLayer : camera.frontPreviewLayer
        let halfHeight = (height - 2) / 2

        return VStack(spacing: 2) {
            CameraPreviewView(previewLayer: topLayer)
                .frame(width: width, height: halfHeight)
                .clipped()

            CameraPreviewView(previewLayer: bottomLayer)
                .frame(width: width, height: halfHeight)
                .clipped()
        }
    }

    private func pipPosition(
        corner: PiPCorner,
        containerWidth: CGFloat,
        containerHeight: CGFloat,
        pipWidth: CGFloat,
        pipHeight: CGFloat,
        margin: CGFloat
    ) -> CGPoint {
        switch corner {
        case .topLeft:
            return CGPoint(x: margin, y: margin)
        case .topRight:
            return CGPoint(x: containerWidth - pipWidth - margin, y: margin)
        case .bottomLeft:
            return CGPoint(x: margin, y: containerHeight - pipHeight - margin)
        case .bottomRight:
            return CGPoint(x: containerWidth - pipWidth - margin, y: containerHeight - pipHeight - margin)
        }
    }

    // MARK: - Bottom Controls

    private var bottomControls: some View {
        HStack {
            // Last photo thumbnail
            Button {
                if camera.lastCapturedImage != nil {
                    showPreviewSheet = true
                }
            } label: {
                Group {
                    if let img = camera.lastCapturedImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.white.opacity(0.12))
                            .overlay(
                                Image(systemName: "photo")
                                    .foregroundStyle(.white.opacity(0.5))
                            )
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(.white.opacity(0.35), lineWidth: 1.5)
                )
            }

            Spacer()

            // iOS Camera Shutter Button
            Button {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()

                withAnimation(.easeOut(duration: 0.08)) {
                    shutterFlash = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.easeIn(duration: 0.12)) {
                        shutterFlash = false
                    }
                }

                camera.captureDualPhoto()
            } label: {
                ZStack {
                    Circle()
                        .stroke(.white, lineWidth: 4)
                        .frame(width: 76, height: 76)

                    Circle()
                        .fill(.white)
                        .frame(width: 64, height: 64)
                        .scaleEffect(camera.isCapturing ? 0.88 : 1.0)
                        .animation(.easeInOut(duration: 0.15), value: camera.isCapturing)
                }
            }
            .disabled(camera.isCapturing)

            Spacer()

            // Swap main/secondary camera
            Button {
                withAnimation(.spring(response: 0.3)) {
                    camera.isSwapped.toggle()
                }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(.white.opacity(0.14), in: Circle())
            }
        }
    }

    private var flashIconName: String {
        switch camera.flashMode {
        case .off: return "bolt.slash.fill"
        case .on: return "bolt.fill"
        case .auto: return "bolt.badge.automatic.fill"
        @unknown default: return "bolt.slash.fill"
        }
    }
}

// MARK: - Fullscreen Photo Preview

struct CapturedPhotoView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("DualCam Photo", image: Image(uiImage: image)))
                }
            }
        }
    }
}
