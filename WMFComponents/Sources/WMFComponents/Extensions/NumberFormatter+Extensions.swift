import Foundation

public extension NumberFormatter {
    // $0
    static let wmfShortCurrencyFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.maximumFractionDigits = 0
        return formatter
    }()
    
    static let wmfCurrencyFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        return formatter
    }()
}

extension MeasurementFormatter {

    /// A short distance, such as from a place in Places to an article near it: "350 m" and
    /// "1.2 km", or "500 ft" and "0.8 mi" where the locale uses miles. Below 1,000 m the distance
    /// is in meters, and below 528 ft (a tenth of a mile) it is in feet, with no decimals. From
    /// there on it is in kilometers or miles, with one decimal at most.
    static func wmfShortDistance(meters: Double, locale: Locale = .current) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.locale = locale

        let measurement = Measurement(value: max(0, meters), unit: UnitLength.meters)
        let small: Measurement<UnitLength>
        let large: Measurement<UnitLength>
        let smallUnitLimit: Double
        if locale.measurementSystem == .metric {
            small = measurement.converted(to: .meters)
            large = measurement.converted(to: .kilometers)
            smallUnitLimit = 1_000
        } else {
            small = measurement.converted(to: .feet)
            large = measurement.converted(to: .miles)
            smallUnitLimit = 528
        }

        // Compares the value as it would show, so 999.7 m shows as "1 km", not "1,000 m".
        if small.value.rounded() < smallUnitLimit {
            formatter.numberFormatter.maximumFractionDigits = 0
            return formatter.string(from: small)
        }
        formatter.numberFormatter.maximumFractionDigits = 1
        return formatter.string(from: large)
    }
}
