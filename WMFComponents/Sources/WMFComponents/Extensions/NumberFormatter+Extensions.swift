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

public extension MeasurementFormatter {

    /// A distance such as "1.2 km" or "0.8 mi": miles where the locale measures roads in miles (the
    /// US, the UK, Liberia, Myanmar), as Android does, and kilometres everywhere else. One decimal at
    /// most. Below 1 km it shows metres, and below 0.1 mi feet, rounded to 10, so that a place
    /// next door never reads "0 km". Not cached: the result depends on the locale, which tests pass in.
    static func wmfDistanceString(meters: Double, locale: Locale = .current) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.maximumFractionDigits = 1
        formatter.numberFormatter.minimumFractionDigits = 0

        let distance = Measurement(value: max(0, meters), unit: UnitLength.meters)
        let usesMiles = ["US", "GB", "LR", "MM"].contains(locale.region?.identifier ?? "")
        let large: UnitLength = usesMiles ? .miles : .kilometers
        let small: UnitLength = usesMiles ? .feet : .meters
        let smallLimit = usesMiles ? Measurement(value: 0.1, unit: UnitLength.miles) : Measurement(value: 1, unit: UnitLength.kilometers)

        let rounded = Measurement(value: max(10, (distance.converted(to: small).value / 10).rounded() * 10), unit: small)
        // 999 m rounds to 1,000 m, which reads better as 1 km.
        guard rounded < smallLimit else {
            return formatter.string(from: distance.converted(to: large))
        }
        return formatter.string(from: rounded)
    }
}
