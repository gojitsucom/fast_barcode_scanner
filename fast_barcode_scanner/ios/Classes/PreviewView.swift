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

    func view() -> UIView {
        self
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hostUnlessTaken()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        hostUnlessTaken()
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
            layer.addSublayer(previewLayer)
        }
        previewLayer.frame = bounds
        CATransaction.commit()
    }
}
