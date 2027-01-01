import Cocoa
import FlutterMacOS
import PDFKit

public class PdfCombinerPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "pdf_combiner", binaryMessenger: registrar.messenger)
        let instance = PdfCombinerPlugin()
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? Dictionary<String, Any> else {
            result(PDFCombinerErrors.wrongArguments(["FlutterMethodCall.arguments"]).flutterError); return
        }

        switch call.method {
        case "mergeMultiplePDF":
            DispatchQueue.global().async { [weak self] in
                self?.mergeMultiplePDF(args: args) { operation in
                    DispatchQueue.main.sync {
                        switch operation {
                        case .success(let pathToFile):
                            result(pathToFile)
                        case .failure(let error):
                            result(error.flutterError)
                        }
                    }
                }
            }
        case "createPDFFromMultipleImage":
            DispatchQueue.global().async { [weak self] in
                self?.createPDFFromMultipleImage(args: args) { operation in
                    DispatchQueue.main.sync {
                        switch operation {
                        case .success(let pathToFile):
                            result(pathToFile)
                        case .failure(let error):
                            result(error.flutterError)
                        }
                    }
                }
            }
        case "createImagesFromPDF":
            DispatchQueue.global().async { [weak self] in
                self?.createImagesFromPDF(args: args) { operation in
                    DispatchQueue.main.sync {
                        switch operation {
                        case .success(let pathToFile):
                            result(pathToFile)
                        case .failure(let error):
                            result(error.flutterError)
                        }
                    }
                }
            }
        default:
            result(PDFCombinerErrors.notImplemented.flutterError)
        }
    }
}

//MARK: - Main functions
private extension PdfCombinerPlugin {
    // MARK: Merge multiple pdf.
    func mergeMultiplePDF(args: Dictionary<String, Any>, completionHandler: @escaping (Result<String, PDFCombinerErrors>) -> Void) {
        guard let paths = args["paths"] as? [String],
              let outputDirPath = args["outputDirPath"] as? String
        else {
            completionHandler(.failure(PDFCombinerErrors.wrongArguments(["paths", "outputDirPath"]))); return
        }

        let mergedPDF = PDFDocument()
        var pageIndex = 0
        var sourceDocuments: [PDFDocument] = []
        
        for path in paths {
            // A password protected document opens, but its pages cannot be copied.
            guard let pdfDocument = PDFDocument(url: URL(fileURLWithPath: path)), !pdfDocument.isLocked else {
                completionHandler(.failure(PDFCombinerErrors.cannotReadFile(path))); return
            }
            sourceDocuments.append(pdfDocument)

            for index in 0..<pdfDocument.pageCount {
                guard let page = pdfDocument.page(at: index) else { continue }
                    mergedPDF.insert(page, at: pageIndex)
                    pageIndex += 1
            }
        }

        guard mergedPDF.write(to: URL(fileURLWithPath: outputDirPath)) else {
            completionHandler(.failure(PDFCombinerErrors.cannotWriteFile(outputDirPath))); return
        }
        completionHandler(.success(outputDirPath))
    }

    //MARK: Create Pdf from images
    func createPDFFromMultipleImage(args: Dictionary<String, Any>, completionHandler: @escaping (Result<String, PDFCombinerErrors>) -> Void) {
        guard let paths = args["paths"] as? [String],
              let outputDirPath = args["outputDirPath"] as? String,
              let height = args["height"] as? Int,
              let width = args["width"] as? Int,
              let keepAspectRatio = args["keepAspectRatio"] as? Bool
        else {
            completionHandler(.failure(PDFCombinerErrors.wrongArguments(["paths", "outputDirPath", "height", "width", "keepAspectRatio"]))); return
        }

        let pdfDocument = PDFDocument()
        
        for (index, path) in paths.enumerated() {
            guard let image = NSImage(contentsOfFile: path) else {
                completionHandler(.failure(PDFCombinerErrors.cannotReadFile(path))); return
            }
            var resizedImage: NSImage
            if width > 0 && height > 0 {
                resizedImage = keepAspectRatio
                    ? image.resize(width: width)
                    : image.resize(width: width, height: height)
            } else if width > 0 {
                resizedImage = image.resize(width: width)
            } else if height > 0 {
                // A side set to 0 follows the aspect ratio of the image.
                let scaledWidth = CGFloat(height) * image.size.width / image.size.height
                resizedImage = image.resize(width: max(1, Int(scaledWidth)))
            } else {
                resizedImage = image
            }
            
            guard let page = createNewPage(with: resizedImage) else {
                completionHandler(.failure(PDFCombinerErrors.generatePDFFailed)); return
            }
            pdfDocument.insert(page, at: index)
        }
        
        let url = URL(fileURLWithPath: outputDirPath)
        guard pdfDocument.write(to: url) else {
            completionHandler(.failure(PDFCombinerErrors.generatePDFFailed)); return
        }
        completionHandler(.success(outputDirPath))
    }
    
    //MARK: Images from pdf.
    func createImagesFromPDF(args: Dictionary<String, Any>, completionHandler: @escaping (Result<[String], PDFCombinerErrors>) -> Void) {
        guard let path = args["path"] as? String,
              let outputDirPath = args["outputDirPath"] as? String,
              let width = args["width"] as? Int,
              let height = args["height"] as? Int,
              let quality = args["quality"] as? Int,
              let createOneImage = args["createOneImage"] as? Bool
        else {
            completionHandler(.failure(PDFCombinerErrors.wrongArguments(["path", "outputDirPath", "width", "height", "quality", "createOneImage"]))); return
        }
        
        guard let pdfDocument = PDFDocument(url: URL(fileURLWithPath: path)) else {
            completionHandler(.failure(PDFCombinerErrors.cannotReadFile(path))); return
        }
        
        let maxPages = args["maxPages"] as? Int ?? pdfDocument.pageCount
        let format = args["format"] as? String ?? "png"
        let isJpeg = format == "jpg"
        let compressionQuality = CGFloat(quality) / 100.0
        var pdfImagesPath: [String] = []
        var images: [NSImage] = []

        for pageNumber in 0..<min(pdfDocument.pageCount, maxPages) {
            let failure: PDFCombinerErrors? = autoreleasepool {
                guard let pdfPage = pdfDocument.page(at: pageNumber),
                      let image = render(pdfPage, width: width, height: height)
                else { return .cannotReadFile(path) }

                if createOneImage {
                    images.append(image)
                    return nil
                }
                let filePath = createFileName(path: outputDirPath, with: pageNumber, format: format)
                guard save(image, to: URL(fileURLWithPath: filePath), asJpeg: isJpeg, quality: compressionQuality)
                else { return .cannotWriteFile(outputDirPath) }
                pdfImagesPath.append(filePath)
                return nil
            }
            if let failure {
                completionHandler(.failure(failure)); return
            }
        }

        if createOneImage {
            guard let image = NSImage.mergeVertically(images: images) else {
                completionHandler(.failure(PDFCombinerErrors.generatePDFFailed)); return
            }
            let filePath = createFileName(path: outputDirPath, format: format)
            guard save(image, to: URL(fileURLWithPath: filePath), asJpeg: isJpeg, quality: compressionQuality)
            else {
                completionHandler(.failure(PDFCombinerErrors.cannotWriteFile(outputDirPath))); return
            }
            pdfImagesPath.append(filePath)
        }
        completionHandler(.success(pdfImagesPath))
    }
}

//MARK: - Auxiliary functions

extension FlutterError: Swift.Error {}

private extension PdfCombinerPlugin {
    enum PDFCombinerErrors: Error {
        case notImplemented
        case cannotReadFile(String)
        case cannotWriteFile(String)
        case wrongArguments([String])
        case generatePDFFailed
        
        var flutterError: FlutterError {
            let code: String
            var message: String? = nil
            switch self {
            case .notImplemented:
                code = "NotImplemented"
                message = "Not implemented operation."
            case .cannotReadFile(let file):
                code = "CannotreadFile"
                message = "Couldn't read file \(file)"
            case .cannotWriteFile(let file):
                code = "CannotWriteFile"
                message = "Couldn't save file \(file)"
            case .generatePDFFailed:
                code = "GeneratePDFFailed"
                message = "Couldn't create the final PDF"
            case let .wrongArguments(arguments):
                code = "WrongArguments"
                message = "Missing or wrong arguments: \(arguments.joined(separator: " - "))"
            }
            
            return FlutterError(code: code, message: message, details: Bundle.main.deviceInfo)
        }
    }
    
    /// Size in pixels of the image of a page. A side set to 0 follows the aspect
    /// ratio of the page, and both set to 0 mean one pixel per point.
    func pixelSize(of pageSize: CGSize, width: Int, height: Int) -> CGSize {
        if width > 0 && height > 0 {
            return CGSize(width: width, height: height)
        }
        let ratio = pageSize.height / pageSize.width
        if width > 0 {
            return CGSize(width: width, height: max(1, Int(CGFloat(width) * ratio)))
        }
        if height > 0 {
            return CGSize(width: max(1, Int(CGFloat(height) / ratio)), height: height)
        }
        return CGSize(width: max(1, Int(pageSize.width)), height: max(1, Int(pageSize.height)))
    }

    /// Size of the page as it is displayed, that is, with its rotation applied.
    func displaySize(of page: PDFPage) -> CGSize {
        let bounds = page.bounds(for: .mediaBox)
        return page.rotation % 180 == 0
            ? bounds.size
            : CGSize(width: bounds.height, height: bounds.width)
    }

    func render(_ page: PDFPage, width: Int, height: Int) -> NSImage? {
        let pageSize = displaySize(of: page)
        let size = pixelSize(of: pageSize, width: width, height: height)

        // A bitmap of an exact size: drawing on an NSImage depends on the scale of the screen.
        guard let context = CGContext(data: nil,
                                      width: Int(size.width),
                                      height: Int(size.height),
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            return nil
        }
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        context.scaleBy(x: size.width / pageSize.width, y: size.height / pageSize.height)
        page.draw(with: .mediaBox, to: context)

        guard let image = context.makeImage() else { return nil }
        return NSImage(cgImage: image, size: size)
    }

    func save(_ image: NSImage, to url: URL, asJpeg: Bool, quality: CGFloat) -> Bool {
        return (try? image.save(to: url, quality: quality, asJpeg: asJpeg)) != nil
    }

    /// Path of an image in the given folder. It is built as a string, as a URL
    /// would return accented characters decomposed, and the caller would not
    /// recognize its own folder in the result.
    func createFileName(path: String, with index: Int? = nil, format: String) -> String {
        let fileName = index.map { "image_\($0 + 1).\(format)" } ?? "image.\(format)"
        return (path as NSString).appendingPathComponent(fileName)
    }
    
    func createNewPage(with image: NSImage) -> PDFPage? {
        return PDFPage(image: image)
    }
}

extension Bundle {
    var deviceInfo: [String: String] {
        let systemVersion = ProcessInfo.processInfo.operatingSystemVersion
        let versionString = "\(systemVersion.majorVersion).\(systemVersion.minorVersion).\(systemVersion.patchVersion)"
        let bundle = Bundle.main
            
        return [
            "deviceModel": bundle.macModel,
            "systemName": "macOS",
            "systemVersion": versionString,
            "appVersion": bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "N/A",
            "buildVersion": bundle.infoDictionary?["CFBundleVersion"] as? String ?? "N/A"
        ]
    }
    
    var macModel: String {
        var size: Int = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        
        var model = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &model, &size, nil, 0)
        
        return String(cString: model)
    }
}
