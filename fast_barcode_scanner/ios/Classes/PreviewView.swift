//
//  PreviewView.swift
//  fast_barcode_scanner
//
//  Created by Joshua Hoogstraat on 09.07.21.
//

import AVFoundation
import Flutter

class PreviewView: UIView, FlutterPlatformView {
    private let previewLayer: AVCaptureVideoPreviewLayer?
    /// The view this one took the shared layer from. Flutter can remove a
    /// platform view from the window without disposing it, and the older view
    /// may already be back in the window by then, so the layer is handed back
    /// directly instead of waiting for a layout pass.
    private weak var previousHost: PreviewView?

    init(frame: CGRect, previewLayer: AVCaptureVideoPreviewLayer?) {
        self.previewLayer = previewLayer
        super.init(frame: frame)
        if let previewLayer = previewLayer {
            host(previewLayer)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        releasePreviewLayer()
    }

    func view() -> UIView {
        self
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hostUnlessTaken()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            releasePreviewLayer()
        } else {
            hostUnlessTaken()
        }
    }

    // A newer preview view takes the shared layer over. Take it back only once
    // that view lets it go, and never resize a layer another view hosts.
    private func hostUnlessTaken() {
        guard let previewLayer = previewLayer,
              previewLayer.superlayer == nil || previewLayer.superlayer === layer else { return }
        host(previewLayer)
    }

    private func host(_ previewLayer: AVCaptureVideoPreviewLayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if previewLayer.superlayer !== layer {
            if let currentHost = previewLayer.superlayer?.delegate as? PreviewView {
                previousHost = currentHost
            }
            layer.addSublayer(previewLayer)
        }
        previewLayer.frame = bounds
        CATransaction.commit()
    }

    private func releasePreviewLayer() {
        guard let previewLayer = previewLayer, previewLayer.superlayer === layer else { return }
        previewLayer.removeFromSuperlayer()
        if let previousHost = previousHost, previousHost.window != nil {
            previousHost.host(previewLayer)
        }
    }
}
