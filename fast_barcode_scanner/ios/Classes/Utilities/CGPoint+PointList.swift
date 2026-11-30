import CoreGraphics

extension Array where Element == CGPoint {
    /// Integer corner list for Flutter, or empty when any point is NaN or
    /// infinite. Preview layer conversions yield those when the layer has no
    /// usable size, and `Int()` traps on them (MOB-4118).
    var pointList: [[Int]] {
        guard allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return [] }
        return map { [Int($0.x), Int($0.y)] }
    }
}
