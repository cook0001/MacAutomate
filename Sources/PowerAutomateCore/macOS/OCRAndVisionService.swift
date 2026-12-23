// SPDX-License-Identifier: CPAL-1.0
// Copyright (c) 2026 Daniel Cook (cook0001), d/b/a PatchCraft. All Rights Reserved.
//
// The contents of this file are subject to the Common Public Attribution License
// Version 1.0 (the "License"); you may not use this file except in compliance
// with the License. You may obtain a copy of the License at
// https://opensource.org/license/CPAL-1.0. The License is based on the Mozilla
// Public License Version 1.1 but Sections 14 and 15 have been added to cover use
// of software over a computer network and provide for limited attribution for
// the Original Developer. In addition, Exhibit A has been modified to be
// consistent with Exhibit B.
//
// Software distributed under the License is distributed on an "AS IS" basis,
// WITHOUT WARRANTY OF ANY KIND, either express or implied. See the License for
// the specific language governing rights and limitations under the License.
//
// The Original Code is MacAutomate.
// The Initial Developer of the Original Code is Daniel Cook (cook0001).
// Commercial dual-licensing is available at https://patchcraft.dev/licensing/.

import CoreGraphics
import Foundation
import ImageIO
import Vision

public struct OCRTextHit: Sendable {
    public var text: String
    public var screenPoint: CGPoint
    public var boundingBox: CGRect
}

public struct TemplateMatchResult: Sendable {
    public var point: CGPoint?
    public var bestScore: Double
    public var threshold: Double

    public var matched: Bool { point != nil }
}

public enum OCRAndVisionService {
    /// Normalizes threshold inputs:
    /// - 0.0...1.0: direct similarity threshold (e.g. 0.85)
    /// - 50.0...100.0: percentage similarity (e.g. 85 -> 0.85)
    /// - 1.01..<50.0: tolerance allowance (e.g. 20 -> 0.80 similarity)
    /// - > 100.0: 0..255 tolerance scale (e.g. 120 -> ~0.53)
    public static func normalizeMatchThreshold(_ raw: Double) -> Double {
        if raw.isNaN || raw.isInfinite { return 0.85 }
        if raw <= 0.0 { return 0.5 }
        if raw <= 1.0 { return max(0.3, min(1.0, raw)) }
        if raw < 50.0 { return max(0.5, min(0.99, 1.0 - raw / 100.0)) }
        if raw <= 100.0 { return max(0.5, min(1.0, raw / 100.0)) }
        return max(0.5, min(0.99, 1.0 - raw / 255.0))
    }

    private static func primaryDisplayLogicalSize(fallbackWidth: Int, fallbackHeight: Int) -> CGSize {
        let bounds = CGDisplayBounds(CGMainDisplayID())
        if bounds.width > 0 && bounds.height > 0 {
            return bounds.size
        }
        return CGSize(width: fallbackWidth, height: fallbackHeight)
    }

    private static func decodeCGImage(from data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    public static func captureScreenPNG(region: CGRect? = nil) throws -> (data: Data, width: Int, height: Int) {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_cap_\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmp) }

        var args = ["-x", "-t", "png"]
        if let r = region {
            args.append("-R\(Int(r.origin.x)),\(Int(r.origin.y)),\(Int(r.size.width)),\(Int(r.size.height))")
        }
        args.append(tmp.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = args
        let errPipe = Pipe()
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            throw NSError(
                domain: "OCRAndVisionService",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to launch screencapture: \(error.localizedDescription)"]
            )
        }
        let errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0, let data = try? Data(contentsOf: tmp), !data.isEmpty else {
            let stderr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let detail = stderr.isEmpty
                ? "Screen capture failed. Enable Mac Automate in System Settings -> Privacy & Security -> Screen Recording."
                : "Screen capture failed: \(stderr)"
            throw NSError(domain: "OCRAndVisionService", code: 1, userInfo: [NSLocalizedDescriptionKey: detail])
        }
        let dims = pngDimensions(data) ?? (0, 0)
        return (data, dims.0, dims.1)
    }

    public static func captureScreenPNGAsync(region: CGRect? = nil) async throws -> (data: Data, width: Int, height: Int) {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_cap_\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmp) }

        var args = ["-x", "-t", "png"]
        if let r = region {
            args.append("-R\(Int(r.origin.x)),\(Int(r.origin.y)),\(Int(r.size.width)),\(Int(r.size.height))")
        }
        args.append(tmp.path)

        let res = try await ProcessRunner.run(executable: "/usr/sbin/screencapture", arguments: args)
        guard res.exitCode == 0, let data = try? Data(contentsOf: tmp), !data.isEmpty else {
            let detail = res.stderr.isEmpty
                ? "Screen capture failed. Enable Mac Automate in System Settings -> Privacy & Security -> Screen Recording."
                : "Screen capture failed: \(res.stderr)"
            throw NSError(domain: "OCRAndVisionService", code: 1, userInfo: [NSLocalizedDescriptionKey: detail])
        }
        let dims = pngDimensions(data) ?? (0, 0)
        return (data, dims.0, dims.1)
    }

    public static func captureInteractiveRegionPNG() async -> (data: Data, width: Int, height: Int)? {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_region_\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard let res = try? await ProcessRunner.run(
            executable: "/usr/sbin/screencapture",
            arguments: ["-i", "-x", "-t", "png", tmp.path]
        ),
              res.exitCode == 0,
              let data = try? Data(contentsOf: tmp),
              !data.isEmpty else {
            return nil
        }
        let dims = pngDimensions(data) ?? (0, 0)
        return (data, dims.0, dims.1)
    }

    public static func pngDimensions(_ data: Data) -> (Int, Int)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (w, h)
    }

    public static func recognizeText(in imageData: Data, accurate: Bool = true) throws -> (fullText: String, hits: [(text: String, normRect: CGRect)]) {
        guard let cgImage = decodeCGImage(from: imageData) else {
            throw NSError(domain: "OCRAndVisionService", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid image data for OCR"])
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let results = request.results ?? []
        var lines: [String] = []
        var hits: [(String, CGRect)] = []
        for obs in results {
            if let top = obs.topCandidates(1).first {
                lines.append(top.string)
                hits.append((top.string, obs.boundingBox))
            }
        }
        return (lines.joined(separator: "\n"), hits)
    }

    public static func detectBarcodes(in imageData: Data) throws -> [(payload: String, symbology: String)] {
        guard let cgImage = decodeCGImage(from: imageData) else {
            throw NSError(domain: "OCRAndVisionService", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid image data for barcode detection"])
        }
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])
        let results = request.results ?? []
        return results.compactMap { obs in
            guard let payload = obs.payloadStringValue, !payload.isEmpty else { return nil }
            return (payload, obs.symbology.rawValue)
        }
    }

    public static func findTextOnScreen(_ query: String, caseSensitive: Bool = false) throws -> OCRTextHit? {
        let snap = try captureScreenPNG()
        let logical = primaryDisplayLogicalSize(fallbackWidth: snap.width, fallbackHeight: snap.height)
        return try findTextInImage(snap.data, query: query, caseSensitive: caseSensitive, logicalScreenSize: logical)
    }

    public static func findTextOnScreenAsync(_ query: String, caseSensitive: Bool = false) async throws -> OCRTextHit? {
        try Task.checkCancellation()
        let snap = try await captureScreenPNGAsync()
        try Task.checkCancellation()
        let logical = primaryDisplayLogicalSize(fallbackWidth: snap.width, fallbackHeight: snap.height)
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try findTextInImage(snap.data, query: query, caseSensitive: caseSensitive, logicalScreenSize: logical)
        }.value
    }

    private static func findTextInImage(
        _ imageData: Data,
        query: String,
        caseSensitive: Bool,
        logicalScreenSize: CGSize
    ) throws -> OCRTextHit? {
        guard let cgImage = decodeCGImage(from: imageData) else {
            throw NSError(domain: "OCRAndVisionService", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid image data for OCR"])
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive, .diacriticInsensitive]
        for obs in request.results ?? [] {
            guard let top = obs.topCandidates(1).first else { continue }
            let line = top.string
            guard let range = line.range(of: query, options: options) else { continue }
            let normRect = (try? top.boundingBox(for: range)?.boundingBox) ?? obs.boundingBox
            let centerX = normRect.midX * logicalScreenSize.width
            let centerY = (1.0 - normRect.midY) * logicalScreenSize.height
            return OCRTextHit(
                text: line,
                screenPoint: CGPoint(x: centerX, y: centerY),
                boundingBox: normRect
            )
        }
        return nil
    }

    public static func findTemplateImageOnScreen(templatePNG: Data, tolerance: Double = 0.85) throws -> CGPoint? {
        let snap = try captureScreenPNG()
        let logical = primaryDisplayLogicalSize(fallbackWidth: snap.width, fallbackHeight: snap.height)
        return try matchTemplate(inScreenPNG: snap.data, templatePNG: templatePNG, tolerance: tolerance, logicalScreenSize: logical).point
    }

    public static func findTemplateImageOnScreenAsync(templatePNG: Data, tolerance: Double = 0.85) async throws -> TemplateMatchResult {
        try Task.checkCancellation()
        let snap = try await captureScreenPNGAsync()
        try Task.checkCancellation()
        let logical = primaryDisplayLogicalSize(fallbackWidth: snap.width, fallbackHeight: snap.height)
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try matchTemplate(inScreenPNG: snap.data, templatePNG: templatePNG, tolerance: tolerance, logicalScreenSize: logical)
        }.value
    }

    /// Two-stage coarse-to-fine RGBA color template matcher.
    public static func matchTemplate(
        inScreenPNG screenPNG: Data,
        templatePNG: Data,
        tolerance: Double = 0.85,
        logicalScreenSize: CGSize? = nil
    ) throws -> TemplateMatchResult {
        let threshold = normalizeMatchThreshold(tolerance)
        guard let screenImg = decodeCGImage(from: screenPNG),
              let tmplImg = decodeCGImage(from: templatePNG) else {
            return TemplateMatchResult(point: nil, bestScore: 0, threshold: threshold)
        }

        let fullSW = screenImg.width
        let fullSH = screenImg.height
        let fullTW = tmplImg.width
        let fullTH = tmplImg.height
        guard fullTW <= fullSW, fullTH <= fullSH, fullTW >= 4, fullTH >= 4 else {
            return TemplateMatchResult(point: nil, bestScore: 0, threshold: threshold)
        }

        let coarseScale: Int
        if max(fullSW, fullSH) >= 2400 && min(fullTW, fullTH) >= 32 {
            coarseScale = 4
        } else if max(fullSW, fullSH) >= 1200 && min(fullTW, fullTH) >= 16 {
            coarseScale = 2
        } else {
            coarseScale = 1
        }

        let csw = max(4, fullSW / coarseScale)
        let csh = max(4, fullSH / coarseScale)
        let ctw = max(4, fullTW / coarseScale)
        let cth = max(4, fullTH / coarseScale)
        guard ctw <= csw, cth <= csh else {
            return TemplateMatchResult(point: nil, bestScore: 0, threshold: threshold)
        }

        let csRGBA = rgbaBytes(of: screenImg, width: csw, height: csh)
        let ctRGBA = rgbaBytes(of: tmplImg, width: ctw, height: cth)
        guard csRGBA.count == csw * csh * 4, ctRGBA.count == ctw * cth * 4 else {
            return TemplateMatchResult(point: nil, bestScore: 0, threshold: threshold)
        }

        let sampleStrideX = max(1, ctw / 6)
        let sampleStrideY = max(1, cth / 6)
        var coarseSamples: [(offset: Int, r: Int, g: Int, b: Int)] = []
        coarseSamples.reserveCapacity(64)
        for ty in stride(from: 0, to: cth, by: sampleStrideY) {
            for tx in stride(from: 0, to: ctw, by: sampleStrideX) {
                let off = (ty * ctw + tx) * 4
                coarseSamples.append(((ty * csw + tx) * 4, Int(ctRGBA[off]), Int(ctRGBA[off + 1]), Int(ctRGBA[off + 2])))
            }
        }
        guard !coarseSamples.isEmpty else {
            return TemplateMatchResult(point: nil, bestScore: 0, threshold: threshold)
        }

        let maxCoarseDiff = coarseSamples.count * 3 * 255
        let searchStep = max(2, min(6, min(ctw, cth) / 6))
        var topCandidates: [(x: Int, y: Int, score: Double)] = []
        topCandidates.reserveCapacity(16)
        var minTopScore = -1.0

        try csRGBA.withUnsafeBufferPointer { sBuf in
            guard let sBase = sBuf.baseAddress else { return }
            let sampleCount = coarseSamples.count
            for y in stride(from: 0, through: csh - cth, by: searchStep) {
                if Task.isCancelled { throw CancellationError() }
                let rowBase = y * csw * 4
                for x in stride(from: 0, through: csw - ctw, by: searchStep) {
                    let origin = rowBase + x * 4
                    var diff = 0
                    let abortLimit = topCandidates.count >= 12
                        ? Int((1.0 - minTopScore) * Double(maxCoarseDiff)) + 1
                        : Int.max

                    var i = 0
                    while i < sampleCount {
                        let s = coarseSamples[i]
                        let p = origin + s.offset
                        diff += abs(Int(sBase[p]) - s.r)
                        diff += abs(Int(sBase[p + 1]) - s.g)
                        diff += abs(Int(sBase[p + 2]) - s.b)
                        if diff > abortLimit { break }
                        i &+= 1
                    }

                    if i == sampleCount {
                        let score = 1.0 - (Double(diff) / Double(maxCoarseDiff))
                        if topCandidates.count < 12 || score > minTopScore {
                            topCandidates.append((x, y, score))
                            topCandidates.sort { $0.score > $1.score }
                            if topCandidates.count > 12 { topCandidates.removeLast() }
                            minTopScore = topCandidates.last?.score ?? -1.0
                        }
                    }
                }
            }
        }

        let fineScale = max(1, coarseScale / 2)
        let fsw = max(4, fullSW / fineScale)
        let fsh = max(4, fullSH / fineScale)
        let ftw = max(4, fullTW / fineScale)
        let fth = max(4, fullTH / fineScale)

        let fsRGBA: [UInt8]
        let ftRGBA: [UInt8]
        if fineScale == coarseScale {
            fsRGBA = csRGBA
            ftRGBA = ctRGBA
        } else {
            fsRGBA = rgbaBytes(of: screenImg, width: fsw, height: fsh)
            ftRGBA = rgbaBytes(of: tmplImg, width: ftw, height: fth)
        }

        let fineStrideX = max(1, ftw / 16)
        let fineStrideY = max(1, fth / 16)
        var fineSamples: [(offset: Int, r: Int, g: Int, b: Int)] = []
        fineSamples.reserveCapacity(300)
        for ty in stride(from: 0, to: fth, by: fineStrideY) {
            for tx in stride(from: 0, to: ftw, by: fineStrideX) {
                let off = (ty * ftw + tx) * 4
                fineSamples.append(((ty * fsw + tx) * 4, Int(ftRGBA[off]), Int(ftRGBA[off + 1]), Int(ftRGBA[off + 2])))
            }
        }

        let maxFineDiff = max(1, fineSamples.count * 3 * 255)
        let ratio = coarseScale / fineScale
        let radius = max(2, searchStep * ratio + 2)
        var bestScore = -1.0
        var bestX = 0
        var bestY = 0

        try fsRGBA.withUnsafeBufferPointer { fBuf in
            guard let fBase = fBuf.baseAddress else { return }
            let sampleCount = fineSamples.count
            for cand in topCandidates {
                if Task.isCancelled { throw CancellationError() }
                let cx = cand.x * ratio
                let cy = cand.y * ratio
                let minY = max(0, cy - radius)
                let maxY = min(fsh - fth, cy + radius)
                let minX = max(0, cx - radius)
                let maxX = min(fsw - ftw, cx + radius)
                guard minY <= maxY, minX <= maxX else { continue }

                for y in minY...maxY {
                    let rowBase = y * fsw * 4
                    for x in minX...maxX {
                        let origin = rowBase + x * 4
                        var diff = 0
                        let abortLimit = bestScore > 0
                            ? Int((1.0 - bestScore) * Double(maxFineDiff)) + 1
                            : Int.max
                        var i = 0
                        while i < sampleCount {
                            let s = fineSamples[i]
                            let p = origin + s.offset
                            diff += abs(Int(fBase[p]) - s.r)
                            diff += abs(Int(fBase[p + 1]) - s.g)
                            diff += abs(Int(fBase[p + 2]) - s.b)
                            if diff > abortLimit { break }
                            i &+= 1
                        }
                        if i == sampleCount {
                            let score = 1.0 - (Double(diff) / Double(maxFineDiff))
                            if score > bestScore {
                                bestScore = score
                                bestX = x
                                bestY = y
                            }
                        }
                    }
                }
            }
        }

        guard bestScore >= threshold else {
            return TemplateMatchResult(point: nil, bestScore: max(0, bestScore), threshold: threshold)
        }

        let logical = logicalScreenSize ?? CGSize(width: fullSW, height: fullSH)
        let normX = (Double(bestX) + Double(ftw) / 2.0) / Double(fsw)
        let normY = (Double(bestY) + Double(fth) / 2.0) / Double(fsh)
        let pt = CGPoint(x: normX * logical.width, y: normY * logical.height)
        return TemplateMatchResult(point: pt, bestScore: bestScore, threshold: threshold)
    }

    private static func rgbaBytes(of image: CGImage, width: Int, height: Int) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: width * height * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buf,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buf
    }
}
