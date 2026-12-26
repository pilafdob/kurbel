// Create a disposable, high-contrast detection target without third-party packages.
import CoreImage
import Foundation

let generator = CIFilter(name: "CIQRCodeGenerator")!
generator.setValue(Data("kurbel-qr-check".utf8), forKey: "inputMessage")
let qr = generator.outputImage!
let background = CIImage(color: .white).cropped(to: qr.extent.insetBy(dx: -4, dy: -4))
let image = qr.composited(over: background).transformed(by: CGAffineTransform(scaleX: 12, y: 12))
try CIContext().writePNGRepresentation(of: image, to: URL(fileURLWithPath: CommandLine.arguments[1]),
                                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
