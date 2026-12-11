import Foundation

struct RangeSet<Bound: Comparable> {
    private(set) var ranges: [Range<Bound>] = []

    init() {}

    init(_ range: Range<Bound>) {
        if !range.isEmpty {
            self.ranges = [range]
        }
    }

    init<S: Sequence>(_ ranges: S) where S.Element == Range<Bound> {
        for range in ranges {
            insert(contentsOf: range)
        }
    }

    var isEmpty: Bool {
        ranges.isEmpty
    }

    var count: Int {
        ranges.count
    }

    func contains(_ value: Bound) -> Bool {
        var low = 0
        var high = ranges.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let range = ranges[mid]
            if value < range.lowerBound {
                high = mid - 1
            } else if value >= range.upperBound {
                low = mid + 1
            } else {
                return true
            }
        }
        return false
    }

    mutating func insert(contentsOf range: Range<Bound>) {
        guard !range.isEmpty else { return }
        guard !ranges.isEmpty else {
            ranges = [range]
            return
        }

        var result: [Range<Bound>] = []
        result.reserveCapacity(ranges.count + 1)
        var pending = range
        var placed = false

        for existing in ranges {
            if existing.upperBound < pending.lowerBound {
                result.append(existing)
            } else if pending.upperBound < existing.lowerBound {
                if !placed {
                    result.append(pending)
                    placed = true
                }
                result.append(existing)
            } else {
                pending = Swift.min(pending.lowerBound, existing.lowerBound) ..< Swift.max(pending.upperBound, existing.upperBound)
            }
        }
        if !placed {
            result.append(pending)
        }
        ranges = result
    }

    mutating func remove(contentsOf range: Range<Bound>) {
        guard !range.isEmpty, !ranges.isEmpty else { return }
        var result: [Range<Bound>] = []
        result.reserveCapacity(ranges.count + 1)

        for existing in ranges {
            if existing.upperBound <= range.lowerBound || existing.lowerBound >= range.upperBound {
                result.append(existing)
                continue
            }
            if existing.lowerBound < range.lowerBound {
                result.append(existing.lowerBound ..< range.lowerBound)
            }
            if existing.upperBound > range.upperBound {
                result.append(range.upperBound ..< existing.upperBound)
            }
        }
        ranges = result
    }

    mutating func formUnion(_ other: RangeSet<Bound>) {
        for range in other.ranges {
            insert(contentsOf: range)
        }
    }

    mutating func subtract(_ other: RangeSet<Bound>) {
        for range in other.ranges {
            remove(contentsOf: range)
        }
    }

    func union(_ other: RangeSet<Bound>) -> RangeSet<Bound> {
        var result = self
        result.formUnion(other)
        return result
    }

    func subtracting(_ other: RangeSet<Bound>) -> RangeSet<Bound> {
        var result = self
        result.subtract(other)
        return result
    }
}

extension RangeSet where Bound == Int64 {
    var totalLength: Int64 {
        ranges.reduce(Int64(0)) { $0 + $1.upperBound - $1.lowerBound }
    }
}
