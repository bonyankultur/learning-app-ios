// Reads the invented words of the proof screens in pictures and films, see TelemetryProofScreens.swift.
//   swift read-pictures/main.swift <folder> <replay|screens>
// "replay": each SEEN word must be there, and no SHUT word, no bright red and no fruit without its first word.
// "screens" is for the uncovered pictures of the same screens: each SEEN and each SHUT word must be there, and the red.
// This proves that the reader can find them. The frames of a film are kept as pictures, so that a person can look too.
import AppKit
import AVFoundation
import Vision

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let isReplay = CommandLine.arguments[2] == "replay"

// Beside each field stands a SEEN word.
let fields = ["KIWI", "LEMON", "MANGO", "GRAPE", "BEAN", "PEACH", "MELON", "CHERRY", "OLIVE", "POTATO", "PAPAYA", "BANANA",
              "COCONUT", "APRICOT", "LYCHEE", "QUINCE", "WALNUT", "RAISIN", "TOMATO", "CARROT"]
// The cover may take the whole list or alert with it. Then the SEEN word is away too, and a person must look at the picture.
let maybeWhole = ["PLUM", "PEAR", "LIME", "NUTMEG"]
// These are in the same web page as WALNUT, or on screens of which no picture may be made.
let alone = ["ALMOND", "ONION", "PEPPER", "RADISH", "GARLIC"]
let mustBeSeen = Set(fields + ["TURNIP"])
let mustBeShut = Set(fields + maybeWhole.filter { $0 != "PEAR" } + alone)

var seen: [String: Int] = [:], shut: [String: Int] = [:], other: [String: Int] = [:]
var reds = 0, pictures = 0

/// How many letters are different. A small or moving text is often read with one wrong letter.
func distance(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    var row = Array(0...b.count)
    for i in 0..<a.count {
        var next = [i + 1]
        for j in 0..<b.count { next.append(min(next[j] + 1, row[j + 1] + 1, row[j] + (a[i] == b[j] ? 0 : 1))) }
        row = next
    }
    return row[b.count]
}

func fruit(_ word: String) -> String? {
    let near = mustBeSeen.union(mustBeShut).map { ($0, distance(word, $0)) }.min { ($0.1, $0.0) < ($1.1, $1.0) }
    return near.flatMap { $0.1 <= ($0.0.count > 5 ? 2 : 1) ? $0.0 : nil }
}

/// The SHUT and SEEN words of one picture. A word that is half covered counts as SHUT.
func sort(_ lines: [String]) -> (seen: Set<String>, shut: Set<String>, other: [String]) {
    var seen = Set<String>(), shut = Set<String>(), loose = Set<String>(), other: [String] = []
    for line in lines {
        let words = line.uppercased().replacingOccurrences(of: "0", with: "O").split { !$0.isLetter }.map(String.init)
        var first = ""
        for word in words {
            let isSeen = distance(word, "SEEN") <= 1, isShut = distance(word, "SHUT") <= 1
            if isSeen || isShut {
                if first == "SHUT" { shut.insert("?") }
                first = isShut ? "SHUT" : "SEEN"
            } else if let fruit = fruit(word) {
                if first == "SEEN" { seen.insert(fruit) } else if first == "SHUT" { shut.insert(fruit) } else { loose.insert(fruit) }
                first = ""
            } else if word.count > 2 {
                other.append(word)
            }
        }
        if first == "SHUT" { shut.insert("?") }
    }
    return (seen, shut.union(loose), other)
}

func look(_ image: CGImage, _ name: String) throws {
    pictures += 1
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image).perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    let found = sort(lines)
    found.seen.forEach { seen[$0, default: 0] += 1 }
    found.shut.forEach { shut[$0, default: 0] += 1 }
    found.other.forEach { other[$0, default: 0] += 1 }

    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let red = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0] > 180 && pixels[$0 + 1] < 90 && pixels[$0 + 2] < 90 }.count
    reds += red
    print("\(name) | seen \(found.seen.sorted()) | shut \(found.shut.sorted()) | other \(found.other.count) | red \(red)")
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

let missing = mustBeSeen.subtracting(seen.keys).sorted()
let open = shut.keys.sorted()
let unread = mustBeShut.subtracting(shut.keys).sorted()
print("\(pictures) pictures, \(reds) red points")
print("SEEN words that were not found: \(missing)")
print(isReplay ? "SHUT words that can be read: \(open)" : "SHUT words that were not found: \(unread)")
print("SEEN words of a whole cover that can be read: \(maybeWhole.filter { seen[$0] != nil })")
print("Other words: \(other.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" })")
let isRight = pictures > 0 && missing.isEmpty && (isReplay ? open.isEmpty && reds == 0 : unread.isEmpty && reds > 0)
exit(isRight ? 0 : 1)
