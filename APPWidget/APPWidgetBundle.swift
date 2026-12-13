import SwiftUI
import WidgetKit

@main
struct APPWidgetBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOSApplicationExtension 16.1, *) {
            APPWidgetLiveActivity()
            DecryptActivityWidget()
            InstallActivityWidget()
        }
    }
}
