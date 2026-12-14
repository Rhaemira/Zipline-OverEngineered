//
//  ZipBoardRecognitionService.swift
//  Zipline
//
//  Reads a Zip board from a photo or screenshot:
//  1. Decodes the photo upright (EXIF orientation applied).
//  2. Locates the board quadrilateral via grid-line projection & periodicity
//     (handling rounded borders, dark-on-black themes, and split-screen layouts),
//     falling back to Vision rectangle detection for angled camera photos.
//  3. Rectifies the board into a 1200×1200 square bitmap.
//  4. Estimates grid size via span-consistent median & minimum line support.
//  5. Evaluates each cell independently using:
//     - Radial badge polarity detection & perimeter flood-fill glyph isolation,
//     - Connected-component & interior-hole topological verification,
//     - Sequence-aware multi-candidate reconciliation across 1...N.
//  6. Detects walls via corner-referenced, 75th-percentile full-edge darkness contrast.
//

import CoreGraphics
import Foundation
import ImageIO
import Vision

nonisolated enum ZipBoardRecognitionError: LocalizedError, Sendable {
    case invalidImage
    case unsupportedBoardSize
    case rectificationFailed

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "The selected image could not be processed."
        case .unsupportedBoardSize:
            return "Choose a board size between 4×4 and 8×8."
        case .rectificationFailed:
            return "The board area couldn't be straightened. Move the corners so they sit on the corners of the board."
        }
    }
}

nonisolated struct ZipPreparedImage: @unchecked Sendable {
    let image: CGImage
    let quad: ZipQuad
    let estimatedSize: Int
}

nonisolated enum ZipBoardRecognitionService {

    private static let analysisSide = 480
    private static let boardSide = 1200

    // MARK: - Preparation

    static func prepare(imageData: Data) throws -> ZipPreparedImage {
        guard let image = ZipImageTools.uprightImage(
            from: imageData,
            maxPixelSize: 2400
        ) else {
            throw ZipBoardRecognitionError.invalidImage
        }

        if let gridMatch = detectGridQuad(in: image) {
            return ZipPreparedImage(
                image: image,
                quad: gridMatch.quad,
                estimatedSize: gridMatch.size
            )
        }

        let quad = detectRectangleQuad(in: image) ?? ZipQuad.centeredSquare(
            imageSize: CGSize(width: image.width, height: image.height)
        )

        let size = estimateBoardSize(in: image, quad: quad) ?? 6

        return ZipPreparedImage(
            image: image,
            quad: quad,
            estimatedSize: size
        )
    }

    static func detectQuad(in image: CGImage) -> ZipQuad? {
        if let gridMatch = detectGridQuad(in: image) {
            return gridMatch.quad
        }
        if let rectangle = detectRectangleQuad(in: image) {
            return rectangle
        }

        // Match Android's practical fallback: return a centered square crop
        // instead of failing completely. The alignment editor remains editable.
        return ZipQuad.centeredSquare(
            imageSize: CGSize(width: image.width, height: image.height)
        )
    }

    /// Detects an axis-aligned square puzzle grid directly from 2D edge projections
    /// and internal grid periodicity (`4...8`). Uses precomputed 1D projections so
    /// detection completes in ~1–3 ms even in unoptimized Debug builds.

    /// Port of Android's 2D grid-line detector. It evaluates line support
    /// inside every row/column, rejects cropped grids, then refines the best
    /// square candidate at two increasingly fine pixel scales.
    private static func detectAndroidGridQuad(
        in image: CGImage
    ) -> (quad: ZipQuad, size: Int)? {
        let originalWidth = image.width
        let originalHeight = image.height
        guard originalWidth >= 64, originalHeight >= 64 else { return nil }

        let maxDimension = max(originalWidth, originalHeight)
        let scale = Double(analysisSide) / Double(maxDimension)
        let width = max(32, Int((Double(originalWidth) * scale).rounded()))
        let height = max(32, Int((Double(originalHeight) * scale).rounded()))
        guard width >= 32, height >= 32 else { return nil }

        let gray = ZipImageTools.grayscale(image, width: width, height: height)
        guard gray.count >= width * height else { return nil }

        let nearlySquare = Double(abs(originalWidth - originalHeight)) <=
            Double(max(originalWidth, originalHeight)) * 0.08
        let pixelCount = width * height

        var horizontalGradient = [Double](repeating: 0, count: pixelCount)
        var verticalGradient = [Double](repeating: 0, count: pixelCount)

        // Soft-saturated directional edge maps.
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let left = x > 0
                    ? abs(Int(gray[row + x]) - Int(gray[row + x - 1])) : 0
                let right = x + 1 < width
                    ? abs(Int(gray[row + x + 1]) - Int(gray[row + x])) : 0
                let gradient = Double(max(left, right))
                let squared = gradient * gradient
                horizontalGradient[row + x] = squared / (squared + 100.0)

                let up = y > 0
                    ? abs(Int(gray[row + x]) - Int(gray[(y - 1) * width + x])) : 0
                let down = y + 1 < height
                    ? abs(Int(gray[(y + 1) * width + x]) - Int(gray[row + x])) : 0
                let vertical = Double(max(up, down))
                let verticalSquared = vertical * vertical
                verticalGradient[row + x] = verticalSquared / (verticalSquared + 100.0)
            }
        }

        // Preserve one-pixel lines by taking the maximum over a three-pixel
        // perpendicular neighbourhood.
        var verticalEdges = [Double](repeating: 0, count: pixelCount)
        var horizontalEdges = [Double](repeating: 0, count: pixelCount)
        for y in 0..<height {
            let row = y * width
            let previousRow = max(0, y - 1) * width
            let nextRow = min(height - 1, y + 1) * width
            for x in 0..<width {
                let left = max(0, x - 1)
                let right = min(width - 1, x + 1)
                verticalEdges[row + x] = max(
                    horizontalGradient[row + left],
                    max(horizontalGradient[row + x], horizontalGradient[row + right])
                )
                horizontalEdges[row + x] = max(
                    verticalGradient[previousRow + x],
                    max(verticalGradient[row + x], verticalGradient[nextRow + x])
                )
            }
        }

        // 2D prefix sums make strip queries O(1).
        let prefixWidth = width + 1
        let prefixCount = prefixWidth * (height + 1)
        var verticalPrefix = [Double](repeating: 0, count: prefixCount)
        var horizontalPrefix = [Double](repeating: 0, count: prefixCount)

        for y in 0..<height {
            var verticalRowSum = 0.0
            var horizontalRowSum = 0.0
            let sourceOffset = y * width
            let currentRow = (y + 1) * prefixWidth
            let previousRow = y * prefixWidth
            for x in 0..<width {
                verticalRowSum += verticalEdges[sourceOffset + x]
                horizontalRowSum += horizontalEdges[sourceOffset + x]
                verticalPrefix[currentRow + x + 1] =
                    verticalPrefix[previousRow + x + 1] + verticalRowSum
                horizontalPrefix[currentRow + x + 1] =
                    horizontalPrefix[previousRow + x + 1] + horizontalRowSum
            }
        }

        func bounded(_ value: Int, _ lower: Int, _ upper: Int) -> Int {
            min(upper, max(lower, value))
        }

        func meanVertical(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Double {
            let xa = bounded(x0, 0, width - 1)
            let xb = bounded(x1, xa + 1, width)
            let ya = bounded(y0, 0, height - 1)
            let yb = bounded(y1, ya + 1, height)
            let sum = verticalPrefix[yb * prefixWidth + xb]
                - verticalPrefix[ya * prefixWidth + xb]
                - verticalPrefix[yb * prefixWidth + xa]
                + verticalPrefix[ya * prefixWidth + xa]
            return sum / Double((xb - xa) * (yb - ya))
        }

        func meanHorizontal(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Double {
            let xa = bounded(x0, 0, width - 1)
            let xb = bounded(x1, xa + 1, width)
            let ya = bounded(y0, 0, height - 1)
            let yb = bounded(y1, ya + 1, height)
            let sum = horizontalPrefix[yb * prefixWidth + xb]
                - horizontalPrefix[ya * prefixWidth + xb]
                - horizontalPrefix[yb * prefixWidth + xa]
                + horizontalPrefix[ya * prefixWidth + xa]
            return sum / Double((xb - xa) * (yb - ya))
        }

        func median(_ values: inout [Double], count: Int) -> Double {
            guard count > 0 else { return 0 }
            // In-place insertion sort is faster than allocating a new sorted
            // array for each of the hundreds of thousands of candidate scores.
            for index in 1..<count {
                let value = values[index]
                var insertion = index
                while insertion > 0 && values[insertion - 1] > value {
                    values[insertion] = values[insertion - 1]
                    insertion -= 1
                }
                values[insertion] = value
            }
            return values[count / 2]
        }

        // Find plausible left/right edges in overlapping vertical bands.
        var leftRaw = Set<Int>()
        var rightRaw = Set<Int>()
        let leftLimit = bounded(Int(Double(width) * 0.34), 8, width / 2)
        let rightLimit = bounded(Int(Double(width) * 0.66), width / 2, width - 8)
        let bandHeight = min(height, max(24, Int((Double(width) * 0.55).rounded())))
        let bandStep = max(8, Int((Double(width) * 0.16).rounded()))

        var bandStarts: [Int] = []
        var bandStart = 0
        while bandStart + bandHeight <= height {
            bandStarts.append(bandStart)
            bandStart += bandStep
        }
        if bandStarts.isEmpty || bandStarts[bandStarts.count - 1] < height - bandHeight {
            bandStarts.append(max(0, height - bandHeight))
        }

        var columnBand = [Double](repeating: 0, count: width)
        for bandY0 in bandStarts {
            let bandY1 = min(height, bandY0 + bandHeight)
            for x in 0..<width {
                columnBand[x] = meanVertical(x, bandY0, x + 1, bandY1)
            }

            for x in (0..<leftLimit)
                .sorted(by: { columnBand[$0] > columnBand[$1] }).prefix(4)
                where columnBand[x] > 0.22 {
                leftRaw.insert(x)
            }
            if let first = (0..<leftLimit).first(where: { columnBand[$0] > 0.28 }) {
                leftRaw.insert(first)
            }

            for x in (rightLimit..<width)
                .sorted(by: { columnBand[$0] > columnBand[$1] }).prefix(4)
                where columnBand[x] > 0.22 {
                rightRaw.insert(x + 1)
            }
            if let first = stride(from: width - 1, through: rightLimit, by: -1)
                .first(where: { columnBand[$0] > 0.28 }) {
                rightRaw.insert(first + 1)
            }
        }

        if nearlySquare {
            leftRaw.formUnion([0, 1, 2])
            rightRaw.formUnion([width, width - 1, width - 2])
        }

        func deduplicated(_ values: [Int]) -> [Int] {
            var result: [Int] = []
            for value in values.sorted() {
                if result.last.map({ value - $0 >= 2 }) ?? true {
                    result.append(value)
                }
            }
            return result
        }

        let leftCandidates = deduplicated(Array(leftRaw))
        let rightCandidates = deduplicated(Array(rightRaw))
        guard !leftCandidates.isEmpty, !rightCandidates.isEmpty else { return nil }

        // Reused scratch arrays avoid per-candidate allocation.
        var segmentValues = [Double](repeating: 0, count: 8)
        var lineValues = [Double](repeating: 0, count: 8)
        var midValues = [Double](repeating: 0, count: 8)

        func scoreCandidate(
            left: Int,
            top: Int,
            right: Int,
            bottom: Int,
            divisions: Int
        ) -> Double {
            let boardWidth = right - left
            let boardHeight = bottom - top
            guard boardWidth > 0, boardHeight > 0 else { return -1e9 }
            let verticalStep = Double(boardWidth) / Double(divisions)
            let horizontalStep = Double(boardHeight) / Double(divisions)

            let innerY0 = top + max(2, Int((Double(boardHeight) * 0.03)))
            let innerY1 = bottom - max(2, Int((Double(boardHeight) * 0.03)))
            let innerX0 = left + max(2, Int((Double(boardWidth) * 0.03)))
            let innerX1 = right - max(2, Int((Double(boardWidth) * 0.03)))
            if innerY1 <= innerY0 + 8 || innerX1 <= innerX0 + 8 {
                return -1e9
            }

            // A) Internal vertical divider support, including every row.
            var minimumRowVertical = Double.greatestFiniteMagnitude
            for row in 0..<divisions {
                let rowY0 = bounded(
                    Int((Double(top) + (Double(row) + 0.18) * horizontalStep).rounded()),
                    0, height - 1
                )
                let rowY1 = bounded(
                    Int((Double(top) + (Double(row) + 0.82) * horizontalStep).rounded()),
                    rowY0 + 1, height
                )
                for line in 1..<divisions {
                    let x = bounded(
                        Int((Double(left) + Double(line) * verticalStep).rounded()),
                        0, width - 1
                    )
                    segmentValues[line - 1] = meanVertical(x, rowY0, x + 1, rowY1)
                }
                minimumRowVertical = min(
                    minimumRowVertical,
                    median(&segmentValues, count: divisions - 1)
                )
            }
            if minimumRowVertical < 0.14 { return -1e9 }

            var minimumVerticalLine = Double.greatestFiniteMagnitude
            for line in 1..<divisions {
                let x = bounded(
                    Int((Double(left) + Double(line) * verticalStep).rounded()),
                    0, width - 1
                )
                let support = meanVertical(x, innerY0, x + 1, innerY1)
                lineValues[line - 1] = support
                minimumVerticalLine = min(minimumVerticalLine, support)
            }
            let medianVerticalLine = median(&lineValues, count: divisions - 1)

            for column in 0..<divisions {
                let x = bounded(
                    Int((Double(left) + (Double(column) + 0.5) * verticalStep).rounded()),
                    0, width - 1
                )
                midValues[column] = meanVertical(x, innerY0, x + 1, innerY1)
            }
            let medianVerticalMid = median(&midValues, count: divisions)
            if medianVerticalLine <= medianVerticalMid + 0.12 ||
                minimumVerticalLine <= medianVerticalMid + 0.06 {
                return -1e9
            }

            // B) Internal horizontal divider support, including every column.
            var minimumColumnHorizontal = Double.greatestFiniteMagnitude
            for column in 0..<divisions {
                let columnX0 = bounded(
                    Int((Double(left) + (Double(column) + 0.18) * verticalStep).rounded()),
                    0, width - 1
                )
                let columnX1 = bounded(
                    Int((Double(left) + (Double(column) + 0.82) * verticalStep).rounded()),
                    columnX0 + 1, width
                )
                for line in 1..<divisions {
                    let y = bounded(
                        Int((Double(top) + Double(line) * horizontalStep).rounded()),
                        0, height - 1
                    )
                    segmentValues[line - 1] = meanHorizontal(columnX0, y, columnX1, y + 1)
                }
                minimumColumnHorizontal = min(
                    minimumColumnHorizontal,
                    median(&segmentValues, count: divisions - 1)
                )
            }
            if minimumColumnHorizontal < 0.14 { return -1e9 }

            var minimumHorizontalLine = Double.greatestFiniteMagnitude
            for line in 1..<divisions {
                let y = bounded(
                    Int((Double(top) + Double(line) * horizontalStep).rounded()),
                    0, height - 1
                )
                let support = meanHorizontal(innerX0, y, innerX1, y + 1)
                lineValues[line - 1] = support
                minimumHorizontalLine = min(minimumHorizontalLine, support)
            }
            let medianHorizontalLine = median(&lineValues, count: divisions - 1)

            for row in 0..<divisions {
                let y = bounded(
                    Int((Double(top) + (Double(row) + 0.5) * horizontalStep).rounded()),
                    0, height - 1
                )
                midValues[row] = meanHorizontal(innerX0, y, innerX1, y + 1)
            }
            let medianHorizontalMid = median(&midValues, count: divisions)
            if medianHorizontalLine <= medianHorizontalMid + 0.12 ||
                minimumHorizontalLine <= medianHorizontalMid + 0.06 {
                return -1e9
            }

            // C) Penalize borders that appear to continue outside the candidate.
            var outsidePenalty = 0.0
            if Double(top) >= horizontalStep * 0.75 {
                let y0 = bounded(
                    Int((Double(top) - 0.80 * horizontalStep).rounded()),
                    0, height - 1
                )
                let y1 = bounded(
                    Int((Double(top) - 0.20 * horizontalStep).rounded()),
                    y0 + 1, height
                )
                for line in 1..<divisions {
                    let x = bounded(
                        Int((Double(left) + Double(line) * verticalStep).rounded()),
                        0, width - 1
                    )
                    segmentValues[line - 1] = meanVertical(x, y0, x + 1, y1)
                }
                let extensionStrength = median(&segmentValues, count: divisions - 1)
                if extensionStrength > max(0.26, minimumRowVertical * 0.55) {
                    outsidePenalty += 0.90 * extensionStrength
                }
            }
            if Double(bottom) + horizontalStep * 0.75 <= Double(height) {
                let y0 = bounded(
                    Int((Double(bottom) + 0.20 * horizontalStep).rounded()),
                    0, height - 1
                )
                let y1 = bounded(
                    Int((Double(bottom) + 0.80 * horizontalStep).rounded()),
                    y0 + 1, height
                )
                for line in 1..<divisions {
                    let x = bounded(
                        Int((Double(left) + Double(line) * verticalStep).rounded()),
                        0, width - 1
                    )
                    segmentValues[line - 1] = meanVertical(x, y0, x + 1, y1)
                }
                let extensionStrength = median(&segmentValues, count: divisions - 1)
                if extensionStrength > max(0.26, minimumRowVertical * 0.55) {
                    outsidePenalty += 0.90 * extensionStrength
                }
            }
            if Double(left) >= verticalStep * 0.75 {
                let x0 = bounded(
                    Int((Double(left) - 0.80 * verticalStep).rounded()),
                    0, width - 1
                )
                let x1 = bounded(
                    Int((Double(left) - 0.20 * verticalStep).rounded()),
                    x0 + 1, width
                )
                for line in 1..<divisions {
                    let y = bounded(
                        Int((Double(top) + Double(line) * horizontalStep).rounded()),
                        0, height - 1
                    )
                    segmentValues[line - 1] = meanHorizontal(x0, y, x1, y + 1)
                }
                let extensionStrength = median(&segmentValues, count: divisions - 1)
                if extensionStrength > max(0.26, minimumColumnHorizontal * 0.55) {
                    outsidePenalty += 0.90 * extensionStrength
                }
            }
            if Double(right) + verticalStep * 0.75 <= Double(width) {
                let x0 = bounded(
                    Int((Double(right) + 0.20 * verticalStep).rounded()),
                    0, width - 1
                )
                let x1 = bounded(
                    Int((Double(right) + 0.80 * verticalStep).rounded()),
                    x0 + 1, width
                )
                for line in 1..<divisions {
                    let y = bounded(
                        Int((Double(top) + Double(line) * horizontalStep).rounded()),
                        0, height - 1
                    )
                    segmentValues[line - 1] = meanHorizontal(x0, y, x1, y + 1)
                }
                let extensionStrength = median(&segmentValues, count: divisions - 1)
                if extensionStrength > max(0.26, minimumColumnHorizontal * 0.55) {
                    outsidePenalty += 0.90 * extensionStrength
                }
            }

            // D) Outer grid border support.
            let topBorder = top <= 2 && nearlySquare
                ? 0.5
                : meanHorizontal(innerX0, max(0, top - 1), innerX1, min(height, top + 2))
            let bottomBorder = bottom >= height - 2 && nearlySquare
                ? 0.5
                : meanHorizontal(innerX0, max(0, bottom - 2), innerX1, min(height, bottom + 1))
            let leftBorder = left <= 2 && nearlySquare
                ? 0.5
                : meanVertical(max(0, left - 1), innerY0, min(width, left + 2), innerY1)
            let rightBorder = right >= width - 2 && nearlySquare
                ? 0.5
                : meanVertical(max(0, right - 2), innerY0, min(width, right + 1), innerY1)
            let borderBonus = 0.22 * (
                topBorder + bottomBorder + leftBorder + rightBorder
            )

            let horizontalContrast =
                0.55 * medianHorizontalLine + 0.45 * minimumHorizontalLine -
                medianHorizontalMid
            let verticalContrast =
                0.55 * medianVerticalLine + 0.45 * minimumVerticalLine -
                medianVerticalMid
            let floorBonus = 0.35 * (minimumRowVertical + minimumColumnHorizontal)
            let areaBonus = (Double(boardWidth) / Double(width)) * 0.16
            let centerError = abs(
                (Double(left + right) * 0.5 - Double(width) * 0.5) / Double(width)
            )
            let aspectError = abs(Double(boardHeight) / Double(boardWidth) - 1.0)
            let shapeBonus = -aspectError * 0.8 - centerError * 0.25

            return horizontalContrast + verticalContrast + floorBonus +
                borderBonus + areaBonus + shapeBonus - outsidePenalty
        }

        // Pass 1: coarse candidate scan.
        var bestScore = -1e9
        var bestBox: (left: Int, top: Int, right: Int, bottom: Int)?
        var bestDivisions = 6
        let yStep = height > 400 ? 2 : 1

        for left in leftCandidates {
            for right in rightCandidates {
                let boardWidth = right - left
                guard Double(boardWidth) >= Double(width) * 0.50,
                      boardWidth <= width else { continue }
                let centerError = abs(
                    (Double(left + right) * 0.5 - Double(width) * 0.5) /
                    Double(width)
                )
                guard centerError <= 0.14 else { continue }

                let innerX0 = left + max(3, Int(Double(boardWidth) * 0.04))
                let innerX1 = right - max(3, Int(Double(boardWidth) * 0.04))
                guard innerX1 > innerX0 + 8 else { continue }

                for heightScale in [0.97, 0.985, 1.0, 1.015, 1.03] {
                    let boardHeight = min(
                        height,
                        Int((Double(boardWidth) * heightScale).rounded())
                    )
                    guard Double(boardHeight) >= Double(width) * 0.48 else { continue }
                    let yEnd = height - boardHeight
                    guard yEnd >= 0 else { continue }

                    var top = 0
                    while top <= yEnd {
                        let bottom = top + boardHeight
                        let isFullCrop = nearlySquare && top <= 3 && bottom >= height - 3
                        if !isFullCrop {
                            let topBorder = meanHorizontal(
                                innerX0, max(0, top - 1), innerX1, min(height, top + 2)
                            )
                            let bottomBorder = meanHorizontal(
                                innerX0, max(0, bottom - 2), innerX1, min(height, bottom + 1)
                            )
                            if topBorder < 0.12 || bottomBorder < 0.12 {
                                top += yStep
                                continue
                            }
                        }

                        for divisions in 4...8 {
                            let score = scoreCandidate(
                                left: left,
                                top: top,
                                right: right,
                                bottom: bottom,
                                divisions: divisions
                            )
                            if score > bestScore {
                                bestScore = score
                                bestBox = (left, top, right, bottom)
                                bestDivisions = divisions
                            }
                        }
                        top += yStep
                    }
                }
            }
        }

        guard let coarse = bestBox else { return nil }

        // Pass 2: local coordinate refinement and neighbouring grid sizes.
        var refinedScore = -1e9
        var refinedBox = coarse
        var refinedDivisions = bestDivisions

        for candidateDivisions in max(4, bestDivisions - 1)...min(8, bestDivisions + 1) {
            for leftDelta in stride(from: -5, through: 5, by: 2) {
                for rightDelta in stride(from: -5, through: 5, by: 2) {
                    let left = coarse.left + leftDelta
                    let right = coarse.right + rightDelta
                    let boardWidth = right - left
                    guard left >= 0, right <= width,
                          Double(boardWidth) >= Double(width) * 0.50 else { continue }

                    for topDelta in stride(from: -5, through: 5, by: 2) {
                        for bottomDelta in stride(from: -5, through: 5, by: 2) {
                            let top = coarse.top + topDelta
                            let bottom = coarse.bottom + bottomDelta
                            let boardHeight = bottom - top
                            guard top >= 0, bottom <= height,
                                  Double(abs(boardHeight - boardWidth)) <= Double(boardWidth) * 0.06 else {
                                continue
                            }
                            let score = scoreCandidate(
                                left: left,
                                top: top,
                                right: right,
                                bottom: bottom,
                                divisions: candidateDivisions
                            )
                            if score > refinedScore {
                                refinedScore = score
                                refinedBox = (left, top, right, bottom)
                                refinedDivisions = candidateDivisions
                            }
                        }
                    }
                }
            }
        }

        // Single-pixel fine polish at the selected grid size.
        var fineBox = refinedBox
        var fineScore = refinedScore
        for leftDelta in -2...2 {
            for rightDelta in -2...2 {
                let left = refinedBox.left + leftDelta
                let right = refinedBox.right + rightDelta
                let boardWidth = right - left
                guard left >= 0, right <= width,
                      Double(boardWidth) >= Double(width) * 0.50 else { continue }

                for topDelta in -2...2 {
                    for bottomDelta in -2...2 {
                        let top = refinedBox.top + topDelta
                        let bottom = refinedBox.bottom + bottomDelta
                        let boardHeight = bottom - top
                        guard top >= 0, bottom <= height,
                              Double(abs(boardHeight - boardWidth)) <= Double(boardWidth) * 0.06 else {
                            continue
                        }
                        let score = scoreCandidate(
                            left: left,
                            top: top,
                            right: right,
                            bottom: bottom,
                            divisions: refinedDivisions
                        )
                        if score > fineScore {
                            fineScore = score
                            fineBox = (left, top, right, bottom)
                        }
                    }
                }
            }
        }

        let quad = ZipQuad(
            topLeft: CGPoint(
                x: CGFloat(fineBox.left) / CGFloat(width),
                y: CGFloat(fineBox.top) / CGFloat(height)
            ),
            topRight: CGPoint(
                x: CGFloat(fineBox.right) / CGFloat(width),
                y: CGFloat(fineBox.top) / CGFloat(height)
            ),
            bottomRight: CGPoint(
                x: CGFloat(fineBox.right) / CGFloat(width),
                y: CGFloat(fineBox.bottom) / CGFloat(height)
            ),
            bottomLeft: CGPoint(
                x: CGFloat(fineBox.left) / CGFloat(width),
                y: CGFloat(fineBox.bottom) / CGFloat(height)
            )
        )
        return (quad, refinedDivisions)
    }

    private static func detectGridQuad(in image: CGImage) -> (quad: ZipQuad, size: Int)? {
        if let androidMatch = detectAndroidGridQuad(in: image) {
            return androidMatch
        }

        let origW = image.width
        let origH = image.height
        guard origW >= 64, origH >= 64 else { return nil }

        let maxDim = max(origW, origH)
        let scale = 384.0 / Double(maxDim)
        let sw = max(32, Int((Double(origW) * scale).rounded()))
        let sh = max(32, Int((Double(origH) * scale).rounded()))

        let gray = ZipImageTools.grayscale(image, width: sw, height: sh)

        var gx = [Double](repeating: 0, count: sh * (sw - 1))
        for y in 0..<sh {
            let rowOff = y * sw
            let outOff = y * (sw - 1)
            for x in 0..<(sw - 1) {
                gx[outOff + x] = abs(Double(gray[rowOff + x + 1]) - Double(gray[rowOff + x]))
            }
        }

        var gy = [Double](repeating: 0, count: (sh - 1) * sw)
        for y in 0..<(sh - 1) {
            let rowA = y * sw
            let rowB = (y + 1) * sw
            let outOff = y * sw
            for x in 0..<sw {
                gy[outOff + x] = abs(Double(gray[rowB + x]) - Double(gray[rowA + x]))
            }
        }

        func percentile(_ values: inout [Double], _ q: Double) -> Double {
            guard !values.isEmpty else { return 0 }
            values.sort()
            let idx = min(values.count - 1, max(0, Int((Double(values.count - 1) * q).rounded())))
            return values[idx]
        }

        let yScan0 = Int(Double(sh) * 0.08)
        let yScan1 = Int(Double(sh) * 0.82)
        guard yScan1 > yScan0 + 8 else { return nil }

        var colProfile = [Double](repeating: 0, count: sw - 1)
        var scratch: [Double] = []
        scratch.reserveCapacity(max(sw, sh))

        for x in 0..<(sw - 1) {
            scratch.removeAll(keepingCapacity: true)
            for y in yScan0..<yScan1 {
                scratch.append(gx[y * (sw - 1) + x])
            }
            colProfile[x] = percentile(&scratch, 0.65)
        }

        let leftLim = max(8, Int(Double(sw) * 0.14))
        let rightLim = min(sw - 9, Int(Double(sw) * 0.86))
        guard rightLim > leftLim else { return nil }

        var xlSet = Set<Int>()
        for idx in (0..<leftLim).sorted(by: { colProfile[$0] > colProfile[$1] }).prefix(4) {
            xlSet.insert(idx)
        }
        for x in 0..<leftLim where colProfile[x] > 6.0 {
            xlSet.insert(x)
            break
        }

        var xrSet = Set<Int>()
        for idx in (rightLim..<(sw - 1)).sorted(by: { colProfile[$0] > colProfile[$1] }).prefix(4) {
            xrSet.insert(idx + 1)
        }
        for x in stride(from: sw - 2, through: rightLim, by: -1) where colProfile[x] > 6.0 {
            xrSet.insert(x + 1)
            break
        }

        let xlCands = xlSet.sorted()
        let xrCands = xrSet.sorted()

        var bestScore = -1e9
        var bestBox: (xl: Int, y0: Int, xr: Int, y1: Int)?
        var bestN = 6

        var rowEdge = [Double](repeating: 0, count: sh - 1)
        var rowEdgeHi = [Double](repeating: 0, count: sh - 1)
        var colTop = [Double](repeating: 0, count: sw - 1)
        var colBot = [Double](repeating: 0, count: sw - 1)

        func hasTopAndBottomVerticalLines(
            xl: Int,
            xr: Int,
            y0: Int,
            y1: Int,
            n: Int,
            hStep: Double,
            vStep: Double
        ) -> Bool {
            let topBandY0 = y0 + max(2, Int(hStep * 0.15))
            let topBandY1 = y0 + max(4, Int(hStep * 0.85))
            let botBandY0 = y1 - max(4, Int(hStep * 0.85))
            let botBandY1 = y1 - max(2, Int(hStep * 0.15))
            guard topBandY1 > topBandY0, botBandY1 > botBandY0 else { return false }

            for x in xl..<xr where x < sw - 1 {
                scratch.removeAll(keepingCapacity: true)
                for y in topBandY0..<topBandY1 {
                    scratch.append(gx[y * (sw - 1) + x])
                }
                colTop[x] = percentile(&scratch, 0.55)

                scratch.removeAll(keepingCapacity: true)
                for y in botBandY0..<botBandY1 {
                    scratch.append(gx[y * (sw - 1) + x])
                }
                colBot[x] = percentile(&scratch, 0.55)
            }

            var topVLines: [Double] = []
            var botVLines: [Double] = []
            for k in 1..<n {
                let center = Int((Double(xl) + Double(k) * vStep).rounded())
                var tPeak = 0.0
                var bPeak = 0.0
                for x in max(0, center - 1)...min(sw - 2, center + 1) {
                    tPeak = max(tPeak, colTop[x])
                    bPeak = max(bPeak, colBot[x])
                }
                topVLines.append(tPeak)
                botVLines.append(bPeak)
            }
            topVLines.sort()
            botVLines.sort()
            return topVLines[topVLines.count / 2] >= 3.0 && botVLines[botVLines.count / 2] >= 3.0
        }

        for xl in xlCands {
            for xr in xrCands {
                let bw = xr - xl
                guard Double(bw) >= Double(sw) * 0.72,
                      Double(bw) <= Double(sw) * 0.99 else { continue }

                let centerErr = abs((Double(xl + xr) * 0.5) - Double(sw) * 0.5) / Double(sw)
                guard centerErr <= 0.06 else { continue }

                let xIn0 = xl + max(3, Int(Double(bw) * 0.04))
                let xIn1 = xr - max(3, Int(Double(bw) * 0.04))
                guard xIn1 > xIn0 + 10 else { continue }

                // Computed once per (xl, xr) pair.
                for y in 0..<(sh - 1) {
                    scratch.removeAll(keepingCapacity: true)
                    let rowOff = y * sw
                    for x in xIn0..<xIn1 {
                        scratch.append(gy[rowOff + x])
                    }
                    scratch.sort()
                    let cnt = scratch.count
                    rowEdge[y] = scratch[min(cnt - 1, Int(Double(cnt - 1) * 0.60))]
                    rowEdgeHi[y] = scratch[min(cnt - 1, Int(Double(cnt - 1) * 0.85))]
                }

                for bhScale in [0.985, 1.0, 1.015] {
                    let bh = Int((Double(bw) * bhScale).rounded())
                    guard bh < sh - 8 else { continue }

                    let yStart = Int(Double(sh) * 0.04)
                    let yEnd = sh - bh - Int(Double(sh) * 0.04)
                    guard yEnd > yStart else { continue }

                    for y0 in stride(from: yStart, to: yEnd, by: 2) {
                        let y1 = y0 + bh

                        var topE = 0.0
                        for y in max(0, y0 - 1)...min(sh - 2, y0 + 1) {
                            topE = max(topE, rowEdgeHi[y])
                        }
                        var botE = 0.0
                        for y in max(0, y1 - 1)...min(sh - 2, y1 + 1) {
                            botE = max(botE, rowEdgeHi[y])
                        }
                        guard topE >= 5.0, botE >= 5.0 else { continue }

                        for n in 4...8 {
                            let hStep = Double(bh) / Double(n)
                            let vStep = Double(bw) / Double(n)

                            var hLines: [Double] = []
                            var hMids: [Double] = []
                            for k in 1..<n {
                                let center = Int((Double(y0) + Double(k) * hStep).rounded())
                                var peak = 0.0
                                for y in max(0, center - 1)...min(sh - 2, center + 1) {
                                    peak = max(peak, rowEdge[y])
                                }
                                hLines.append(peak)
                            }
                            for k in 0..<n {
                                let mid = min(sh - 2, max(0, Int((Double(y0) + (Double(k) + 0.5) * hStep).rounded())))
                                hMids.append(rowEdge[mid])
                            }
                            hLines.sort()
                            hMids.sort()
                            let minHLine = hLines[0]
                            let medHLine = hLines[hLines.count / 2]
                            let medHMid = hMids[hMids.count / 2]
                            guard medHLine > medHMid + 1.5, minHLine > medHMid + 0.8 else { continue }

                            var vLines: [Double] = []
                            var vMids: [Double] = []
                            for k in 1..<n {
                                let center = Int((Double(xl) + Double(k) * vStep).rounded())
                                var peak = 0.0
                                for x in max(0, center - 1)...min(sw - 2, center + 1) {
                                    peak = max(peak, colProfile[x])
                                }
                                vLines.append(peak)
                            }
                            for k in 0..<n {
                                let mid = min(sw - 2, max(0, Int((Double(xl) + (Double(k) + 0.5) * vStep).rounded())))
                                vMids.append(colProfile[mid])
                            }
                            vLines.sort()
                            vMids.sort()
                            let minVLine = vLines[0]
                            let medVLine = vLines[vLines.count / 2]
                            let medVMid = vMids[vMids.count / 2]
                            guard medVLine > medVMid + 1.2, minVLine > medVMid + 0.6 else { continue }

                            var outsidePenalty = 0.0
                            if Double(y0) - hStep >= 2 {
                                let yk = Int((Double(y0) - hStep).rounded())
                                var extTop = 0.0
                                for y in max(0, yk - 1)...min(sh - 2, yk + 1) {
                                    extTop = max(extTop, rowEdge[y])
                                }
                                if extTop > medHMid + 2.0 && extTop > 0.5 * medHLine {
                                    outsidePenalty += 0.65
                                }
                            }
                            if Double(y1) + hStep < Double(sh - 2) {
                                let yk = Int((Double(y1) + hStep).rounded())
                                var extBot = 0.0
                                for y in max(0, yk - 1)...min(sh - 2, yk + 1) {
                                    extBot = max(extBot, rowEdge[y])
                                }
                                if extBot > medHMid + 2.0 && extBot > 0.5 * medHLine {
                                    outsidePenalty += 0.65
                                }
                            }

                            let hContrast = (0.5 * medHLine + 0.5 * minHLine - medHMid) / (medHLine + medHMid + 1.0)
                            let vContrast = (0.5 * medVLine + 0.5 * minVLine - medVMid) / (medVLine + medVMid + 1.0)
                            let areaBonus = (Double(bw) / Double(sw)) * 0.25
                            let squareBonus = -abs(bhScale - 1.0) * 1.0 - centerErr * 0.5

                            let score = hContrast + vContrast + areaBonus + squareBonus - outsidePenalty
                            if score > bestScore,
                               hasTopAndBottomVerticalLines(
                                xl: xl,
                                xr: xr,
                                y0: y0,
                                y1: y1,
                                n: n,
                                hStep: hStep,
                                vStep: vStep
                               ) {
                                bestScore = score
                                bestBox = (xl, y0, xr, y1)
                                bestN = n
                            }
                        }
                    }
                }
            }
        }

        guard let box = bestBox else { return nil }

        // Fine 1px refinement around the detected box bounds.
        var bestRefScore = -1e9
        var bestRef = box

        for dxl in -3...3 {
            for dxr in -3...3 {
                let xl = box.xl + dxl
                let xr = box.xr + dxr
                let bw = xr - xl
                guard xl >= 1, xr < sw - 1, Double(bw) >= Double(sw) * 0.70 else { continue }

                let xIn0 = xl + max(3, Int(Double(bw) * 0.04))
                let xIn1 = xr - max(3, Int(Double(bw) * 0.04))
                guard xIn1 > xIn0 + 8 else { continue }

                for y in 0..<(sh - 1) {
                    scratch.removeAll(keepingCapacity: true)
                    let rowOff = y * sw
                    for x in xIn0..<xIn1 {
                        scratch.append(gy[rowOff + x])
                    }
                    scratch.sort()
                    let cnt = scratch.count
                    rowEdge[y] = scratch[min(cnt - 1, Int(Double(cnt - 1) * 0.60))]
                    rowEdgeHi[y] = scratch[min(cnt - 1, Int(Double(cnt - 1) * 0.85))]
                }

                for dy0 in -3...3 {
                    for dy1 in -3...3 {
                        let y0 = box.y0 + dy0
                        let y1 = box.y1 + dy1
                        let bh = y1 - y0
                        guard y0 >= 1, y1 < sh - 1, Double(abs(bh - bw)) <= Double(bw) * 0.04 else { continue }

                        let hStep = Double(bh) / Double(bestN)
                        let vStep = Double(bw) / Double(bestN)

                        var hSum = 0.0
                        var vSum = 0.0
                        for k in 1..<bestN {
                            let yc = Int((Double(y0) + Double(k) * hStep).rounded())
                            var hp = 0.0
                            for y in max(0, yc - 1)...min(sh - 2, yc + 1) { hp = max(hp, rowEdge[y]) }
                            hSum += hp

                            let xc = Int((Double(xl) + Double(k) * vStep).rounded())
                            var vp = 0.0
                            for x in max(0, xc - 1)...min(sw - 2, xc + 1) { vp = max(vp, colProfile[x]) }
                            vSum += vp
                        }

                        let meanLines = (hSum + vSum) / Double(bestN - 1)
                        let borderStrength = 0.25 * (rowEdgeHi[y0] + rowEdgeHi[y1])
                        let sc = meanLines + borderStrength

                        if sc > bestRefScore {
                            bestRefScore = sc
                            bestRef = (xl, y0, xr, y1)
                        }
                    }
                }
            }
        }

        let x0 = CGFloat(bestRef.xl) / CGFloat(sw)
        let y0 = CGFloat(bestRef.y0) / CGFloat(sh)
        let x1 = CGFloat(bestRef.xr) / CGFloat(sw)
        let y1 = CGFloat(bestRef.y1) / CGFloat(sh)

        let quad = ZipQuad(
            topLeft: CGPoint(x: x0, y: y0),
            topRight: CGPoint(x: x1, y: y0),
            bottomRight: CGPoint(x: x1, y: y1),
            bottomLeft: CGPoint(x: x0, y: y1)
        )

        return (quad, bestN)
    }

    private static func detectRectangleQuad(in image: CGImage) -> ZipQuad? {
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.6
        request.maximumAspectRatio = 1.0
        request.minimumSize = 0.2
        request.minimumConfidence = 0.4
        request.maximumObservations = 12
        request.quadratureTolerance = 25

        let handler = VNImageRequestHandler(
            cgImage: image,
            orientation: .up,
            options: [:]
        )

        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let dx = (a.x - b.x) * width
            let dy = (a.y - b.y) * height
            return (dx * dx + dy * dy).squareRoot()
        }

        var best: (quad: ZipQuad, score: CGFloat)?

        for observation in request.results ?? [] {
            func flip(_ point: CGPoint) -> CGPoint {
                CGPoint(x: point.x, y: 1 - point.y)
            }

            let quad = ZipQuad(
                topLeft: flip(observation.topLeft),
                topRight: flip(observation.topRight),
                bottomRight: flip(observation.bottomRight),
                bottomLeft: flip(observation.bottomLeft)
            )

            let top = distance(quad.topLeft, quad.topRight)
            let bottom = distance(quad.bottomLeft, quad.bottomRight)
            let left = distance(quad.topLeft, quad.bottomLeft)
            let right = distance(quad.topRight, quad.bottomRight)

            let horizontal = (top + bottom) / 2
            let vertical = (left + right) / 2

            guard horizontal > 0, vertical > 0 else { continue }

            let squareness = min(horizontal, vertical) / max(horizontal, vertical)
            guard squareness > 0.8 else { continue }

            let score = horizontal * vertical * pow(squareness, 4)

            if best == nil || score > best!.score {
                best = (quad, score)
            }
        }

        return best?.quad
    }

    /// Estimates the grid dimension (4...8) using span-consistent 60th-percentile
    /// edge profiles and minimum-line support so localized walls and digits cannot
    /// outvote faint full-span grid lines.
    static func estimateBoardSize(
        in image: CGImage,
        quad: ZipQuad
    ) -> Int? {

        guard let board = ZipImageTools.rectify(
            image,
            quad: quad,
            side: analysisSide
        ) else {
            return nil
        }

        let side = analysisSide
        let gray = ZipImageTools.grayscale(board, side: side)
        let margin = Int(Double(side) * 0.04)

        var colProfile = [Double](repeating: 0, count: side - 1)
        var rowProfile = [Double](repeating: 0, count: side - 1)
        var scratch: [Double] = []
        scratch.reserveCapacity(side)

        for x in 0..<(side - 1) {
            scratch.removeAll(keepingCapacity: true)
            for y in margin..<(side - margin) {
                let rowOff = y * side
                scratch.append(abs(Double(gray[rowOff + x + 1]) - Double(gray[rowOff + x])))
            }
            scratch.sort()
            colProfile[x] = scratch[min(scratch.count - 1, Int(Double(scratch.count - 1) * 0.60))]
        }

        for y in 0..<(side - 1) {
            scratch.removeAll(keepingCapacity: true)
            let rowA = y * side
            let rowB = (y + 1) * side
            for x in margin..<(side - margin) {
                scratch.append(abs(Double(gray[rowB + x]) - Double(gray[rowA + x])))
            }
            scratch.sort()
            rowProfile[y] = scratch[min(scratch.count - 1, Int(Double(scratch.count - 1) * 0.60))]
        }

        var bestSize: Int?
        var bestScore = 0.05

        for size in 4...8 {
            let step = Double(side) / Double(size)

            var vLines: [Double] = []
            var vMids: [Double] = []
            var hLines: [Double] = []
            var hMids: [Double] = []

            for line in 1..<size {
                let pos = Int((Double(line) * step).rounded())
                var vPeak = 0.0
                var hPeak = 0.0
                for idx in max(0, pos - 1)...min(side - 2, pos + 1) {
                    vPeak = max(vPeak, colProfile[idx])
                    hPeak = max(hPeak, rowProfile[idx])
                }
                vLines.append(vPeak)
                hLines.append(hPeak)
            }

            for idx in 0..<size {
                let mid = min(side - 2, max(0, Int(((Double(idx) + 0.5) * step).rounded())))
                vMids.append(colProfile[mid])
                hMids.append(rowProfile[mid])
            }

            vLines.sort()
            vMids.sort()
            hLines.sort()
            hMids.sort()

            let vMed = vLines[vLines.count / 2]
            let vMin = vLines[0]
            let vmMed = vMids[vMids.count / 2]

            let hMed = hLines[hLines.count / 2]
            let hMin = hLines[0]
            let hmMed = hMids[hMids.count / 2]

            let vScore = (0.5 * vMed + 0.5 * vMin - vmMed) / (vMed + vmMed + 1.0)
            let hScore = (0.5 * hMed + 0.5 * hMin - hmMed) / (hMed + hmMed + 1.0)
            let totalScore = vScore + hScore

            if totalScore > bestScore {
                bestScore = totalScore
                bestSize = size
            }
        }

        return bestSize
    }

    // MARK: - Recognition

    static func recognize(
        image: CGImage,
        quad: ZipQuad,
        boardSize: Int
    ) async throws -> RecognizedBoard {

        guard (4...8).contains(boardSize) else {
            throw ZipBoardRecognitionError.unsupportedBoardSize
        }

        guard let board = ZipImageTools.rectify(
            image,
            quad: quad,
            side: boardSide
        ) else {
            throw ZipBoardRecognitionError.rectificationFailed
        }

        let gray = ZipImageTools.grayscale(board, side: analysisSide)
        let maxNumber = boardSize * boardSize
        let customWords = (1...maxNumber).map(String.init)

        let contrastCells = Set(
            cellsWithContrast(
                gray: gray,
                side: analysisSide,
                boardSize: boardSize
            )
        )

        var allCells: [GridPoint] = []
        allCells.reserveCapacity(maxNumber)
        for row in 0..<boardSize {
            for column in 0..<boardSize {
                allCells.append(GridPoint(row: row, column: column))
            }
        }

        let cellCandidates = await recognizeCells(
            allCells,
            contrastCells: contrastCells,
            in: board,
            boardSize: boardSize,
            maxNumber: maxNumber,
            customWords: customWords,
            maxConcurrency: ZipWorkerPool.workerCount
        )

        // Sequence-aware global reconciliation across 1...N.
        let (checkpoints, hadConflict) = reconcileCheckpoints(
            from: cellCandidates,
            maxNumber: maxNumber
        )

        var notes: [String] = []

        if hadConflict {
            notes.append("Resolved overlapping number readings using sequence order.")
        }

        if checkpoints.isEmpty {
            notes.append("No numbers were detected. Tap cells to place checkpoints manually.")
        } else if let highest = checkpoints.keys.max() {
            let absent = (1...highest).filter { checkpoints[$0] == nil }
            if !absent.isEmpty {
                let list = absent.map(String.init).joined(separator: ", ")
                notes.append("Missing checkpoint \(list). Tap the right cell to add it.")
            }
        }

        // Walls (best effort).
        var walls = detectWalls(
            gray: gray,
            side: analysisSide,
            boardSize: boardSize
        )

        if walls.count > maxNumber / 2 {
            walls = []
        } else if !walls.isEmpty {
            notes.append("Detected \(walls.count) wall\(walls.count == 1 ? "" : "s"). Verify in Walls mode.")
        }

        return RecognizedBoard(
            size: boardSize,
            checkpoints: checkpoints,
            walls: walls,
            notes: notes
        )
    }

    // MARK: - Cell-by-Cell Recognition

    private nonisolated struct NumberCandidate: Sendable {
        let number: Int
        let confidence: Float
    }

    private static func recognizeCells(
        _ cells: [GridPoint],
        contrastCells: Set<GridPoint>,
        in board: CGImage,
        boardSize: Int,
        maxNumber: Int,
        customWords: [String],
        maxConcurrency: Int
    ) async -> [GridPoint: [NumberCandidate]] {

        let cellSize = CGFloat(board.width) / CGFloat(boardSize)

        let mapped = (try? await ZipWorkerPool.map(cells, maxWorkers: maxConcurrency) { cell -> (GridPoint, [NumberCandidate])? in
            if Task.isCancelled { return nil }

            return autoreleasepool {
                let cellRect = CGRect(
                    x: CGFloat(cell.column) * cellSize,
                    y: CGFloat(cell.row) * cellSize,
                    width: cellSize,
                    height: cellSize
                )

                let isolated = ZipImageTools.isolatedGlyph(
                    from: board,
                    cellRect: cellRect
                )

                // Skip blank tiles that fail both glyph isolation and contrast checks.
                if isolated == nil && !contrastCells.contains(cell) {
                    return nil
                }

                var bestByNumber: [Int: Float] = [:]

                func record(
                    _ candidates: [NumberCandidate],
                    weight: Float,
                    topology: ZipGlyphTopology?
                ) {
                    var expanded = candidates

                    if let topology,
                       let lastHoles = topology.componentHoles.last,
                       lastHoles.count == 1,
                       let hole = lastHoles.first,
                       hole.heightRatio < 0.55 {
                        let isBottomLoop = hole.centerY > 0.55
                        let isTopLoop = hole.centerY < 0.45

                        if isBottomLoop || isTopLoop {
                            let expectedLastDigit = isBottomLoop ? 6 : 9
                            let oppositeLastDigit = isBottomLoop ? 9 : 6

                            for item in candidates where (1...maxNumber).contains(item.number) {
                                let lastDigit = item.number % 10
                                if lastDigit == oppositeLastDigit {
                                    let twin = (item.number / 10) * 10 + expectedLastDigit
                                    if (1...maxNumber).contains(twin) {
                                        expanded.append(
                                            NumberCandidate(
                                                number: twin,
                                                confidence: item.confidence
                                            )
                                        )
                                    }
                                }
                            }
                        }
                    }

                    for item in expanded where (1...maxNumber).contains(item.number) {
                        let topoBoost = topology.map { shapeMultiplier(for: item.number, topology: $0) } ?? 1.0
                        let score = item.confidence * weight * topoBoost
                        if let existing = bestByNumber[item.number], existing >= score {
                            continue
                        }
                        bestByNumber[item.number] = score
                    }
                }

                // Android's offline 12×16 template classifier runs first.
                // This keeps number reading functional when the host OCR framework
                // is absent or only partially implemented (as on some iDroid builds).
                if let isolated {
                    let offlineReads = classifyGlyphOffline(
                        isolated,
                        maxNumber: maxNumber
                    ).map {
                        NumberCandidate(
                            number: $0.number,
                            confidence: $0.confidence * 0.96
                        )
                    }
                    record(offlineReads, weight: 1.0, topology: nil)
                }

                // Primary pass: fast recognition on sharp 2× upscaled glyph
                if let isolated {
                    if let fastReads = try? readSingleCell(
                        in: isolated.image,
                        customWords: customWords,
                        level: .fast
                    ) {
                        record(fastReads, weight: 1.05, topology: isolated.topology)
                    }

                    if (bestByNumber.values.max() ?? 0) < 0.72,
                       let accurateReads = try? readSingleCell(
                        in: isolated.image,
                        customWords: customWords,
                        level: .accurate
                       ) {
                        record(accurateReads, weight: 1.08, topology: isolated.topology)
                    }
                }

                // Secondary pass: tight inner-core crop when primary pass was empty or low confidence
                let topConfidence = bestByNumber.values.max() ?? 0
                if topConfidence < 0.72 {
                    let innerRect = cellRect.insetBy(
                        dx: cellSize * 0.24,
                        dy: cellSize * 0.24
                    )

                    if let padded = ZipImageTools.paddedCrop(of: board, rect: innerRect) {
                        if let reads = try? readSingleCell(
                            in: padded,
                            customWords: customWords,
                            level: .fast
                        ) {
                            record(reads, weight: 0.90, topology: isolated?.topology)
                        }

                        if (bestByNumber.values.max() ?? 0) < 0.65,
                           let boosted = ZipImageTools.enhancedForOCR(padded, invert: false),
                           let reads = try? readSingleCell(
                            in: boosted,
                            customWords: customWords,
                            level: .accurate
                           ) {
                            record(reads, weight: 0.86, topology: isolated?.topology)
                        }
                    }
                }

                guard !bestByNumber.isEmpty else { return nil }

                let ranked = bestByNumber
                    .map { NumberCandidate(number: $0.key, confidence: $0.value) }
                    .sorted { $0.confidence > $1.confidence }

                return (cell, ranked)
            }
        }) ?? []

        var output: [GridPoint: [NumberCandidate]] = [:]
        for case let (cell, candidates)? in mapped {
            output[cell] = candidates
        }
        return output
    }

    /// Computes a topological consistency multiplier comparing each digit's enclosed
    /// loop count, loop vertical position (`6` bottom loop vs `9` top loop vs `0`
    /// full-height centered loop), and ink center-of-mass against the isolated glyph.
    private static func shapeMultiplier(
        for number: Int,
        topology: ZipGlyphTopology
    ) -> Float {
        let digits = String(number).compactMap(\.wholeNumberValue)
        guard !digits.isEmpty else { return 1.0 }

        var mult: Float = 1.0

        // 1. Digit count vs connected component count & aspect ratio
        if digits.count == 2 {
            if topology.componentCount == 2 && topology.aspectRatio >= 0.95 {
                mult *= 1.22
            } else if topology.componentCount == 1 && topology.aspectRatio < 0.82 {
                mult *= 0.45
            }
        } else if digits.count == 1 {
            if topology.componentCount == 1 && topology.aspectRatio <= 0.88 {
                mult *= 1.12
            } else if topology.componentCount == 2 && topology.aspectRatio >= 1.02 {
                mult *= 0.45
            }
        }

        // 2. Per-digit hole count, loop vertical position (`6` vs `9` vs `0`), and mass balance
        guard topology.componentCount == digits.count,
              topology.componentHoles.count == digits.count,
              topology.componentCenterY.count == digits.count else {
            return mult
        }

        for (index, digit) in digits.enumerated() {
            let holes = topology.componentHoles[index]
            let inkCenterY = topology.componentCenterY[index]

            switch digit {
            case 8:
                if holes.count == 2 {
                    mult *= 1.25
                } else {
                    mult *= 0.55
                }

            case 6:
                if holes.count == 1, let hole = holes.first {
                    if hole.centerY > 0.55 && hole.heightRatio < 0.55 {
                        // Loop sits in the bottom half -> confirmed `6`
                        mult *= 1.38
                    } else if hole.centerY < 0.45 {
                        // Loop sits in the top half -> this is a `9`, not a `6`
                        mult *= 0.18
                    } else {
                        // Tall centered oval -> `0`
                        mult *= 0.25
                    }
                } else if holes.isEmpty {
                    // Fallback when a thin-stroke `6` has a 1px gap in its bowl
                    if inkCenterY > 0.505 {
                        mult *= 1.12
                    } else if inkCenterY < 0.490 {
                        mult *= 0.50
                    }
                } else {
                    mult *= 0.55
                }

            case 9:
                if holes.count == 1, let hole = holes.first {
                    if hole.centerY < 0.45 && hole.heightRatio < 0.55 {
                        // Loop sits in the top half -> confirmed `9`
                        mult *= 1.38
                    } else if hole.centerY > 0.55 {
                        // Loop sits in the bottom half -> this is a `6`, not a `9`
                        mult *= 0.18
                    } else {
                        // Tall centered oval -> `0`
                        mult *= 0.25
                    }
                } else if holes.isEmpty {
                    // Fallback when a thin-stroke `9` has a 1px gap in its bowl
                    if inkCenterY < 0.495 {
                        mult *= 1.12
                    } else if inkCenterY > 0.510 {
                        mult *= 0.50
                    }
                } else {
                    mult *= 0.55
                }

            case 0:
                if holes.count == 1, let hole = holes.first {
                    if (0.43...0.57).contains(hole.centerY) && hole.heightRatio >= 0.52 {
                        mult *= 1.30
                    } else {
                        mult *= 0.25
                    }
                } else {
                    mult *= 0.55
                }

            case 4:
                if holes.count <= 1 {
                    mult *= 1.10
                } else {
                    mult *= 0.55
                }

            default: // 1, 2, 3, 5, 7
                if holes.isEmpty {
                    mult *= 1.12
                } else {
                    mult *= 0.55
                }
            }
        }

        return mult
    }


    // MARK: - Offline glyph recognition

    /// Template-based recognition mirrors the Android implementation and does
    /// not require Vision or an on-device OCR model.
    private static func classifyGlyphOffline(
        _ extracted: ZipIsolatedGlyph,
        maxNumber: Int
    ) -> [NumberCandidate] {
        let components = extracted.components
        guard !components.isEmpty, components.count <= 2 else { return [] }

        let componentScores = components.enumerated().map { index, component in
            classifySingleComponent(
                component,
                holes: extracted.topology.componentHoles.indices.contains(index)
                    ? extracted.topology.componentHoles[index] : [],
                centerY: extracted.topology.componentCenterY.indices.contains(index)
                    ? extracted.topology.componentCenterY[index] : 0.5
            )
        }

        var candidates: [NumberCandidate] = []

        if components.count == 1 {
            for item in componentScores[0] where item.digit >= 1 && item.digit <= maxNumber {
                guard item.score >= 0.35 else { continue }
                let boosted = item.score * shapeMultiplier(
                    for: item.digit,
                    topology: extracted.topology
                )
                candidates.append(NumberCandidate(number: item.digit, confidence: boosted))
            }
        } else {
            let first = components[0]
            let second = components[1]
            let firstHeight = first.maxY - first.minY + 1
            let secondHeight = second.maxY - second.minY + 1
            let heightRatio = Double(min(firstHeight, secondHeight)) /
                Double(max(1, max(firstHeight, secondHeight)))

            // Two connected components are treated as a two-digit checkpoint
            // only when their glyph heights are reasonably consistent.
            guard heightRatio >= 0.55 else { return [] }

            for left in componentScores[0].prefix(3) where (1...6).contains(left.digit) {
                for right in componentScores[1].prefix(3) {
                    let number = left.digit * 10 + right.digit
                    guard (10...maxNumber).contains(number) else { continue }
                    let confidence = sqrt(left.score * right.score) *
                        shapeMultiplier(for: number, topology: extracted.topology)
                    if confidence >= 0.35 {
                        candidates.append(
                            NumberCandidate(number: number, confidence: confidence)
                        )
                    }
                }
            }
        }

        return candidates.sorted { $0.confidence > $1.confidence }
    }

    private static func classifySingleComponent(
        _ component: ZipGlyphComponent,
        holes: [ZipHoleInfo],
        centerY: Double
    ) -> [(digit: Int, score: Float)] {
        let componentWidth = max(1, component.maxX - component.minX + 1)
        let componentHeight = max(1, component.maxY - component.minY + 1)
        let aspect = Double(componentWidth) / Double(componentHeight)

        // Normalize into the same 12×16 grid used by Android.
        let gridWidth = 12
        let gridHeight = 16
        var grid = [Float](repeating: 0, count: gridWidth * gridHeight)

        for index in 0..<component.count {
            let normalizedX = (Float(component.xs[index] - component.minX) + 0.5) /
                Float(componentWidth) * Float(gridWidth)
            let normalizedY = (Float(component.ys[index] - component.minY) + 0.5) /
                Float(componentHeight) * Float(gridHeight)
            let x = min(gridWidth - 1, max(0, Int(normalizedX)))
            let y = min(gridHeight - 1, max(0, Int(normalizedY)))
            grid[y * gridWidth + x] = 1
        }

        // Fill small holes introduced by upscaling sparse, low-resolution glyphs.
        if componentWidth < gridWidth || componentHeight < gridHeight {
            var mask = [Bool](repeating: false, count: componentWidth * componentHeight)
            for index in 0..<component.count {
                let x = component.xs[index] - component.minX
                let y = component.ys[index] - component.minY
                mask[y * componentWidth + x] = true
            }

            for y in 0..<gridHeight {
                let sourceY = min(
                    componentHeight - 1,
                    max(0, Int(((Double(y) + 0.5) / Double(gridHeight) * Double(componentHeight))))
                )
                for x in 0..<gridWidth {
                    let sourceX = min(
                        componentWidth - 1,
                        max(0, Int(((Double(x) + 0.5) / Double(gridWidth) * Double(componentWidth))))
                    )
                    if mask[sourceY * componentWidth + sourceX] {
                        grid[y * gridWidth + x] = 1
                    }
                }
            }
        }

        // A soft 3×3 dilation makes matching tolerant of minor stroke-width shifts.
        var soft = [Float](repeating: 0, count: gridWidth * gridHeight)
        for y in 0..<gridHeight {
            for x in 0..<gridWidth {
                var best = grid[y * gridWidth + x]
                for dy in -1...1 {
                    let neighborY = y + dy
                    guard (0..<gridHeight).contains(neighborY) else { continue }
                    for dx in -1...1 {
                        let neighborX = x + dx
                        guard (0..<gridWidth).contains(neighborX) else { continue }
                        let weight: Float = dx == 0 && dy == 0 ? 1 : 0.45
                        best = max(best, grid[neighborY * gridWidth + neighborX] * weight)
                    }
                }
                soft[y * gridWidth + x] = best
            }
        }

        var ranked: [(digit: Int, score: Float)] = []
        ranked.reserveCapacity(10)

        for digit in 0...9 {
            guard digitTemplateRows.indices.contains(digit) else { continue }
            let bestCosine = digitTemplates[digit]
                .map { cosineSimilarity(soft, $0) }
                .max() ?? 0

            var structural: Float = 1
            switch digit {
            case 1:
                if aspect < 0.48 && holes.isEmpty {
                    structural *= 1.18
                } else if aspect < 0.62 && holes.isEmpty {
                    structural *= 1.08
                } else if aspect > 0.72 {
                    structural *= 0.55
                } else {
                    structural *= 0.90
                }
            case 0:
                structural *= holes.count == 1 &&
                    holes[0].centerY >= 0.38 && holes[0].centerY <= 0.62 &&
                    holes[0].heightRatio >= 0.45 ? 1.18 : 0.45
            case 6:
                if holes.count == 1 {
                    if holes[0].centerY > 0.54 {
                        structural *= 1.22
                    } else if holes[0].centerY < 0.45 {
                        structural *= 0.25
                    } else {
                        structural *= 0.70
                    }
                } else if holes.isEmpty && centerY > 0.505 {
                    structural *= 1.05
                } else {
                    structural *= 0.70
                }
            case 9:
                if holes.count == 1 {
                    if holes[0].centerY < 0.46 {
                        structural *= 1.22
                    } else if holes[0].centerY > 0.55 {
                        structural *= 0.25
                    } else {
                        structural *= 0.70
                    }
                } else if holes.isEmpty && centerY < 0.495 {
                    structural *= 1.05
                } else {
                    structural *= 0.70
                }
            case 8:
                structural *= holes.count == 2 ? 1.24 : 0.58
            case 4:
                structural *= holes.count <= 1 && aspect >= 0.48 ? 1.04 : 0.60
            default:
                structural *= holes.isEmpty && aspect >= 0.42 ? 1.05 : 0.68
            }

            ranked.append((
                digit: digit,
                score: min(1.35, max(0, bestCosine * structural))
            ))
        }

        return ranked.sorted { $0.score > $1.score }
    }

    private static func cosineSimilarity(_ first: [Float], _ second: [Float]) -> Float {
        guard first.count == second.count else { return 0 }
        var dot: Float = 0
        var normFirst: Float = 0
        var normSecond: Float = 0

        for index in first.indices {
            dot += first[index] * second[index]
            normFirst += first[index] * first[index]
            normSecond += second[index] * second[index]
        }

        let denominator = sqrt(normFirst) * sqrt(normSecond)
        return denominator > 0.000001 ? dot / denominator : 0
    }

    private static func readSingleCell(
        in image: CGImage,
        customWords: [String],
        level: VNRequestTextRecognitionLevel = .fast
    ) throws -> [NumberCandidate] {
        return try autoreleasepool {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = level
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            request.customWords = customWords
            request.minimumTextHeight = 0.08

            let handler = VNImageRequestHandler(
                cgImage: image,
                orientation: .up,
                options: [:]
            )

            try handler.perform([request])

            var candidates: [NumberCandidate] = []

            for observation in request.results ?? [] {
                for candidate in observation.topCandidates(5) {
                    guard let number = parseNumber(candidate.string) else {
                        continue
                    }

                    candidates.append(
                        NumberCandidate(
                            number: number,
                            confidence: candidate.confidence
                        )
                    )
                }
            }

            return candidates
        }
    }

    /// Resolves per-cell ranked candidates into unique `1...K` checkpoint assignments,
    /// promoting runner-up candidates when two cells collide on the same digit.
    private static func reconcileCheckpoints(
        from cellCandidates: [GridPoint: [NumberCandidate]],
        maxNumber: Int
    ) -> (checkpoints: [Int: GridPoint], hadConflict: Bool) {

        var assignedCellForNumber: [Int: (cell: GridPoint, confidence: Float)] = [:]
        var assignedNumberForCell: [GridPoint: Int] = [:]
        var hadConflict = false

        let orderedCells = cellCandidates.keys.sorted { lhs, rhs in
            let lScore = cellCandidates[lhs]?.first?.confidence ?? 0
            let rScore = cellCandidates[rhs]?.first?.confidence ?? 0
            return lScore > rScore
        }

        // Pass 1: Lock in primary candidates, resolving collisions via confidence & runner-ups.
        for cell in orderedCells {
            guard let candidates = cellCandidates[cell], !candidates.isEmpty else {
                continue
            }

            for (rank, candidate) in candidates.enumerated() {
                guard (1...maxNumber).contains(candidate.number) else { continue }
                if rank > 0 && candidate.confidence < 0.25 { continue }

                if let existing = assignedCellForNumber[candidate.number] {
                    hadConflict = true
                    if candidate.confidence > existing.confidence {
                        assignedNumberForCell.removeValue(forKey: existing.cell)
                        assignedCellForNumber[candidate.number] = (cell, candidate.confidence)
                        assignedNumberForCell[cell] = candidate.number
                        break
                    }
                } else {
                    assignedCellForNumber[candidate.number] = (cell, candidate.confidence)
                    assignedNumberForCell[cell] = candidate.number
                    break
                }
            }
        }

        // Pass 2: Any cell displaced in Pass 1 gets a chance to claim its best remaining candidate.
        for cell in orderedCells where assignedNumberForCell[cell] == nil {
            guard let candidates = cellCandidates[cell] else { continue }

            for candidate in candidates {
                guard (1...maxNumber).contains(candidate.number),
                      candidate.confidence >= 0.22,
                      assignedCellForNumber[candidate.number] == nil else {
                    continue
                }

                assignedCellForNumber[candidate.number] = (cell, candidate.confidence)
                assignedNumberForCell[cell] = candidate.number
                break
            }
        }

        return (assignedCellForNumber.mapValues(\.cell), hadConflict)
    }


    /// Two handwritten geometric variants per digit, copied from the Android
    /// offline recognizer so both clients classify the same checkpoint shapes.
    private static let digitTemplateRows: [[[String]]] = [
        [
            [
                "...######...", "..########..", ".###....###.", "###......###",
                "##........##", "##........##", "##........##", "##........##",
                "##........##", "##........##", "##........##", "##........##",
                "###......###", ".###....###.", "..########..", "...######..."
            ],
            [
                "....####....", "..########..", ".##......##.", "##........##",
                "##........##", "##........##", "##........##", "##........##",
                "##........##", "##........##", "##........##", "##........##",
                "##........##", ".##......##.", "..########..", "....####...."
            ]
        ],
        [
            [
                ".....#####..", "...#######..", "..########..", ".####..###..",
                ".......###..", ".......###..", ".......###..", ".......###..",
                ".......###..", ".......###..", ".......###..", ".......###..",
                ".......###..", "...########.", "...########.", "............"
            ],
            [
                "....#####...", "..#######...", "#########...", ".....####...",
                ".....####...", ".....####...", ".....####...", ".....####...",
                ".....####...", ".....####...", ".....####...", ".....####...",
                ".....####...", ".....####...", ".....####...", ".....####..."
            ]
        ],
        [
            [
                "..#######...", ".#########..", "###.....###.", "##.......##.",
                ".........##.", "........###.", ".......###..", "......###...",
                ".....###....", "....###.....", "...###......", "..###.......",
                ".###........", "###########.", "###########.", "............"
            ],
            [
                "...######...", ".#########..", "##.......##.", ".........##.",
                ".........##.", "........##..", ".......###..", ".....####...",
                "....###.....", "...###......", "..###.......", ".###........",
                "##..........", "###########.", "###########.", "............"
            ]
        ],
        [
            [
                "..#######...", ".#########..", "##......###.", ".........##.",
                "........###.", ".....#####..", ".....######.", "........###.",
                ".........##.", ".........##.", ".........##.", "##.......##.",
                "###.....###.", ".#########..", "..#######...", "............"
            ],
            [
                ".#########..", ".#########..", ".......###..", "......###...",
                ".....###....", "....#####...", ".....#####..", "........###.",
                ".........##.", ".........##.", ".........##.", "##.......##.",
                "###.....###.", ".#########..", "..#######...", "............"
            ]
        ],
        [
            [
                "......####..", ".....#####..", "....######..", "...###.###..",
                "..###..###..", ".###...###..", "###....###..", "##.....###..",
                "###########.", "###########.", ".......###..", ".......###..",
                ".......###..", ".......###..", ".......###..", "............"
            ],
            [
                ".......###..", "......####..", ".....#####..", "....######..",
                "...###.###..", "..###..###..", ".###...###..", "###....###..",
                "###########.", "###########.", ".......###..", ".......###..",
                ".......###..", ".......###..", ".......###..", "............"
            ]
        ],
        [
            [
                ".#########..", ".#########..", ".##.........", ".##.........",
                ".##.........", ".#######....", ".#########..", "........###.",
                ".........##.", ".........##.", ".........##.", "##.......##.",
                "###.....###.", ".#########..", "..#######...", "............"
            ],
            [
                ".########...", ".########...", ".##.........", ".##.........",
                ".######.....", ".########...", ".......###..", "........##..",
                "........##..", "........##..", "........##..", "##......##..",
                "###....###..", ".########...", "..######....", "............"
            ]
        ],
        [
            [
                "...######...", "..########..", ".###....###.", "###.........",
                "##..........", "##..#####...", "##########..", "###.....###.",
                "##.......##.", "##.......##.", "##.......##.", "##.......##.",
                "###.....###.", ".#########..", "..#######...", "............"
            ],
            [
                "....#####...", "..#######...", ".###........", "##..........",
                "##.######...", "#########...", "###....###..", "##......##..",
                "##......##..", "##......##..", "##......##..", "###....###..",
                ".########...", "..######....", "............", "............"
            ]
        ],
        [
            [
                "###########.", "###########.", "........###.", ".......###..",
                "......###...", ".....###....", ".....##.....", "....###.....",
                "...###......", "...###......", "..###.......", "..##........",
                ".###........", ".###........", ".##.........", "............"
            ],
            [
                "###########.", "###########.", "........##..", ".......###..",
                ".......##...", "......###...", "......##....", ".....###....",
                ".....##.....", "....###.....", "....##......", "...###......",
                "...##.......", "...##.......", "...##.......", "............"
            ]
        ],
        [
            [
                "..#######...", ".#########..", "##.......##.", "##.......##.",
                "##.......##.", ".###...###..", "..#######...", "..#######...",
                ".###...###..", "##.......##.", "##.......##.", "##.......##.",
                "##.......##.", ".#########..", "..#######...", "............"
            ],
            [
                "...#####....", ".#########..", "##.......##.", "##.......##.",
                ".##.....##..", "..#######...", "..#######...", ".##.....##..",
                "##.......##.", "##.......##.", "##.......##.", "##.......##.",
                ".#########..", "...######...", "............", "............"
            ]
        ],
        [
            [
                "..#######...", ".#########..", "###.....###.", "##.......##.",
                "##.......##.", "##.......##.", "###.....###.", ".##########.",
                "..#####..##.", ".........##.", "........###.", "##......###.",
                "###....###..", ".########...", "..######....", "............"
            ],
            [
                "..######....", ".########...", "###....###..", "##......##..",
                "##......##..", "##......##..", "###....###..", ".#########..",
                "..######.##.", "........##..", ".......###..", "......###...",
                ".######.....", "..####......", "............", "............"
            ]
        ]
    ]

    private static let digitTemplates: [[[Float]]] = digitTemplateRows.map { variants in
        variants.map { rows in
            var values = [Float](repeating: 0, count: 12 * 16)
            for y in 0..<min(16, rows.count) {
                let characters = Array(rows[y])
                for x in 0..<min(12, characters.count) {
                    values[y * 12 + x] = characters[x] == "#" ? 1 : 0
                }
            }
            return values
        }
    }

    private static func parseNumber(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 3 else { return nil }

        if trimmed.contains(where: \.isWhitespace) {
            return nil
        }

        var normalized = ""
        for ch in trimmed {
            switch ch {
            case "0"..."9":
                normalized.append(ch)
            case "O", "o", "D", "Q":
                normalized.append("0")
            case "I", "l", "|", "!", "i", "/", "\\":
                normalized.append("1")
            case "Z", "z":
                normalized.append("2")
            case "A":
                normalized.append("4")
            case "S", "s":
                normalized.append("5")
            case "G", "b":
                normalized.append("6")
            case "T":
                normalized.append("7")
            case "B":
                normalized.append("8")
            case "g", "q":
                normalized.append("9")
            default:
                return nil
            }
        }

        guard !normalized.isEmpty,
              normalized.count <= 2,
              let value = Int(normalized),
              value >= 1 else {
            return nil
        }

        return value
    }

    // MARK: - Pixel analysis

    private static func cellsWithContrast(
        gray: [UInt8],
        side: Int,
        boardSize: Int
    ) -> [GridPoint] {

        let cell = Double(side) / Double(boardSize)
        var result: [GridPoint] = []

        for row in 0..<boardSize {
            for column in 0..<boardSize {
                let x0 = Int((Double(column) + 0.22) * cell)
                let x1 = Int((Double(column) + 0.78) * cell)
                let y0 = Int((Double(row) + 0.22) * cell)
                let y1 = Int((Double(row) + 0.78) * cell)

                var sum = 0.0
                var sumOfSquares = 0.0
                var count = 0.0

                for y in y0..<y1 {
                    for x in x0..<x1 {
                        let value = Double(gray[y * side + x])
                        sum += value
                        sumOfSquares += value * value
                        count += 1
                    }
                }

                guard count > 0 else { continue }

                let mean = sum / count
                let deviation = max(0, sumOfSquares / count - mean * mean).squareRoot()

                if deviation > 20 {
                    result.append(GridPoint(row: row, column: column))
                }
            }
        }

        return result
    }

    /// Detects walls by comparing 75th-percentile full-edge darkness across a
    /// `±0.045·cell` strip against `min(bg1, bg2)` sampled from clean cell corners.
    /// Prevents dark-mode grid lines, highlighted start tiles, and circular center
    /// badges from triggering false walls.
    private static func detectWalls(
        gray: [UInt8],
        side: Int,
        boardSize: Int
    ) -> Set<ZipWall> {

        let cell = Double(side) / Double(boardSize)
        var scratch: [Double] = []
        scratch.reserveCapacity(side)

        func percentile(_ values: inout [Double], _ q: Double) -> Double {
            guard !values.isEmpty else { return 0.9 }
            values.sort()
            let idx = min(values.count - 1, max(0, Int((Double(values.count - 1) * q).rounded())))
            return values[idx]
        }

        func patchMedian(x0: Double, y0: Double, x1: Double, y1: Double) -> Double? {
            let xa = min(max(0, Int(x0.rounded())), side - 1)
            let xb = min(side, max(xa, Int(x1.rounded())))
            let ya = min(max(0, Int(y0.rounded())), side - 1)
            let yb = min(side, max(ya, Int(y1.rounded())))
            guard xb > xa, yb > ya else { return nil }

            scratch.removeAll(keepingCapacity: true)
            for y in ya..<yb {
                let rowOff = y * side
                for x in xa..<xb {
                    scratch.append(Double(gray[rowOff + x]) / 255.0)
                }
            }
            return percentile(&scratch, 0.50)
        }

        var samples: [(wall: ZipWall, excess: Double)] = []
        let wRad = max(2, Int((0.045 * cell).rounded()))

        for row in 0..<boardSize {
            for column in 0..<boardSize {
                let point = GridPoint(row: row, column: column)

                // Vertical edge between (row, column) and (row, column + 1)
                if column + 1 < boardSize {
                    let xCenter = Double(column + 1) * cell
                    let ya = min(max(0, Int(((Double(row) + 0.18) * cell).rounded())), side - 1)
                    let yb = min(side, max(ya + 1, Int(((Double(row) + 0.82) * cell).rounded())))

                    let yCornerBands = [
                        ((Double(row) + 0.06) * cell, (Double(row) + 0.15) * cell),
                        ((Double(row) + 0.85) * cell, (Double(row) + 0.94) * cell)
                    ]

                    var leftBGs: [Double] = []
                    var rightBGs: [Double] = []
                    for (cy0, cy1) in yCornerBands {
                        if let lVal = patchMedian(
                            x0: xCenter - 0.28 * cell,
                            y0: cy0,
                            x1: xCenter - 0.18 * cell,
                            y1: cy1
                        ) {
                            leftBGs.append(lVal)
                        }
                        if let rVal = patchMedian(
                            x0: xCenter + 0.18 * cell,
                            y0: cy0,
                            x1: xCenter + 0.28 * cell,
                            y1: cy1
                        ) {
                            rightBGs.append(rVal)
                        }
                    }

                    let leftBG = leftBGs.isEmpty ? 0.9 : leftBGs.reduce(0, +) / Double(leftBGs.count)
                    let rightBG = rightBGs.isEmpty ? 0.9 : rightBGs.reduce(0, +) / Double(rightBGs.count)
                    let minBG = min(leftBG, rightBG)

                    let searchX0 = max(1, Int((xCenter - 0.10 * cell).rounded()))
                    let searchX1 = min(side - 2, Int((xCenter + 0.10 * cell).rounded()))

                    var bestLineX = searchX0
                    var lowestP75 = Double.greatestFiniteMagnitude
                    for x in searchX0...searchX1 {
                        scratch.removeAll(keepingCapacity: true)
                        for y in ya..<yb {
                            scratch.append(Double(gray[y * side + x]) / 255.0)
                        }
                        let p75 = percentile(&scratch, 0.75)
                        if p75 < lowestP75 {
                            lowestP75 = p75
                            bestLineX = x
                        }
                    }

                    let wx0 = max(0, bestLineX - wRad)
                    let wx1 = min(side, bestLineX + wRad + 1)
                    var excessSum = 0.0
                    var stripCols = 0.0
                    for x in wx0..<wx1 {
                        scratch.removeAll(keepingCapacity: true)
                        for y in ya..<yb {
                            scratch.append(Double(gray[y * side + x]) / 255.0)
                        }
                        let colP75 = percentile(&scratch, 0.75)
                        excessSum += max(0.0, minBG - colP75)
                        stripCols += 1
                    }

                    samples.append((
                        ZipWall(point, GridPoint(row: row, column: column + 1)),
                        stripCols > 0 ? excessSum / stripCols : 0
                    ))
                }

                // Horizontal edge between (row, column) and (row + 1, column)
                if row + 1 < boardSize {
                    let yCenter = Double(row + 1) * cell
                    let xa = min(max(0, Int(((Double(column) + 0.18) * cell).rounded())), side - 1)
                    let xb = min(side, max(xa + 1, Int(((Double(column) + 0.82) * cell).rounded())))

                    let xCornerBands = [
                        ((Double(column) + 0.06) * cell, (Double(column) + 0.15) * cell),
                        ((Double(column) + 0.85) * cell, (Double(column) + 0.94) * cell)
                    ]

                    var aboveBGs: [Double] = []
                    var belowBGs: [Double] = []
                    for (cx0, cx1) in xCornerBands {
                        if let aVal = patchMedian(
                            x0: cx0,
                            y0: yCenter - 0.28 * cell,
                            x1: cx1,
                            y1: yCenter - 0.18 * cell
                        ) {
                            aboveBGs.append(aVal)
                        }
                        if let bVal = patchMedian(
                            x0: cx0,
                            y0: yCenter + 0.18 * cell,
                            x1: cx1,
                            y1: yCenter + 0.28 * cell
                        ) {
                            belowBGs.append(bVal)
                        }
                    }

                    let aboveBG = aboveBGs.isEmpty ? 0.9 : aboveBGs.reduce(0, +) / Double(aboveBGs.count)
                    let belowBG = belowBGs.isEmpty ? 0.9 : belowBGs.reduce(0, +) / Double(belowBGs.count)
                    let minBG = min(aboveBG, belowBG)

                    let searchY0 = max(1, Int((yCenter - 0.10 * cell).rounded()))
                    let searchY1 = min(side - 2, Int((yCenter + 0.10 * cell).rounded()))

                    var bestLineY = searchY0
                    var lowestP75 = Double.greatestFiniteMagnitude
                    for y in searchY0...searchY1 {
                        scratch.removeAll(keepingCapacity: true)
                        let rowOff = y * side
                        for x in xa..<xb {
                            scratch.append(Double(gray[rowOff + x]) / 255.0)
                        }
                        let p75 = percentile(&scratch, 0.75)
                        if p75 < lowestP75 {
                            lowestP75 = p75
                            bestLineY = y
                        }
                    }

                    let wy0 = max(0, bestLineY - wRad)
                    let wy1 = min(side, bestLineY + wRad + 1)
                    var excessSum = 0.0
                    var stripRows = 0.0
                    for y in wy0..<wy1 {
                        scratch.removeAll(keepingCapacity: true)
                        let rowOff = y * side
                        for x in xa..<xb {
                            scratch.append(Double(gray[rowOff + x]) / 255.0)
                        }
                        let rowP75 = percentile(&scratch, 0.75)
                        excessSum += max(0.0, minBG - rowP75)
                        stripRows += 1
                    }

                    samples.append((
                        ZipWall(point, GridPoint(row: row + 1, column: column)),
                        stripRows > 0 ? excessSum / stripRows : 0
                    ))
                }
            }
        }

        guard !samples.isEmpty else { return [] }

        let sorted = samples.map(\.excess).sorted()
        let baseline = sorted[sorted.count / 4]
        let threshold = max(0.24, baseline + 0.16)

        return Set(samples.filter { $0.excess > threshold }.map(\.wall))
    }
}
