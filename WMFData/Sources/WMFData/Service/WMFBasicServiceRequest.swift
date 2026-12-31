import Foundation

public struct WMFBasicServiceRequest: WMFServiceRequest {
    
    public enum ContentType {
        case form
        case json
    }

    public enum AcceptType {
        case json
        case none
    }
    
    public let url: URL?
    public let method: WMFServiceRequestMethod
    public let languageVariantCode: String?
    /// Overrides the Accept-Language header, which otherwise defaults to languageVariantCode
    public let acceptLanguage: String?
    public let parameters: [String: Any]?
    public var contentType: ContentType?
    public var acceptType: AcceptType
    /// Nil uses the default policy of the session. The policy applies to the cache on the device only.
    public var cachePolicy: URLRequest.CachePolicy?

    internal init(url: URL? = nil, method: WMFServiceRequestMethod, languageVariantCode: String? = nil, acceptLanguage: String? = nil, parameters: [String : Any]? = nil, contentType: ContentType? = nil, acceptType: AcceptType, cachePolicy: URLRequest.CachePolicy? = nil) {
        self.url = url
        self.method = method
        self.languageVariantCode = languageVariantCode
        self.acceptLanguage = acceptLanguage
        self.parameters = parameters
        self.contentType = contentType
        self.acceptType = acceptType
        self.cachePolicy = cachePolicy
    }
}
