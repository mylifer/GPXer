// Ekran kaydını tek resimde yan yana dizer.
// Kullanım: swift kareler.swift kayit.mov cikti.jpg aralık en sütun an1 [an2…] (her andan sonraki 3 sn)
import AVFoundation
import AppKit

let a = CommandLine.arguments, asset = AVURLAsset(url: URL(fileURLWithPath: a[1]))
func number(_ i: Int, _ d: Double) -> Double { a.count > i ? Double(a[i]) ?? d : d }
let step = number(3, 0.2), wide = number(4, 100), columns = Int(number(5, 24)), marks = a.dropFirst(6).compactMap(Double.init)
let total = try await asset.load(.duration).seconds
let g = AVAssetImageGenerator(asset: asset)
g.requestedTimeToleranceBefore = .zero
g.requestedTimeToleranceAfter = .zero
g.maximumSize = CGSize(width: wide * 2, height: wide * 5)
var frames: [CGImage] = []
for m in marks { for t in stride(from: max(0, m), to: min(total, m + 3), by: step) { if let i = try? await g.image(at: CMTime(seconds: t, preferredTimescale: 600)).image { frames.append(i) } } }
guard let f = frames.first else { fatalError("kare yok: \(total) sn") }
let high = wide * Double(f.height) / Double(f.width), rows = (frames.count + columns - 1) / columns
let c = CGContext(data: nil, width: Int(wide) * columns, height: Int(high) * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
for (k, i) in frames.enumerated() { c.draw(i, in: CGRect(x: Double(k % columns) * wide, y: Double(rows - 1 - k / columns) * high, width: wide - 2, height: high - 2)) }
try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.5])!.write(to: URL(fileURLWithPath: a[2]))
print("\(total) sn, \(frames.count) kare")
