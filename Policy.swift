struct Reading: Equatable {
    let percent: Int
    let ac: Bool
    var charging = false
    func target(limit: Int, offOnAC: Bool) -> Bool? {
        ac && offOnAC ? false : percent < limit
    }
}
struct Policy {
    var previous: Reading?
    var override = false
    mutating func decide(_ state: Reading?, actual: Bool, enabled: Bool, limit: Int, offOnAC: Bool, resume: Bool = false, external: Bool = false) -> Bool? {
        guard let state else { return nil }
        let changed = previous?.ac != state.ac || previous?.percent != state.percent
        previous = state
        if changed || resume { override = false }
        else if external { override = true }
        guard enabled, !override, let wanted = state.target(limit: limit, offOnAC: offOnAC), wanted != actual else { return nil }
        return wanted
    }
}

enum Indicator: Equatable {
    case hidden, leaf, charging(Int)
    static func select(low: Bool, charging: Bool, watts: Double?) -> Self {
        guard charging else { return low ? .leaf : .hidden }
        guard let watts else { return .charging(0) }
        return .charging(watts < 20 ? 1 : watts < 45 ? 2 : 3)
    }
    static func watts(mV: Int, mA: Int) -> Double? {
        guard (1...30000).contains(mV), (1...30000).contains(mA) else { return nil }
        return Double(mV * mA) / 1_000_000
    }
}
