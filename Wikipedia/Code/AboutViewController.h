@import WebKit;
@import WMF.Swift;
@import UIKit;

@interface AboutViewController : UIViewController <WKNavigationDelegate>

@property (nonatomic, copy, nullable) void (^didTapImageViewerDemo)(void);

- (instancetype)initWithTheme:(WMFTheme *)theme;

@end
