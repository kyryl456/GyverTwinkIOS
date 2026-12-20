import Foundation

struct CalibrationGrid: Sendable {
    let columns: Int
    let rows: Int
    let values: [UInt8]

    func brightestDifference(from baseline: CalibrationGrid) -> CalibrationPeak? {
        guard columns == baseline.columns,
              rows == baseline.rows,
              values.count == baseline.values.count else { return nil }

        var maximum = 0
        var maximumIndex = 0
        for index in values.indices {
            let difference = max(Int(values[index]) - Int(baseline.values[index]), 0)
            if difference > maximum {
                maximum = difference
                maximumIndex = index
            }
        }
        return CalibrationPeak(
            x: maximumIndex % columns,
            y: maximumIndex / columns,
            rows: rows,
            intensity: maximum
        )
    }

    static func make(
        pixels: UnsafeRawPointer,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        columns: Int = 60
    ) -> CalibrationGrid? {
        guard columns > 0, width >= columns else { return nil }
        let cellSize = width / columns
        guard cellSize > 0 else { return nil }
        let rows = height / cellSize
        guard rows > 0, bytesPerRow >= width * 4 else { return nil }

        var values = [UInt8](repeating: 0, count: columns * rows)
        for y in 0..<rows {
            for x in 0..<columns {
                var sum = 0
                for cellY in 0..<cellSize {
                    for cellX in 0..<cellSize {
                        let offset = (y * cellSize + cellY) * bytesPerRow + (x * cellSize + cellX) * 4
                        let blue = Int(pixels.load(fromByteOffset: offset, as: UInt8.self))
                        let green = Int(pixels.load(fromByteOffset: offset + 1, as: UInt8.self))
                        let red = Int(pixels.load(fromByteOffset: offset + 2, as: UInt8.self))
                        sum += blue / 3 + green / 3 + red / 3
                    }
                }
                values[y * columns + x] = UInt8(sum / (cellSize * cellSize))
            }
        }
        return CalibrationGrid(columns: columns, rows: rows, values: values)
    }
}

struct CalibrationPeak: Equatable, Sendable {
    let x: Int
    let y: Int
    let rows: Int
    let intensity: Int
}

enum GyverTwinkCalibrationProtocol {
    static func stepPayload(index: Int, x: Int, y: Int) -> [Int]? {
        guard (0...500).contains(index), (0...255).contains(x), (0...255).contains(y) else { return nil }
        return [3, 1, index / 100, index % 100, x, y]
    }
}
