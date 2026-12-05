import Flutter
import AVFoundation
import UIKit
import Vision

@available(iOS 11.0, *)
public class FastBarcodeScannerPlugin: NSObject, FlutterPlugin, FastBarcodeScannerHostApi {
    let factory: PreviewViewFactory
    var camera: Camera?
    var picker: ImagePicker?
    var flutterApi: FastBarcodeScannerFlutterApi?
    private static let defaultFrameRingCapacity = 16
    private let frameRing = FrameRing<CGImage>(capacity: defaultFrameRingCapacity)
    private let frameEncodeQueue = DispatchQueue(label: "fast_barcode_scanner.frame_encode", qos: .userInitiated)

    init(factory: PreviewViewFactory) {
        self.factory = factory
        super.init()
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = FastBarcodeScannerPlugin(factory: PreviewViewFactory())

        // Set up Pigeon APIs
        FastBarcodeScannerHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
        instance.flutterApi = FastBarcodeScannerFlutterApi(binaryMessenger: registrar.messenger())

        registrar.register(instance.factory, withId: "fast_barcode_scanner.preview")
    }

    // MARK: - FastBarcodeScannerHostApi Implementation

    func initialize(configuration: ScannerConfiguration, completion: @escaping (Result<PreviewConfiguration, Error>) -> Void) {
        do {
            let previewConfig = try initializeInternal(configuration: configuration)
            completion(.success(previewConfig))
        } catch {
            completion(.failure(error))
        }
    }

    func start(completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            try startInternal()
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    func stop(completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            try stopInternal()
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    func startDetector(completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            try startDetectorInternal()
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    func stopDetector(completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            try stopDetectorInternal()
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    func dispose(completion: @escaping (Result<Void, Error>) -> Void) {
        disposeInternal()
        completion(.success(()))
    }

    func toggleTorch(completion: @escaping (Result<Bool, Error>) -> Void) {
        do {
            let torchState = try toggleTorchInternal()
            completion(.success(torchState))
        } catch {
            completion(.failure(error))
        }
    }

    func changeConfiguration(configuration: UpdateConfiguration, completion: @escaping (Result<PreviewConfiguration, Error>) -> Void) {
        do {
            let previewConfig = try changeConfigurationInternal(configuration: configuration)
            completion(.success(previewConfig))
        } catch {
            completion(.failure(error))
        }
    }

    func scanImage(imageSource: ImageSourceData, completion: @escaping (Result<[BarcodeData?], Error>) -> Void) {
        scanImageInternal(imageSource: imageSource) { result in
            switch result {
            case .success(let barcodes):
                completion(.success(barcodes))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    func retrieveCachedImage(code: String, completion: @escaping (Result<String?, Error>) -> Void) {
        do {
            let imagePath = try retrieveCachedImageInternal(code: code)
            completion(.success(imagePath))
        } catch {
            completion(.failure(error))
        }
    }

    func encodeFrame(frameId: Int64, completion: @escaping (Result<String?, Error>) -> Void) {
        guard let frame = frameRing.get(frameId) else {
            completion(.success(nil))
            return
        }
        frameEncodeQueue.async {
            let result = Result<String?, Error> { try Self.writeJpeg(frame) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func writeJpeg(_ frame: CGImage) throws -> String {
        guard let jpeg = UIImage(cgImage: frame, scale: 1, orientation: .right).jpegData(compressionQuality: 0.85) else {
            throw ScannerError.unknown("Frame JPEG encoding failed")
        }
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("missort_frames")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(UUID().uuidString + ".jpeg")
        try jpeg.write(to: file)
        return file.path
    }

    func clearCachedImage(completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            try clearCachedImageInternal()
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    // MARK: - Internal Implementation Methods

    func initializeInternal(configuration: ScannerConfiguration) throws -> PreviewConfiguration {
        if let camera = camera {
            // Re-initialize without dispose: apply the new configuration and
            // make sure the session runs, instead of returning a stale config
            // for a stopped session (black preview). The API mode can't change
            // here because it is tied to the existing scanner.
            try camera.configureSession(configuration: configuration.toInternalScannerConfiguration())
            camera.start()
            return camera.previewConfiguration.toPigeonPreviewConfiguration()
        }

        let frameRingCapacity = configuration.frameRingCapacity.map(Int.init) ?? Self.defaultFrameRingCapacity
        guard frameRingCapacity >= 1 else {
            throw ScannerError.invalidArguments(configuration.frameRingCapacity)
        }
        frameRing.resize(capacity: frameRingCapacity)

        let cachesLegacyImage = configuration.legacyImageCache != false
        let legacyImageCacher: ((String, UIImage) -> Void)? = cachesLegacyImage ? onCacheImage : nil

        let scanner: BarcodeScanner
        if configuration.apiMode == .avFoundation {
            scanner = AVFoundationBarcodeScanner(barcodeObjectLayerConverter: { [weak self] barcodes in
                self?.camera?.previewLayer.transformedMetadataObject(for: barcodes) as? AVMetadataMachineReadableCodeObject
            }, onCacheImage: legacyImageCacher ?? { _, _ in }) { [weak self] barcodes in
                // Convert to Pigeon barcodes and send via FlutterApi
                guard let self = self, let flutterApi = self.flutterApi else { return }
                if let barcodesArray = barcodes as? [Any] {
                    var pigeonBarcodes: [BarcodeData?] = []
                    for barcode in barcodesArray {
                        pigeonBarcodes.append(convertToPigeonBarcodeData(barcode))
                    }
                    flutterApi.onBarcodesDetected(barcodes: pigeonBarcodes) { _ in }
                }
            }
        } else {
            scanner = VisionBarcodeScanner(cornerPointConverter: { [weak self] observation in

                func convert(point: CGPoint) -> CGPoint? {
                    self?.camera?.previewLayer.layerPointConverted(fromCaptureDevicePoint: point)
                }

                guard let topLeft = convert(point: CGPoint(x: observation.topLeft.x, y: 1 - observation.topLeft.y)),
                      let topRight = convert(point: CGPoint(x: observation.topRight.x, y: 1 - observation.topRight.y)),
                      let bottomRight = convert(point: CGPoint(x: observation.bottomRight.x, y: 1 - observation.bottomRight.y)),
                      let bottomLeft = convert(point: CGPoint(x: observation.bottomLeft.x, y: 1 - observation.bottomLeft.y)) else {
                    return []
                }
                return [topRight, topLeft, bottomLeft, bottomRight].pointList
            }, confidence: configuration.confidence ?? 0.6, onCacheImage: legacyImageCacher, frameRing: configuration.frameRing == true ? frameRing : nil, resultHandler: { [weak self] barcodes in
                // Convert to Pigeon barcodes and send via FlutterApi
                guard let self = self, let flutterApi = self.flutterApi else { return }
                if let barcodesArray = barcodes as? [Any] {
                    var pigeonBarcodes: [BarcodeData?] = []
                    for barcode in barcodesArray {
                        pigeonBarcodes.append(convertToPigeonBarcodeData(barcode))
                    }
                    flutterApi.onBarcodesDetected(barcodes: pigeonBarcodes) { _ in }
                }
            },
            errorHandler: { [weak self] error in
                guard let self = self, let flutterApi = self.flutterApi else { return }
                let errorMessage = error?.message ?? "Unknown scanner error"
                flutterApi.onError(
                    errorCode: "SCANNER_ERROR",
                    errorMessage: errorMessage,
                    errorDetails: nil
                ) { _ in }
            }
            )
        }

        // Convert Pigeon configuration to internal configuration
        let internalConfig = configuration.toInternalScannerConfiguration()
        let camera = try Camera(configuration: internalConfig, scanner: scanner)

        // Surface session lifecycle failures (interruptions, failed starts)
        // to Dart, so the UI can react instead of showing a black preview.
        camera.onSessionError = { [weak self] code, message, details in
            DispatchQueue.main.async {
                self?.flutterApi?.onError(
                    errorCode: code,
                    errorMessage: message,
                    errorDetails: details
                ) { _ in }
            }
        }

        factory.camera = camera

        camera.start()
        self.camera = camera

        return camera.previewConfiguration.toPigeonPreviewConfiguration()
    }

    func startInternal() throws {
        guard let camera = camera else {
            throw ScannerError.notInitialized
        }
        camera.start()
    }

    func stopInternal() throws {
        guard let camera = camera else {
            return
        }
        camera.stop()
    }

    func disposeInternal() {
        camera?.dispose()
        camera = nil
        factory.camera = nil
        frameRing.clear()
    }

    func startDetectorInternal() throws {
        guard let camera = camera else {
            throw ScannerError.notInitialized
        }
        camera.startDetector()
    }

    func stopDetectorInternal() throws {
        guard let camera = camera else {
            throw ScannerError.notInitialized
        }
        camera.stopDetector()
    }

    func toggleTorchInternal() throws -> Bool {
        guard let camera = camera else {
            throw ScannerError.notInitialized
        }
        return try camera.toggleTorch()
    }

    func changeConfigurationInternal(configuration: UpdateConfiguration) throws -> PreviewConfiguration {
        guard let camera = camera else {
            throw ScannerError.notInitialized
        }

        // Convert Pigeon UpdateConfiguration to internal configuration
        let config = camera.configuration.copy(with: configuration)

        try camera.configureSession(configuration: config)

        return camera.previewConfiguration.toPigeonPreviewConfiguration()
    }

    func retrieveCachedImageInternal(code: String) throws -> String? {
        if let imagePath = ImageHelper.shared.retrieveImagePath(code: code) {
            return imagePath
        }
        return nil
    }

    func clearCachedImageInternal() throws {
        ImageHelper.shared.clearCache()
    }

    func scanImageInternal(imageSource: ImageSourceData, completion: @escaping (Result<[BarcodeData?], Error>) -> Void) {
        let visionResultHandler: (Any?) -> Void = { result in
            if let barcodes = result as? [Any] {
                var pigeonBarcodes: [BarcodeData?] = []
                for barcode in barcodes {
                    pigeonBarcodes.append(convertToPigeonBarcodeData(barcode))
                }
                completion(.success(pigeonBarcodes))
            } else {
                completion(.success([]))
            }
        }

        let visionErrorHandler: (FlutterError?) -> Void = { (error: FlutterError?) in
            if let flutterError = error {
                let scannerError = ScannerError.unknown(flutterError.message ?? "Unknown error")
                completion(.failure(scannerError))
            } else {
                completion(.failure(ScannerError.unknown("Unknown error")))
            }
        }

        if let imageBytes = imageSource.imageBytes {
            guard let image = UIImage(data: imageBytes.data),
                  let cgImage = image.cgImage else {
                completion(.failure(ScannerError.loadingDataFailed))
                return
            }

            let scanner = VisionBarcodeScanner(cornerPointConverter: { (_: VNBarcodeObservation) -> [[Int]]? in return [] }, confidence: 0.6, onCacheImage: onCacheImage, resultHandler: visionResultHandler, errorHandler: visionErrorHandler)
            scanner.process(cgImage)
        } else if imageSource.useImagePicker {
            guard let root = UIApplication.shared.delegate?.window??.rootViewController else {
                completion(.success([]))
                return
            }

            let imagePickerResultHandler: ImagePicker.ResultHandler = { [weak self] image in
                guard let uiImage = image,
                      let cgImage = uiImage.cgImage else {
                    completion(.success([]))
                    return
                }

                self?.picker = nil
                let scanner = VisionBarcodeScanner(cornerPointConverter: { (_: VNBarcodeObservation) -> [[Int]]? in return [] }, confidence: 0.6, onCacheImage: self!.onCacheImage, resultHandler: visionResultHandler, errorHandler: visionErrorHandler)
                scanner.process(cgImage)
            }

            if #available(iOS 14, *) {
                picker = PHImagePicker(resultHandler: imagePickerResultHandler)
            } else {
                picker = UIImagePicker(resultHandler: imagePickerResultHandler)
            }

            picker!.show(over: root)
        } else {
            completion(.success([]))
        }
    }

    func onCacheImage(code: String, scanImage: UIImage) {
        ImageHelper.shared.storeImageToCache(image: scanImage, code: code)
    }
}

class ImageHelper {
    /// Written on the capture queue, read on the platform thread: every
    /// access goes through [lock].
    private var savedCodes: [String: String] = [:]
    private let lock = NSLock()

    static let shared = ImageHelper()

    private init() {}

    // Store image to the path with barcode as filename
    private func storeImage(imageBytes: Data, key: String) {

        let fileManager = FileManager.default
        if let documentDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            do {
                let barcodeDirectory = documentDirectory.appendingPathComponent("barcode_images")

                if fileManager.fileExists(atPath: barcodeDirectory.path) {
                    print("Directory does not exist: \(barcodeDirectory.path)")
                }

                try fileManager.createDirectory(at: barcodeDirectory, withIntermediateDirectories: true, attributes: nil)

                // The code is the cache key, not the file name: a code may
                // hold "/", "|" or a control character, or be too long for a
                // name, so the file gets a fresh name of its own.
                let imageFile = barcodeDirectory.appendingPathComponent(UUID().uuidString + ".jpeg")
                try imageBytes.write(to: imageFile)

                // A path, not absoluteString: the URL form percent-encodes
                // the name, and Dart then looks for a file that is not there.
                lock.lock()
                savedCodes[key] = imageFile.path
                lock.unlock()
            } catch {
                print("Error storing image: \(error)")
            }
        }
    }

    private func isImageSaved(code: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return savedCodes.keys.contains(code)
    }

    // Retrieve image from cache by barcode
    func retrieveImagePath(code: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return savedCodes[code]
    }

    func clearCache() {
        lock.lock()
        savedCodes.removeAll()
        lock.unlock()

        let fileManager = FileManager.default
        if let documentDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            do {
                let barcodeDirectory = documentDirectory.appendingPathComponent("barcode_images")
                guard fileManager.fileExists(atPath: barcodeDirectory.path) else {
                    print("Directory does not exist: \(barcodeDirectory.path)")
                    return
                }

                try fileManager.removeItem(at: barcodeDirectory)
            } catch {
                print("Error clearing cache: \(error)")
            }
        }
    }

    func storeImageToCache(image: UIImage, code: String) {
        if isImageSaved(code: code) {
            return
        }

        // Convert UIImage to JPEG Data
        guard let jpegBytes = image.jpegData(compressionQuality: 1.0) else {
            print("Error converting image to JPEG")
            return
        }

        storeImage(imageBytes: jpegBytes, key: code)
    }
}
