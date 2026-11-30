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
    /// Views that hosted the shared layer before this one, newest last.
    /// Flutter can remove a platform view from the window without disposing
    /// it, and an older view may already be back in the window by then, so
    /// the layer is handed back directly instead of waiting for a layout pass.
    private var previousHosts: [WeakPreviewView] = []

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
        guard let previewLayer = previewLayer else { return }
        // The view that entered the window last is the one on screen, so it
        // takes the layer even from a view that still hosts it.
        if window == nil {
            releasePreviewLayer()
        } else {
            host(previewLayer)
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
                previousHosts = hostHistory(takingFrom: currentHost)
            }
            layer.addSublayer(previewLayer)
        }
        previewLayer.frame = bounds
        CATransaction.commit()
    }

    // Views can take the layer from each other many times, so keep each live
    // host once, at its newest position, and never this view itself.
    private func hostHistory(takingFrom currentHost: PreviewView) -> [WeakPreviewView] {
        var seen = Set<ObjectIdentifier>([ObjectIdentifier(self)])
        let newestFirst = (currentHost.previousHosts + [WeakPreviewView(view: currentHost)]).reversed()
        let uniqueNewestFirst = newestFirst.filter { entry in
            guard let view = entry.view else { return false }
            return seen.insert(ObjectIdentifier(view)).inserted
        }
        return uniqueNewestFirst.reversed()
    }

    private func releasePreviewLayer() {
        guard let previewLayer = previewLayer, previewLayer.superlayer === layer else { return }
        previewLayer.removeFromSuperlayer()
        let visibleHost = previousHosts.reversed().lazy
            .compactMap { $0.view }
            .first { $0.window != nil }
        visibleHost?.host(previewLayer)
    }
}

private struct WeakPreviewView {
    weak var view: PreviewView?
}
