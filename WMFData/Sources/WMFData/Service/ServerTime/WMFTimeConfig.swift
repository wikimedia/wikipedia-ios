import Foundation
import WMFTime

/// The server's time comes from the headers of the feature config response. The app fetches that
/// URL already, and the content delivery network answers it.
public struct WMFTimeConfig: ServerTimeConfig {

    private let primaryAppLanguage: @Sendable () -> WMFLanguage?
    private let serviceEnvironment: @Sendable () -> WMFServiceEnvironment

    /// The defaults read the environment at each call, because the app sets its languages after launch
    /// and the user can change them.
    public init(
        primaryAppLanguage: @escaping @Sendable () -> WMFLanguage? = { WMFDataEnvironment.current.primaryAppLanguage },
        serviceEnvironment: @escaping @Sendable () -> WMFServiceEnvironment = { WMFDataEnvironment.current.serviceEnvironment }
    ) {
        self.primaryAppLanguage = primaryAppLanguage
        self.serviceEnvironment = serviceEnvironment
    }

    public func timeSourceURL() throws -> URL {
        guard let primaryAppLanguage = primaryAppLanguage(),
              let url = URL.featureConfigURL(environment: serviceEnvironment(), project: .wikipedia(primaryAppLanguage)) else {
            throw WMFDataControllerError.failureCreatingRequestURL
        }
        return url
    }
}
