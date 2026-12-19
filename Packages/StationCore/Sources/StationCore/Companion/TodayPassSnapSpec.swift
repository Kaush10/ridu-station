public struct TodayPassSnapSpec: Sendable {
    public let rubberFactor = 0.55
    public let stretchLimit = 18.0
    public let armDistance = 36.0
    public let ticketTravelBase = 346.0
    public let stubY = 25.0
    public let ticketY = 137.0
    public let apertureTopY = 18.0
    public let exitLiftPt = 4.0
    public let exitLiftMs = 60
    public let exitDropPt = 266.0
    public let exitDropMs = 110
    public let exitScaleFloor = 0.96
    public let boxDelayTowardBatteryMs = 80
    public let boxDelayTowardPassMs = 60
    public let apertureBatteryHeight = 222.0
    public let aperturePassHeight = 201.0
    public let lowerBoxBatteryHeight = 145.0
    public let lowerBoxPassHeight = 247.0
    public let fitWidthPt = 334.0
    public let bodyInsetPt = 0.635

    public init() {}

    public func tabOffset(forPull distance: Double) -> Double {
        guard distance > 0, stretchLimit.isFinite, stretchLimit > 0,
              rubberFactor.isFinite, rubberFactor > 0 else { return 0 }
        guard distance.isFinite else { return stretchLimit }
        let scaled = distance * rubberFactor / stretchLimit
        guard scaled.isFinite else { return stretchLimit }
        return (1 - 1 / (scaled + 1)) * stretchLimit
    }
}
