import Foundation

public enum CubeLUTError: Error, Equatable, Sendable {
    case missingSize
    case invalidSize(Int)
    case duplicateSize
    case unsupportedDomain(String)
    case nonFiniteValue(String)
    case invalidEntryCount(expected: Int, actual: Int)
    case malformedLine(String)
}

/// Parsed 3D LUT ready for `CIColorCubeWithColorSpace`.
public struct CubeLUTData: Sendable {
    public let dimension: Int
    public let cubeData: Data

    public init(dimension: Int, cubeData: Data) {
        self.dimension = dimension
        self.cubeData = cubeData
    }
}

/// Lightweight parser for Adobe `.cube` 3D lookup tables.
public enum CubeLUTParser {
    public static let validSizeRange = 2...65

    public static func parse(_ cubeText: String) throws -> CubeLUTData {
        var dimension: Int?
        var floats: [Float] = []

        for rawLine in cubeText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") {
                continue
            }
            if line.hasPrefix("DOMAIN_") {
                try validateDefaultDomain(line)
                continue
            }
            if line.hasPrefix("LUT_3D_SIZE") {
                guard dimension == nil else {
                    throw CubeLUTError.duplicateSize
                }
                let parts = line.split(whereSeparator: \.isWhitespace)
                guard parts.count == 2, let size = Int(parts[1]) else {
                    throw CubeLUTError.malformedLine(line)
                }
                guard validSizeRange.contains(size) else {
                    throw CubeLUTError.invalidSize(size)
                }
                dimension = size
                floats.reserveCapacity(size * size * size * 4)
                continue
            }

            let comps = line.split(whereSeparator: \.isWhitespace)
            guard comps.count == 3,
                  let r = Float(comps[0]),
                  let g = Float(comps[1]),
                  let b = Float(comps[2]) else {
                throw CubeLUTError.malformedLine(line)
            }
            guard r.isFinite, g.isFinite, b.isFinite else {
                throw CubeLUTError.nonFiniteValue(line)
            }
            floats.append(r)
            floats.append(g)
            floats.append(b)
            floats.append(1.0)
        }

        guard let dim = dimension else {
            throw CubeLUTError.missingSize
        }
        let expectedEntries = dim * dim * dim
        let actualEntries = floats.count / 4
        guard actualEntries == expectedEntries else {
            throw CubeLUTError.invalidEntryCount(expected: expectedEntries, actual: actualEntries)
        }

        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        return CubeLUTData(dimension: dim, cubeData: data)
    }

    private static func validateDefaultDomain(_ line: String) throws {
        let parts = line.split(whereSeparator: \.isWhitespace)
        guard parts.count == 4,
              let v0 = Float(parts[1]), let v1 = Float(parts[2]), let v2 = Float(parts[3]),
              v0.isFinite, v1.isFinite, v2.isFinite else {
            throw CubeLUTError.unsupportedDomain(line)
        }
        let expected: Float
        if parts[0] == "DOMAIN_MIN" {
            expected = 0.0
        } else if parts[0] == "DOMAIN_MAX" {
            expected = 1.0
        } else {
            throw CubeLUTError.unsupportedDomain(line)
        }
        guard abs(v0 - expected) <= 1e-6,
              abs(v1 - expected) <= 1e-6,
              abs(v2 - expected) <= 1e-6 else {
            throw CubeLUTError.unsupportedDomain(line)
        }
    }
}
