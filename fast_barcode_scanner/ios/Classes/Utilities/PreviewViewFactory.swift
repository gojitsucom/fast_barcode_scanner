import Flutter

class PreviewViewFactory: NSObject, FlutterPlatformViewFactory {
    var camera: Camera?

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        PreviewView(frame: frame, previewLayer: camera?.previewLayer)
    }
}
