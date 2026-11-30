import GRDB
import UIKit

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        
        _ = try! DatabaseQueue()
        
        
        _ = FTS5.self
        
        
        _ = DatabasePreUpdateEvent.self
        
        
        _ = sqlite3_libversion_number()
        
        return true
    }
}
