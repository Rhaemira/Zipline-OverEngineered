//
//  ZipQuad.swift
//  Zipline
//
//  A four-cornered region of a photo (the board), in normalized image
//  coordinates with the origin at the top-left.
//

import CoreGraphics
import Foundation

nonisolated struct ZipQuad: Sendable, Equatable {

    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    /// A square in the middle of the image.
    static func centeredSquare(
        imageSize: CGSize,
        inset: CGFloat = 0.08
    ) -> ZipQuad {

        let side = min(imageSize.width, imageSize.height) * (1 - inset * 2)
        let halfWidth = side / (2 * max(imageSize.width, 1))
        let halfHeight = side / (2 * max(imageSize.height, 1))

        return ZipQuad(
            topLeft: CGPoint(x: 0.5 - halfWidth, y: 0.5 - halfHeight),
            topRight: CGPoint(x: 0.5 + halfWidth, y: 0.5 - halfHeight),
            bottomRight: CGPoint(x: 0.5 + halfWidth, y: 0.5 + halfHeight),
            bottomLeft: CGPoint(x: 0.5 - halfWidth, y: 0.5 + halfHeight)
        )
    }

    /// Maps a point of the unit square (`u` to the right, `v` downward) onto
    /// the quad, with perspective. Used to draw a grid that follows the
    /// board even when the photo was taken at an angle.
    func point(u: CGFloat, v: CGFloat) -> CGPoint {
        let x0 = topLeft.x, y0 = topLeft.y
        let x1 = topRight.x, y1 = topRight.y
        let x2 = bottomRight.x, y2 = bottomRight.y
        let x3 = bottomLeft.x, y3 = bottomLeft.y

        let sumX = x0 - x1 + x2 - x3
        let sumY = y0 - y1 + y2 - y3

        var g: CGFloat = 0
        var h: CGFloat = 0

        if abs(sumX) > 1e-9 || abs(sumY) > 1e-9 {
            let dx1 = x1 - x2
            let dx2 = x3 - x2
            let dy1 = y1 - y2
            let dy2 = y3 - y2
            let denominator = dx1 * dy2 - dx2 * dy1

            if abs(denominator) > 1e-12 {
                g = (sumX * dy2 - dx2 * sumY) / denominator
                h = (dx1 * sumY - sumX * dy1) / denominator
            }
        }

        let a = x1 - x0 + g * x1
        let b = x3 - x0 + h * x3
        let d = y1 - y0 + g * y1
        let e = y3 - y0 + h * y3

        let w = g * u + h * v + 1

        guard abs(w) > 1e-9 else {
            return topLeft
        }

        return CGPoint(
            x: (a * u + b * v + x0) / w,
            y: (d * u + e * v + y0) / w
        )
    }
}
