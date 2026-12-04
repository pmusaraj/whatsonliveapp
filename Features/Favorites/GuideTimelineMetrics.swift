import Foundation

struct GuideTimelineMetrics: Hashable, Sendable {
    let windowStart: Date
    let slotDuration: TimeInterval
    let slotCount: Int
    let pointsPerMinute: Double
    let channelColumnWidth: Double
    let rowHeight: Double
    let headerHeight: Double

    init(referenceDate: Date, isRegularWidth: Bool) {
        self.windowStart = Self.floorToHalfHour(referenceDate)
        self.slotDuration = 1800
        self.slotCount = 16
        #if os(tvOS)
        self.pointsPerMinute = 6.4
        self.channelColumnWidth = 280
        self.rowHeight = 104
        self.headerHeight = 56
        #else
        self.pointsPerMinute = isRegularWidth ? 4.6 : 3.8
        self.channelColumnWidth = isRegularWidth ? 172 : 116
        self.rowHeight = 74
        self.headerHeight = isRegularWidth ? 36 : 32
        #endif
    }

    var windowEnd: Date {
        windowStart.addingTimeInterval(slotDuration * Double(slotCount))
    }

    var slotWidth: Double {
        pointsPerMinute * (slotDuration / 60.0)
    }

    var totalWidth: Double {
        slotWidth * Double(slotCount)
    }

    var noDataFrame: (x: Double, width: Double) {
        (x: 0, width: min(slotWidth * 4, totalWidth))
    }

    var timeSlots: [Date] {
        (0 ..< slotCount).map { index in
            windowStart.addingTimeInterval(Double(index) * slotDuration)
        }
    }

    func xOffset(for date: Date) -> Double {
        let minutes = date.timeIntervalSince(windowStart) / 60.0
        return min(max(minutes * pointsPerMinute, 0), totalWidth)
    }

    func frame(for program: GuideProgram) -> (x: Double, width: Double)? {
        let clampedStart = max(program.startAt, windowStart)
        let clampedEnd = min(program.endAt, windowEnd)
        guard clampedEnd > clampedStart else { return nil }

        let x = clampedStart.timeIntervalSince(windowStart) / 60.0 * pointsPerMinute
        let width = clampedEnd.timeIntervalSince(clampedStart) / 60.0 * pointsPerMinute
        guard width >= 24 else { return nil }

        return (x: x, width: width)
    }

    static func floorToHalfHour(_ date: Date) -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let minute = components.minute ?? 0
        components.minute = minute < 30 ? 0 : 30
        components.second = 0
        components.nanosecond = 0
        return calendar.date(from: components) ?? date
    }
}
