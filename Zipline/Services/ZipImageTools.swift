//
//  ZipImageTools.swift
//  Zipline
//

import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UIKit

nonisolated struct ZipHoleInfo: Sendable {
    /// Normalized vertical center of the hole inside its digit bounding box (`0.0` = top, `1.0` = bottom).
    let centerY: Double
    /// Normalized height of the hole relative to its digit bounding box height.
    let heightRatio: Double
}

nonisolated struct ZipGlyphTopology: Sendable {
    let componentCount: Int
    let componentHoles: [[ZipHoleInfo]]
    /// Normalized vertical ink center-of-mass (`0.0` = top, `1.0` = bottom) for each digit component.
    let componentCenterY: [Double]
    let aspectRatio: Double
}

nonisolated struct ZipGlyphComponent: Sendable {
    let minX: Int
    let minY: Int
    let maxX: Int
    let maxY: Int
    let xs: [Int]
    let ys: [Int]

    var count: Int { xs.count }
}

nonisolated struct ZipIsolatedGlyph: @unchecked Sendable {
    let image: CGImage
    let topology: ZipGlyphTopology
    let components: [ZipGlyphComponent]
}

nonisolated enum ZipImageTools {

    /// Reused across rectifications and contrast passes to avoid repeated GPU shader compilation.
    private static let sharedContext = CIContext(options: [
        .cacheIntermediates: false
    ])

    /// Decodes image data into an *upright* bitmap with EXIF orientation applied.
    static func uprightImage(
        from data: Data,
        maxPixelSize: Int
    ) -> CGImage? {

        guard !data.isEmpty, maxPixelSize > 0 else { return nil }

        // Fast path: ImageIO decodes and applies EXIF orientation itself.
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            var limit = maxPixelSize

            if let properties = CGImageSourceCopyPropertiesAtIndex(
                source,
                0,
                nil
            ) as? [CFString: Any],
               let width = properties[kCGImagePropertyPixelWidth] as? Int,
               let height = properties[kCGImagePropertyPixelHeight] as? Int {
                limit = min(maxPixelSize, max(width, height))
            }

            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: limit
            ]

            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                options as CFDictionary
            ) {
                return thumbnail
            }
        }

        // Some compatibility photo providers expose formats that ImageIO's
        // thumbnail decoder rejects. UIKit has a separate decoder path; drawing
        // into a fresh bitmap also applies the UIImage's orientation metadata.
        if let image = UIImage(data: data),
           image.size.width > 0,
           image.size.height > 0 {
            let sourceWidth = image.size.width * image.scale
            let sourceHeight = image.size.height * image.scale
            let factor = min(
                1,
                CGFloat(maxPixelSize) / max(sourceWidth, sourceHeight)
            )
            let outputSize = CGSize(
                width: max(1, (sourceWidth * factor).rounded()),
                height: max(1, (sourceHeight * factor).rounded())
            )
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: outputSize, format: format)
            return renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: outputSize))
            }.cgImage
        }

        // Last-resort raw decode for providers whose thumbnail and UIKit paths
        // fail but which still supply a valid ImageIO source.
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let image = CGImageSourceCreateImageAtIndex(
               source,
               0,
               [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
           ) {
            let factor = min(
                1,
                CGFloat(maxPixelSize) / CGFloat(max(image.width, image.height))
            )
            guard factor < 1 else { return image }
            let outputSize = CGSize(
                width: max(1, (CGFloat(image.width) * factor).rounded()),
                height: max(1, (CGFloat(image.height) * factor).rounded())
            )
            let renderer = UIGraphicsImageRenderer(
                size: outputSize,
                format: UIGraphicsImageRendererFormat()
            )
            return renderer.image { _ in
                UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: outputSize))
            }.cgImage
        }

        return nil
    }

    /// Straightens the region inside `quad` into a square bitmap.
    static func rectify(
        _ image: CGImage,
        quad: ZipQuad,
        side: Int
    ) -> CGImage? {

        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

        func corner(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * width, y: (1 - point.y) * height)
        }

        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = CIImage(cgImage: image)
        filter.topLeft = corner(quad.topLeft)
        filter.topRight = corner(quad.topRight)
        filter.bottomRight = corner(quad.bottomRight)
        filter.bottomLeft = corner(quad.bottomLeft)

        guard let output = filter.outputImage else {
            return nil
        }

        let extent = output.extent

        guard extent.width.isFinite,
              extent.height.isFinite,
              extent.width > 1,
              extent.height > 1 else {
            return nil
        }

        let transform = CGAffineTransform(
            scaleX: CGFloat(side) / extent.width,
            y: CGFloat(side) / extent.height
        ).translatedBy(x: -extent.minX, y: -extent.minY)

        let scaled = output.transformed(by: transform)

        return sharedContext.createCGImage(
            scaled,
            from: CGRect(x: 0, y: 0, width: side, height: side)
        )
    }

    /// Produces a high-contrast grayscale image so Vision can read low-contrast
    /// or colored checkpoint badges cleanly.
    static func enhancedForOCR(
        _ image: CGImage,
        invert: Bool = false
    ) -> CGImage? {
        var ci = CIImage(cgImage: image)

        let controls = CIFilter.colorControls()
        controls.inputImage = ci
        controls.saturation = 0
        controls.contrast = 1.75
        controls.brightness = 0.02
        if let contrasted = controls.outputImage {
            ci = contrasted
        }

        if invert {
            let colorInvert = CIFilter.colorInvert()
            colorInvert.inputImage = ci
            if let inverted = colorInvert.outputImage {
                ci = inverted
            }
        }

        return sharedContext.createCGImage(ci, from: ci.extent)
    }

    /// 8-bit luminance values, row by row from the top, at the requested rectangular dimensions.
    static func grayscale(
        _ image: CGImage,
        width: Int,
        height: Int
    ) -> [UInt8] {

        var pixels = [UInt8](repeating: 0, count: width * height)

        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return
            }

            context.interpolationQuality = .high
            context.draw(
                image,
                in: CGRect(x: 0, y: 0, width: width, height: height)
            )
        }

        return pixels
    }

    /// 8-bit luminance values, row by row from the top, at `side × side`.
    static func grayscale(
        _ image: CGImage,
        side: Int
    ) -> [UInt8] {
        grayscale(image, width: side, height: side)
    }

    /// Extracts and isolates the digit strokes inside a single grid cell by:
    /// 1. Sampling radial zones (outer tile background, badge fill, and inner digit core),
    /// 2. Detecting badge polarity (light digit on dark/colored badge vs. dark digit on light badge),
    /// 3. Thresholding and flood-filling from the crop perimeter to strip circular badge rings,
    ///    grid lines, and route lines entering the cell,
    /// 4. Computing connected-component and interior-hole topology (`1` vs `2` digits; `0/1/2` loops),
    /// 5. Rendering a crisp `2×` upscaled black digit on a pure white padded canvas.
    static func isolatedGlyph(
        from board: CGImage,
        cellRect: CGRect
    ) -> ZipIsolatedGlyph? {
        let insetRect = cellRect.insetBy(
            dx: cellRect.width * 0.16,
            dy: cellRect.height * 0.16
        )
        let bounds = CGRect(x: 0, y: 0, width: board.width, height: board.height)
        let clamped = insetRect.integral.intersection(bounds)

        guard !clamped.isNull,
              clamped.width >= 16,
              clamped.height >= 16,
              let crop = board.cropping(to: clamped) else {
            return nil
        }

        let cw = crop.width
        let ch = crop.height
        let count = cw * ch
        var gray = [UInt8](repeating: 0, count: count)

        gray.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: cw,
                height: ch,
                bitsPerComponent: 8,
                bytesPerRow: cw,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return
            }

            context.interpolationQuality = .high
            context.draw(crop, in: CGRect(x: 0, y: 0, width: cw, height: ch))
        }

        let cx = Double(cw - 1) * 0.5
        let cy = Double(ch - 1) * 0.5
        let invWidth = 1.0 / Double(cw)

        var outerVals: [Double] = []
        var badgeVals: [Double] = []
        var coreVals: [Double] = []
        outerVals.reserveCapacity(count / 3)
        badgeVals.reserveCapacity(count / 3)
        coreVals.reserveCapacity(count / 3)

        for y in 0..<ch {
            let dy = Double(y) - cy
            for x in 0..<cw {
                let dx = Double(x) - cx
                let r = (dx * dx + dy * dy).squareRoot() * invWidth
                let val = Double(gray[y * cw + x])

                if r >= 0.41 && r <= 0.50 {
                    outerVals.append(val)
                } else if r >= 0.27 && r <= 0.35 {
                    badgeVals.append(val)
                } else if r <= 0.22 {
                    coreVals.append(val)
                }
            }
        }

        guard outerVals.count >= 8,
              badgeVals.count >= 8,
              coreVals.count >= 8 else {
            return nil
        }

        outerVals.sort()
        badgeVals.sort()
        coreVals.sort()

        let outerMed = outerVals[outerVals.count / 2]
        let badgeMed = badgeVals[badgeVals.count / 2]

        let coreMean = coreVals.reduce(0, +) / Double(coreVals.count)
        let coreVar = coreVals.reduce(0) { acc, v in
            let d = v - coreMean
            return acc + d * d
        } / Double(coreVals.count)
        let coreStd = max(0, coreVar).squareRoot()

        // Empty tile check: neither a distinct badge fill nor interior stroke contrast.
        if abs(badgeMed - outerMed) < 14.0 && coreStd < 13.0 {
            return nil
        }

        let coreP08 = coreVals[max(0, Int(Double(coreVals.count - 1) * 0.08))]
        let coreP92 = coreVals[min(coreVals.count - 1, Int(Double(coreVals.count - 1) * 0.92))]

        let brightDelta = coreP92 - badgeMed
        let darkDelta = badgeMed - coreP08

        var fg = [Bool](repeating: false, count: count)

        if brightDelta >= darkDelta && brightDelta > 18.0 {
            let threshold = badgeMed + 0.44 * brightDelta
            for i in 0..<count {
                fg[i] = Double(gray[i]) > threshold
            }
        } else if darkDelta > 18.0 {
            let threshold = badgeMed - 0.44 * darkDelta
            for i in 0..<count {
                fg[i] = Double(gray[i]) < threshold
            }
        } else {
            return nil
        }

        // Flood-fill from the crop perimeter to strip circular badge borders,
        // grid lines, and any route lines entering the cell.
        var visited = [Bool](repeating: false, count: count)
        var queue: [Int] = []
        queue.reserveCapacity(cw * 2 + ch * 2)

        func seed(_ x: Int, _ y: Int) {
            let idx = y * cw + x
            if fg[idx] && !visited[idx] {
                visited[idx] = true
                queue.append(idx)
            }
        }

        for x in 0..<cw {
            seed(x, 0)
            seed(x, ch - 1)
        }
        for y in 0..<ch {
            seed(0, y)
            seed(cw - 1, y)
        }

        var head = 0
        while head < queue.count {
            let idx = queue[head]
            head += 1
            let x = idx % cw
            let y = idx / cw

            if x > 0 { seed(x - 1, y) }
            if x + 1 < cw { seed(x + 1, y) }
            if y > 0 { seed(x, y - 1) }
            if y + 1 < ch { seed(x, y + 1) }
        }

        var fgCount = 0
        var minX = cw
        var maxX = -1
        var minY = ch
        var maxY = -1

        for y in 0..<ch {
            for x in 0..<cw {
                let idx = y * cw + x
                if fg[idx] && !visited[idx] {
                    fgCount += 1
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                } else {
                    fg[idx] = false
                }
            }
        }

        guard fgCount > 0, maxX >= minX, maxY >= minY else {
            return nil
        }

        let boxW = maxX - minX + 1
        let boxH = maxY - minY + 1
        let fgRatio = Double(fgCount) / Double(count)
        let boxWidthRatio = Double(boxW) / Double(cw)
        let boxHeightRatio = Double(boxH) / Double(ch)

        guard (0.005...0.40).contains(fgRatio),
              (0.15...0.78).contains(boxHeightRatio),
              boxWidthRatio <= 0.82 else {
            return nil
        }

        let analysis = analyzeTopology(
            fg: fg,
            width: cw,
            height: ch,
            totalForeground: fgCount,
            aspectRatio: Double(boxW) / Double(max(1, boxH))
        )
        let topology = analysis.topology

        // Render sharp 2× upscaled black digit strokes on a pure white padded canvas
        // without blurring tight stroke gaps inside low-resolution multi-digit badges.
        let scale = 2
        let scaledW = cw * scale
        let scaledH = ch * scale
        let margin = max(scaledW, scaledH)
        let outW = scaledW + margin * 2
        let outH = scaledH + margin * 2
        var output = [UInt8](repeating: 255, count: outW * outH)

        for y in 0..<ch {
            let baseY = margin + y * scale
            for x in 0..<cw where fg[y * cw + x] {
                let baseX = margin + x * scale
                for dy in 0..<scale {
                    let rowOffset = (baseY + dy) * outW + baseX
                    for dx in 0..<scale {
                        output[rowOffset + dx] = 0
                    }
                }
            }
        }

        guard let cgImage = output.withUnsafeBytes({ buffer -> CGImage? in
            guard let provider = CGDataProvider(
                data: Data(buffer) as CFData
            ) else {
                return nil
            }

            return CGImage(
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: outW,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        }) else {
            return nil
        }

        return ZipIsolatedGlyph(
            image: cgImage,
            topology: topology,
            components: analysis.components
        )
    }

    /// Extracts 8-connected foreground digit components (sorted left-to-right),
    /// vertical ink center-of-mass, and enclosed hole geometry (count, vertical
    /// position, and height ratio) to distinguish `6`, `9`, `0`, and `8`.
    private static func analyzeTopology(
        fg: [Bool],
        width: Int,
        height: Int,
        totalForeground: Int,
        aspectRatio: Double
    ) -> (topology: ZipGlyphTopology, components: [ZipGlyphComponent]) {
        struct Component {
            let minX: Int
            let minY: Int
            let maxX: Int
            let maxY: Int
            let pixels: [(x: Int, y: Int)]
        }

        var vis = [Bool](repeating: false, count: width * height)
        var components: [Component] = []
        let minComponentPixels = max(4, Int((Double(totalForeground) * 0.08).rounded()))

        for y in 0..<height {
            for x in 0..<width {
                let startIdx = y * width + x
                guard fg[startIdx], !vis[startIdx] else { continue }

                vis[startIdx] = true
                var queue: [(x: Int, y: Int)] = [(x, y)]
                var head = 0
                var minX = x, maxX = x, minY = y, maxY = y

                while head < queue.count {
                    let p = queue[head]
                    head += 1

                    if p.x < minX { minX = p.x }
                    if p.x > maxX { maxX = p.x }
                    if p.y < minY { minY = p.y }
                    if p.y > maxY { maxY = p.y }

                    for dy in -1...1 {
                        let ny = p.y + dy
                        guard (0..<height).contains(ny) else { continue }
                        for dx in -1...1 {
                            let nx = p.x + dx
                            guard (0..<width).contains(nx) else { continue }
                            let nIdx = ny * width + nx
                            if fg[nIdx] && !vis[nIdx] {
                                vis[nIdx] = true
                                queue.append((nx, ny))
                            }
                        }
                    }
                }

                if queue.count >= minComponentPixels {
                    components.append(
                        Component(
                            minX: minX,
                            minY: minY,
                            maxX: maxX,
                            maxY: maxY,
                            pixels: queue
                        )
                    )
                }
            }
        }

        components.sort { $0.minX < $1.minX }

        var allHoles: [[ZipHoleInfo]] = []
        var centerYs: [Double] = []
        allHoles.reserveCapacity(components.count)
        centerYs.reserveCapacity(components.count)

        for comp in components {
            let compW = max(1, comp.maxX - comp.minX + 1)
            let compH = max(1, comp.maxY - comp.minY + 1)
            let denomY = Double(max(1, compH - 1))

            let sumY = comp.pixels.reduce(0.0) { $0 + Double($1.y - comp.minY) / denomY }
            centerYs.append(sumY / Double(max(1, comp.pixels.count)))

            let subW = compW + 2
            let subH = compH + 2
            let subCount = subW * subH
            var mask = [Bool](repeating: false, count: subCount)

            for p in comp.pixels {
                let sx = p.x - comp.minX + 1
                let sy = p.y - comp.minY + 1
                mask[sy * subW + sx] = true
            }

            var bgVis = [Bool](repeating: false, count: subCount)
            var bq: [Int] = [0]
            bgVis[0] = true
            var bHead = 0

            while bHead < bq.count {
                let idx = bq[bHead]
                bHead += 1
                let sx = idx % subW
                let sy = idx / subW

                let neighbors = [
                    (sx - 1, sy),
                    (sx + 1, sy),
                    (sx, sy - 1),
                    (sx, sy + 1)
                ]
                for (nx, ny) in neighbors {
                    guard (0..<subW).contains(nx), (0..<subH).contains(ny) else { continue }
                    let nIdx = ny * subW + nx
                    if !mask[nIdx] && !bgVis[nIdx] {
                        bgVis[nIdx] = true
                        bq.append(nIdx)
                    }
                }
            }

            var compHoleInfos: [ZipHoleInfo] = []
            for sy in 0..<subH {
                for sx in 0..<subW {
                    let idx = sy * subW + sx
                    guard !mask[idx], !bgVis[idx] else { continue }

                    bgVis[idx] = true
                    var hq: [Int] = [idx]
                    var hHead = 0
                    var minHY = Int.max
                    var maxHY = Int.min
                    var sumHY = 0.0

                    while hHead < hq.count {
                        let cIdx = hq[hHead]
                        hHead += 1
                        let cx = cIdx % subW
                        let cy = cIdx / subW
                        let relY = cy - 1

                        if relY < minHY { minHY = relY }
                        if relY > maxHY { maxHY = relY }
                        sumHY += Double(relY)

                        let neighbors = [
                            (cx - 1, cy),
                            (cx + 1, cy),
                            (cx, cy - 1),
                            (cx, cy + 1)
                        ]
                        for (nx, ny) in neighbors {
                            guard (0..<subW).contains(nx), (0..<subH).contains(ny) else { continue }
                            let nIdx = ny * subW + nx
                            if !mask[nIdx] && !bgVis[nIdx] {
                                bgVis[nIdx] = true
                                hq.append(nIdx)
                            }
                        }
                    }

                    if hq.count >= 2, maxHY >= minHY {
                        let holeCenterY = (sumHY / Double(hq.count)) / denomY
                        let holeHeightRatio = Double(maxHY - minHY + 1) / Double(compH)
                        compHoleInfos.append(
                            ZipHoleInfo(
                                centerY: holeCenterY,
                                heightRatio: holeHeightRatio
                            )
                        )
                    }
                }
            }

            compHoleInfos.sort { $0.centerY < $1.centerY }
            allHoles.append(compHoleInfos)
        }

        let extractedComponents = components.map { component in
            ZipGlyphComponent(
                minX: component.minX,
                minY: component.minY,
                maxX: component.maxX,
                maxY: component.maxY,
                xs: component.pixels.map(\.x),
                ys: component.pixels.map(\.y)
            )
        }

        return (
            topology: ZipGlyphTopology(
                componentCount: components.count,
                componentHoles: allHoles,
                componentCenterY: centerYs,
                aspectRatio: aspectRatio
            ),
            components: extractedComponents
        )
    }

    /// Crops a region and surrounds it with a generous margin of its average
    /// color so Vision recognizes isolated single-digit numbers cleanly.
    static func paddedCrop(
        of image: CGImage,
        rect: CGRect
    ) -> CGImage? {

        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let clamped = rect.integral.intersection(bounds)

        guard !clamped.isNull,
              clamped.width >= 4,
              clamped.height >= 4,
              let crop = image.cropping(to: clamped) else {
            return nil
        }

        let margin = max(crop.width, crop.height)
        let width = crop.width + margin * 2
        let height = crop.height + margin * 2
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue

        var average: [UInt8] = [255, 255, 255, 255]

        average.withUnsafeMutableBytes { buffer in
            guard let pixel = CGContext(
                data: buffer.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return
            }

            pixel.interpolationQuality = .medium
            pixel.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.setFillColor(
            red: CGFloat(average[0]) / 255,
            green: CGFloat(average[1]) / 255,
            blue: CGFloat(average[2]) / 255,
            alpha: 1
        )
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(
            crop,
            in: CGRect(
                x: margin,
                y: margin,
                width: crop.width,
                height: crop.height
            )
        )

        return context.makeImage()
    }
}
