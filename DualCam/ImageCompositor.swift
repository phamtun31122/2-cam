import UIKit

enum ImageCompositor {
    static func compose(
        backImage: UIImage,
        frontImage: UIImage,
        layout: DualCamLayout,
        isSwapped: Bool,
        pipCorner: PiPCorner
    ) -> UIImage {
        let primary = isSwapped ? frontImage : backImage
        let secondary = isSwapped ? backImage : frontImage

        // Standard 3:4 portrait output canvas at high resolution
        let canvasSize = CGSize(width: 1500, height: 2000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        return renderer.image { context in
            let cgContext = context.cgContext
            UIColor.black.setFill()
            cgContext.fill(CGRect(origin: .zero, size: canvasSize))

            switch layout {
            case .pip:
                // Draw primary full canvas (aspect fill)
                drawAspectFill(image: primary, in: CGRect(origin: .zero, size: canvasSize))

                // PiP dimensions (~28% width, 3:4 aspect)
                let pipWidth = canvasSize.width * 0.28
                let pipHeight = pipWidth * (4.0 / 3.0)
                let margin: CGFloat = 44
                let cornerRadius: CGFloat = 36

                let pipOrigin: CGPoint
                switch pipCorner {
                case .topLeft:
                    pipOrigin = CGPoint(x: margin, y: margin)
                case .topRight:
                    pipOrigin = CGPoint(x: canvasSize.width - pipWidth - margin, y: margin)
                case .bottomLeft:
                    pipOrigin = CGPoint(x: margin, y: canvasSize.height - pipHeight - margin)
                case .bottomRight:
                    pipOrigin = CGPoint(x: canvasSize.width - pipWidth - margin, y: canvasSize.height - pipHeight - margin)
                }

                let pipRect = CGRect(origin: pipOrigin, size: CGSize(width: pipWidth, height: pipHeight))
                let pipPath = UIBezierPath(roundedRect: pipRect, cornerRadius: cornerRadius)

                // Drop shadow
                cgContext.saveGState()
                cgContext.setShadow(offset: CGSize(width: 0, height: 8), blur: 20, color: UIColor.black.withAlphaComponent(0.45).cgColor)
                UIColor.black.setFill()
                pipPath.fill()
                cgContext.restoreGState()

                // Clip and draw secondary image
                cgContext.saveGState()
                pipPath.addClip()
                drawAspectFill(image: secondary, in: pipRect)
                cgContext.restoreGState()

                // Crisp white border matching iOS Dual Capture / BeReal style
                UIColor.white.withAlphaComponent(0.9).setStroke()
                pipPath.lineWidth = 6
                pipPath.stroke()

            case .split:
                let halfHeight = canvasSize.height / 2.0
                let gap: CGFloat = 4

                let topRect = CGRect(x: 0, y: 0, width: canvasSize.width, height: halfHeight - gap / 2.0)
                let bottomRect = CGRect(x: 0, y: halfHeight + gap / 2.0, width: canvasSize.width, height: halfHeight - gap / 2.0)

                cgContext.saveGState()
                cgContext.clip(to: topRect)
                drawAspectFill(image: primary, in: topRect)
                cgContext.restoreGState()

                cgContext.saveGState()
                cgContext.clip(to: bottomRect)
                drawAspectFill(image: secondary, in: bottomRect)
                cgContext.restoreGState()
            }
        }
    }

    private static func drawAspectFill(image: UIImage, in targetRect: CGRect) {
        let imageSize = image.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        let widthRatio = targetRect.width / imageSize.width
        let heightRatio = targetRect.height / imageSize.height
        let scale = max(widthRatio, heightRatio)

        let scaledWidth = imageSize.width * scale
        let scaledHeight = imageSize.height * scale
        let x = targetRect.origin.x + (targetRect.width - scaledWidth) / 2.0
        let y = targetRect.origin.y + (targetRect.height - scaledHeight) / 2.0

        image.draw(in: CGRect(x: x, y: y, width: scaledWidth, height: scaledHeight))
    }
}
