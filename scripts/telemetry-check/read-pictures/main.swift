// Looks for readable words and for the bright red of the proof screens in pictures and films.
//   swift read-pictures/main.swift <folder> <none|some>
// "none" is for the replay: one word or one red area is a fault. "some" is for normal pictures of the same screens, and
// proves that this program can find both. The frames of a film are kept as pictures, so that a person can look too.
import AppKit
import AVFoundation
import Vision

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let shouldFind = CommandLine.arguments[2] == "some"
var words = 0, reds = 0, pictures = 0

func look(_ image: CGImage, _ name: String) throws {
    pictures += 1
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image).perform([request])
    let found = (request.results ?? []).compactMap { $0.topCandidates(1).first }.filter { $0.confidence > 0.3 && $0.string.count > 1 }.map(\.string)
    words += found.count

    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let red = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0] > 180 && pixels[$0 + 1] < 90 && pixels[$0 + 2] < 90 }.count
    reds += red
    print("\(name) | words \(found) | red \(red)")
}

for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) {
    if file.pathExtension == "png", let image = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        try look(image, file.lastPathComponent)
    } else if file.pathExtension == "mp4" {
        let film = AVURLAsset(url: file)
        let frames = AVAssetImageGenerator(asset: film)
        frames.requestedTimeToleranceBefore = .zero
        frames.requestedTimeToleranceAfter = .zero
        for second in stride(from: 0, to: film.duration.seconds, by: 1) {
            guard let image = try? frames.copyCGImage(at: CMTime(seconds: second + 0.1, preferredTimescale: 600), actualTime: nil) else { continue }
            let name = "\(file.deletingPathExtension().lastPathComponent)-\(String(format: "%03d", Int(second)))"
            try look(image, name)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: folder.appendingPathComponent("frames/\(name).png"))
        }
    }
}
print("\(pictures) pictures, \(words) texts, \(reds) red points")
exit(pictures > 0 && (shouldFind ? words > 0 && reds > 0 : words == 0 && reds == 0) ? 0 : 1)
