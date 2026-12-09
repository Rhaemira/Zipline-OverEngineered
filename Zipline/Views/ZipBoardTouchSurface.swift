//
//  ZipBoardTouchSurface.swift
//  Zipline
//
//  A transparent UIKit touch layer for the board. Unlike a SwiftUI
//  DragGesture, it can decline a touch when it lands (`shouldBegin`), which
//  lets the surrounding ScrollView scroll instead.
//

import Foundation
import SwiftUI
import UIKit

struct ZipBoardTouchSurface: UIViewRepresentable {

    var shouldBegin: (CGPoint) -> Bool
    var onBegan: (CGPoint) -> Void
    var onMoved: (CGPoint) -> Void
    var onEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear

        // A long press with no delay reports the touch immediately and then
        // follows the finger.
        let recognizer = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handle(_:))
        )
        recognizer.minimumPressDuration = 0
        recognizer.allowableMovement = .greatestFiniteMagnitude
        recognizer.delegate = context.coordinator

        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var parent: ZipBoardTouchSurface

        init(parent: ZipBoardTouchSurface) {
            self.parent = parent
        }

        @objc func handle(_ recognizer: UILongPressGestureRecognizer) {
            let location = recognizer.location(in: recognizer.view)

            switch recognizer.state {
            case .began:
                parent.onBegan(location)
            case .changed:
                parent.onMoved(location)
            case .ended, .cancelled, .failed:
                parent.onEnded()
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(
            _ gestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            parent.shouldBegin(
                gestureRecognizer.location(in: gestureRecognizer.view)
            )
        }
    }
}
