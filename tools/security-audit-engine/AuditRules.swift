import Foundation

struct AuditPatternRule: Sendable {
    let id: String
    let name: String
    let severity: AuditSeverity
    let confidence: Int
    let regexes: [NSRegularExpression]
    let description: String
    let cwe: String
    let owasp: String
    let masvs: String
    let category: String
}

struct AuditTrackerDef: Sendable {
    let name: String
    let category: String
    let regexes: [NSRegularExpression]
}

struct AuditSecretDef: Sendable {
    enum Gate: Sendable {
        case none
        case awsSecretContext
        case twilioTokenContext
        case assignedHighEntropy
    }

    let id: String
    let name: String
    let severity: AuditSeverity
    let confidence: Int
    let regex: NSRegularExpression
    let captureGroup: Int
    let gate: Gate
    let description: String
    let cwe: String
    let owasp: String
    let masvs: String
}

enum AuditRuleBook {
    static func regex(_ pattern: String, caseInsensitive: Bool = false) -> NSRegularExpression {
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if caseInsensitive {
            options.insert(.caseInsensitive)
        }
        return try! NSRegularExpression(pattern: pattern, options: options)
    }

    static let rules: [AuditPatternRule] = [
        AuditPatternRule(id: "nsuserdefaults", name: "NSUserDefaults Insecure Storage", severity: .warning, confidence: 70,
            regexes: [regex("\\bNSUserDefaults\\b"), regex("\\bUserDefaults\\.standard\\b"), regex("\\.standardUserDefaults\\b")],
            description: "NSUserDefaults stores data unencrypted in plist files; readable from backups.",
            cwe: "CWE-312", owasp: "M2", masvs: "STORAGE-2", category: "storage"),
        AuditPatternRule(id: "coredata", name: "CoreData Unencrypted Storage", severity: .warning, confidence: 60,
            regexes: [regex("\\bNSManagedObject\\b"), regex("\\bNSPersistentContainer\\b"), regex("\\bNSManagedObjectContext\\b")],
            description: "CoreData stores data in an unencrypted SQLite database by default.",
            cwe: "CWE-312", owasp: "M2", masvs: "STORAGE-14", category: "storage"),
        AuditPatternRule(id: "realm", name: "Realm Database (Check Encryption)", severity: .warning, confidence: 55,
            regexes: [regex("\\bRealm\\.Configuration\\b"), regex("\\bRealmSwift\\b"), regex("\\bRLMRealm\\b")],
            description: "Realm detected. Ensure encryptionKey is set for sensitive data.",
            cwe: "CWE-312", owasp: "M2", masvs: "STORAGE-14", category: "storage"),
        AuditPatternRule(id: "sqlite", name: "SQLite Without Encryption", severity: .warning, confidence: 60,
            regexes: [regex("\\bsqlite3_open\\b"), regex("\\bsqlite3_exec\\b"), regex("\\bFMDatabase\\b")],
            description: "SQLite data is unencrypted unless SQLCipher is used.",
            cwe: "CWE-312", owasp: "M2", masvs: "STORAGE-14", category: "storage"),
        AuditPatternRule(id: "keychain", name: "Keychain Secure Storage", severity: .secure, confidence: 90,
            regexes: [regex("\\bSecItemAdd\\b"), regex("\\bSecItemCopyMatching\\b"), regex("\\bkSecClass[A-Z]\\w+\\b"), regex("\\bKeychainSwift\\b")],
            description: "Keychain APIs detected - recommended for secrets.",
            cwe: "", owasp: "", masvs: "STORAGE-1", category: "storage"),
        AuditPatternRule(id: "plist_write", name: "Plist File Write", severity: .warning, confidence: 55,
            regexes: [regex("\\bwriteToFile:.*?\\.plist\\b"), regex("\\bNSKeyedArchiver\\b"), regex("\\bPropertyListSerialization\\b")],
            description: "Data written to plist files is not encrypted.",
            cwe: "CWE-312", owasp: "M2", masvs: "STORAGE-2", category: "storage"),
        AuditPatternRule(id: "weak_md5", name: "Weak Hash Algorithm (MD5)", severity: .high, confidence: 85,
            regexes: [regex("\\bCC_MD5\\b"), regex("\\bkCCHmacAlgMD5\\b"), regex("CryptoKit\\.MD5")],
            description: "MD5 is broken. Use SHA-256 or better.",
            cwe: "CWE-327", owasp: "M5", masvs: "CRYPTO-4", category: "crypto"),
        AuditPatternRule(id: "weak_sha1", name: "Weak Hash Algorithm (SHA1)", severity: .high, confidence: 80,
            regexes: [regex("\\bCC_SHA1\\b"), regex("\\bkCCHmacAlgSHA1\\b"), regex("CryptoKit\\.Insecure\\.SHA1")],
            description: "SHA-1 is deprecated; use SHA-256+.",
            cwe: "CWE-327", owasp: "M5", masvs: "CRYPTO-4", category: "crypto"),
        AuditPatternRule(id: "weak_des", name: "Weak Encryption (DES / 3DES)", severity: .high, confidence: 90,
            regexes: [regex("\\bkCCAlgorithmDES\\b"), regex("\\bkCCAlgorithm3DES\\b"), regex("\\bDES_ecb_encrypt\\b")],
            description: "DES/3DES are obsolete. Use AES-256-GCM.",
            cwe: "CWE-327", owasp: "M5", masvs: "CRYPTO-3", category: "crypto"),
        AuditPatternRule(id: "ecb_mode", name: "ECB Cipher Mode", severity: .high, confidence: 85,
            regexes: [regex("\\bkCCOptionECBMode\\b"), regex("\\.ECB\\b")],
            description: "ECB mode leaks patterns. Use CBC + HMAC, or GCM.",
            cwe: "CWE-327", owasp: "M5", masvs: "CRYPTO-3", category: "crypto"),
        AuditPatternRule(id: "insecure_random", name: "Insecure RNG", severity: .warning, confidence: 70,
            regexes: [regex("\\brand\\s*\\(\\s*\\)"), regex("\\brandom\\s*\\(\\s*\\)"), regex("\\barc4random\\s*\\(\\s*\\)"), regex("\\bsrand\\s*\\(")],
            description: "Use SecRandomCopyBytes for crypto-grade randomness.",
            cwe: "CWE-330", owasp: "M5", masvs: "CRYPTO-6", category: "crypto"),
        AuditPatternRule(id: "http_url", name: "Insecure HTTP URL", severity: .high, confidence: 80,
            regexes: [regex("\\bhttp://(?!localhost|127\\.0\\.0\\.1|0\\.0\\.0\\.0|[a-zA-Z0-9.-]+\\.local\\b)[a-zA-Z0-9][a-zA-Z0-9.-]*[^\\s\"'<>]*")],
            description: "Unencrypted HTTP. Use HTTPS or add an ATS exception with justification.",
            cwe: "CWE-319", owasp: "M3", masvs: "NETWORK-1", category: "network"),
        AuditPatternRule(id: "ssl_disabled", name: "SSL/TLS Validation Disabled", severity: .high, confidence: 90,
            regexes: [regex("\\ballowInvalidCertificates\\s*=\\s*true\\b", caseInsensitive: true), regex("\\bvalidatesDomainName\\s*=\\s*false\\b", caseInsensitive: true), regex("\\bSSLPinningMode\\.none\\b"), regex("\\bcontinueWithoutCredentialForAuthenticationChallenge\\b")],
            description: "TLS validation disabled - MITM risk.",
            cwe: "CWE-295", owasp: "M3", masvs: "NETWORK-4", category: "network"),
        AuditPatternRule(id: "ssl_pinning", name: "SSL/Certificate Pinning Found", severity: .secure, confidence: 75,
            regexes: [regex("\\bSecTrustEvaluate\\b"), regex("\\bTrustKit\\b"), regex("\\bpinnedCertificates\\b"), regex("\\bevaluateServerTrust\\b")],
            description: "TLS pinning implementation detected.",
            cwe: "", owasp: "", masvs: "NETWORK-4", category: "network"),
        AuditPatternRule(id: "logging", name: "Debug Logging", severity: .warning, confidence: 50,
            regexes: [regex("\\bNSLog\\s*\\("), regex("\\bos_log\\s*\\("), regex("\\bprint\\s*\\("), regex("\\bdebugPrint\\s*\\(")],
            description: "Logging may leak sensitive data - guard in production.",
            cwe: "CWE-532", owasp: "M9", masvs: "STORAGE-3", category: "leakage"),
        AuditPatternRule(id: "clipboard", name: "Pasteboard / Clipboard Access", severity: .warning, confidence: 60,
            regexes: [regex("\\bUIPasteboard\\b"), regex("\\bgeneralPasteboard\\b")],
            description: "Other apps can read the pasteboard. Clear sensitive data after use.",
            cwe: "CWE-200", owasp: "M2", masvs: "STORAGE-10", category: "leakage"),
        AuditPatternRule(id: "screenshot", name: "Background-Screenshot Risk", severity: .info, confidence: 55,
            regexes: [regex("\\bapplicationDidEnterBackground\\b"), regex("\\bwillResignActive\\b"), regex("\\bsceneDidEnterBackground\\b")],
            description: "iOS snapshots the app when backgrounded. Mask sensitive UI here.",
            cwe: "CWE-200", owasp: "M2", masvs: "STORAGE-9", category: "leakage"),
        AuditPatternRule(id: "cache", name: "URL/HTTP Cache Usage", severity: .info, confidence: 50,
            regexes: [regex("\\bURLCache\\b"), regex("\\bNSURLCache\\b"), regex("\\bHTTPCookieStorage\\b")],
            description: "Cached responses may persist sensitive data. Disable for sensitive endpoints.",
            cwe: "CWE-524", owasp: "M2", masvs: "STORAGE-5", category: "leakage"),
        AuditPatternRule(id: "jailbreak", name: "Jailbreak Detection", severity: .secure, confidence: 75,
            regexes: [regex("/Applications/Cydia\\.app\\b"), regex("\\bcydia://"), regex("\\bisJailbroken\\b"), regex("/private/var/lib/apt\\b")],
            description: "Jailbreak detection logic present.",
            cwe: "", owasp: "", masvs: "RESILIENCE-1", category: "resilience"),
        AuditPatternRule(id: "antidebug", name: "Anti-Debug Protection", severity: .secure, confidence: 75,
            regexes: [regex("\\bPT_DENY_ATTACH\\b"), regex("\\bptrace\\b"), regex("\\bP_TRACED\\b")],
            description: "Anti-debug measures present.",
            cwe: "", owasp: "", masvs: "RESILIENCE-2", category: "resilience"),
        AuditPatternRule(id: "uiwebview", name: "Deprecated UIWebView", severity: .warning, confidence: 90,
            regexes: [regex("\\bUIWebView\\b")],
            description: "UIWebView is deprecated since iOS 12. Use WKWebView.",
            cwe: "CWE-919", owasp: "M1", masvs: "PLATFORM-5", category: "platform"),
        AuditPatternRule(id: "webview_js", name: "JavaScript Execution in WebView", severity: .warning, confidence: 65,
            regexes: [regex("\\bevaluateJavaScript\\b"), regex("\\bstringByEvaluatingJavaScriptFromString\\b")],
            description: "evaluateJavaScript with untrusted input may enable XSS-like injection.",
            cwe: "CWE-79", owasp: "M7", masvs: "PLATFORM-6", category: "platform"),
        AuditPatternRule(id: "loadhtml_xss", name: "loadHTMLString XSS Risk", severity: .high, confidence: 70,
            regexes: [regex("\\bloadHTMLString\\b")],
            description: "loadHTMLString with untrusted input may inject scripts.",
            cwe: "CWE-79", owasp: "M7", masvs: "PLATFORM-6", category: "platform"),
        AuditPatternRule(id: "biometric", name: "Biometric Authentication", severity: .info, confidence: 80,
            regexes: [regex("\\bLAContext\\b"), regex("\\bevaluatePolicy\\b"), regex("\\bbiometryType\\b"), regex("\\bLocalAuthentication\\b")],
            description: "Biometric authentication (Face ID / Touch ID) used.",
            cwe: "", owasp: "", masvs: "AUTH-8", category: "auth"),
        AuditPatternRule(id: "file_no_protection", name: "File Without Data Protection", severity: .high, confidence: 90,
            regexes: [regex("\\bNSFileProtectionNone\\b"), regex("\\.completeFileProtection\\s*=\\s*\\.none\\b")],
            description: "File protection disabled - file accessible when device locked.",
            cwe: "CWE-311", owasp: "", masvs: "STORAGE-1", category: "storage"),
        AuditPatternRule(id: "file_protected", name: "File Data Protection Enabled", severity: .secure, confidence: 85,
            regexes: [regex("\\bNSFileProtectionComplete\\b"), regex("\\bcompleteFileProtection\\b")],
            description: "Files use complete data protection - locked when device locked.",
            cwe: "", owasp: "", masvs: "STORAGE-1", category: "storage"),
        AuditPatternRule(id: "objc_swizzle", name: "Objective-C Method Swizzling", severity: .info, confidence: 70,
            regexes: [regex("\\bmethod_exchangeImplementations\\b"), regex("\\bclass_addMethod\\b"), regex("\\bobject_setClass\\b")],
            description: "Runtime method swizzling - can be a security risk if attacker-controllable.",
            cwe: "", owasp: "", masvs: "RESILIENCE-9", category: "resilience"),
        AuditPatternRule(id: "dynamic_library", name: "Dynamic Library Loading", severity: .warning, confidence: 70,
            regexes: [regex("\\bdlopen\\s*\\("), regex("\\bdlsym\\s*\\("), regex("\\bNSBundle\\b.*\\bload\\b")],
            description: "dlopen/dlsym can enable code injection if paths are attacker-controllable.",
            cwe: "CWE-427", owasp: "", masvs: "RESILIENCE-9", category: "resilience"),
        AuditPatternRule(id: "localhost_url", name: "Debug / Localhost URL", severity: .warning, confidence: 75,
            regexes: [regex("https?://localhost[:\\d]*[^\\s\"'<>]*", caseInsensitive: true), regex("https?://127\\.0\\.0\\.1[:\\d]*[^\\s\"'<>]*", caseInsensitive: true), regex("https?://0\\.0\\.0\\.0[:\\d]*[^\\s\"'<>]*", caseInsensitive: true)],
            description: "Localhost / debug URLs - remove before release.",
            cwe: "CWE-489", owasp: "M1", masvs: "CODE-4", category: "leakage"),
        AuditPatternRule(id: "aws_s3_url", name: "AWS S3 URL", severity: .warning, confidence: 60,
            regexes: [regex("https?://[a-zA-Z0-9.-]*\\.?s3[.-][a-zA-Z0-9.-]*\\.amazonaws\\.com[^\\s\"'<>]*", caseInsensitive: true), regex("\\bs3://[a-zA-Z0-9.\\-]+")],
            description: "S3 bucket reference. Verify bucket is private if used for sensitive data.",
            cwe: "CWE-200", owasp: "M1", masvs: "STORAGE-12", category: "cloud"),
        AuditPatternRule(id: "location_tracking", name: "Location Access", severity: .info, confidence: 90,
            regexes: [regex("\\bCLLocationManager\\b"), regex("\\bstartUpdatingLocation\\b"), regex("\\brequestAlwaysAuthorization\\b")],
            description: "Location access. Confirm consent + minimization.",
            cwe: "", owasp: "", masvs: "PRIVACY-1", category: "privacy"),
        AuditPatternRule(id: "contacts_access", name: "Contacts Access", severity: .info, confidence: 90,
            regexes: [regex("\\bCNContactStore\\b"), regex("\\bABAddressBook\\b")],
            description: "Contacts access. Ensure justification.",
            cwe: "", owasp: "", masvs: "PRIVACY-1", category: "privacy"),
        AuditPatternRule(id: "camera_microphone", name: "Camera / Microphone Access", severity: .info, confidence: 85,
            regexes: [regex("\\bAVCaptureDevice\\b"), regex("\\bAVAudioSession\\b")],
            description: "Camera/microphone access. Ensure justification.",
            cwe: "", owasp: "", masvs: "PRIVACY-1", category: "privacy")
    ]

    static let trackers: [AuditTrackerDef] = [
        AuditTrackerDef(name: "Facebook SDK", category: "ads", regexes: [regex("\\bFBSDKCore\\b"), regex("\\bcom\\.facebook\\b"), regex("\\bFBSDK[A-Z]\\w+\\b")]),
        AuditTrackerDef(name: "Google Analytics", category: "analytics", regexes: [regex("\\bGoogleAnalytics\\b"), regex("\\bGAI\\b"), regex("\\bGTMSession\\b")]),
        AuditTrackerDef(name: "Firebase", category: "analytics", regexes: [regex("\\bFirebaseAnalytics\\b"), regex("\\bFIRAnalytics\\b"), regex("\\bFirebaseCore\\b")]),
        AuditTrackerDef(name: "Crashlytics", category: "crash", regexes: [regex("\\bCrashlytics\\b"), regex("\\bFabric\\b")]),
        AuditTrackerDef(name: "Mixpanel", category: "analytics", regexes: [regex("\\bMixpanel\\b")]),
        AuditTrackerDef(name: "Amplitude", category: "analytics", regexes: [regex("\\bAmplitude\\b")]),
        AuditTrackerDef(name: "Adjust", category: "attribution", regexes: [regex("\\bAdjustSdk\\b"), regex("\\bAdjust\\.framework\\b")]),
        AuditTrackerDef(name: "AppsFlyer", category: "attribution", regexes: [regex("\\bAppsFlyer\\b"), regex("\\bAppsFlyerLib\\b")]),
        AuditTrackerDef(name: "Branch", category: "attribution", regexes: [regex("\\bBranchSDK\\b"), regex("\\bBranch\\.framework\\b")]),
        AuditTrackerDef(name: "Segment", category: "analytics", regexes: [regex("\\bSegment\\b"), regex("\\bAnalytics\\.framework\\b")]),
        AuditTrackerDef(name: "Flurry", category: "analytics", regexes: [regex("\\bFlurry\\b")]),
        AuditTrackerDef(name: "OneSignal", category: "push", regexes: [regex("\\bOneSignal\\b")]),
        AuditTrackerDef(name: "Braze (Appboy)", category: "engagement", regexes: [regex("\\bAppboy\\b"), regex("\\bBraze\\b")]),
        AuditTrackerDef(name: "Intercom", category: "support", regexes: [regex("\\bIntercom\\b")]),
        AuditTrackerDef(name: "Sentry", category: "crash", regexes: [regex("\\bSentry\\b")]),
        AuditTrackerDef(name: "New Relic", category: "apm", regexes: [regex("\\bNewRelic\\b")]),
        AuditTrackerDef(name: "Bugsnag", category: "crash", regexes: [regex("\\bBugsnag\\b")]),
        AuditTrackerDef(name: "Instabug", category: "support", regexes: [regex("\\bInstabug\\b")]),
        AuditTrackerDef(name: "RevenueCat", category: "iap", regexes: [regex("\\bRevenueCat\\b"), regex("\\bPurchases\\.framework\\b")]),
        AuditTrackerDef(name: "AdMob", category: "ads", regexes: [regex("\\bGoogleMobileAds\\b"), regex("\\bGADBanner\\b")]),
        AuditTrackerDef(name: "AppLovin", category: "ads", regexes: [regex("\\bAppLovin\\b")]),
        AuditTrackerDef(name: "Unity Ads", category: "ads", regexes: [regex("\\bUnityAds\\b")]),
        AuditTrackerDef(name: "ironSource", category: "ads", regexes: [regex("\\bIronSource\\b")]),
        AuditTrackerDef(name: "Chartboost", category: "ads", regexes: [regex("\\bChartboost\\b")]),
        AuditTrackerDef(name: "Vungle", category: "ads", regexes: [regex("\\bVungle\\b")]),
        AuditTrackerDef(name: "AdColony", category: "ads", regexes: [regex("\\bAdColony\\b")]),
        AuditTrackerDef(name: "Tapjoy", category: "ads", regexes: [regex("\\bTapjoy\\b")]),
        AuditTrackerDef(name: "Mapbox", category: "maps", regexes: [regex("\\bMapbox\\b")]),
        AuditTrackerDef(name: "Google Maps", category: "maps", regexes: [regex("\\bGoogleMaps\\b")]),
        AuditTrackerDef(name: "Stripe", category: "payments", regexes: [regex("\\bStripe\\.framework\\b"), regex("\\bStripeCore\\b")]),
        AuditTrackerDef(name: "Braintree", category: "payments", regexes: [regex("\\bBraintree\\b")]),
        AuditTrackerDef(name: "PayPal", category: "payments", regexes: [regex("\\bPayPal\\b")]),
        AuditTrackerDef(name: "AWS SDK", category: "cloud", regexes: [regex("\\bAWSS3\\b"), regex("\\bAWSCore\\b"), regex("\\bAWSCognito\\b")]),
        AuditTrackerDef(name: "Zendesk", category: "support", regexes: [regex("\\bZendesk\\b")]),
        AuditTrackerDef(name: "Twilio", category: "comms", regexes: [regex("\\bTwilio\\b")])
    ]

    static let secretDetectors: [AuditSecretDef] = [
        AuditSecretDef(id: "aws_access_key_id", name: "AWS Access Key ID", severity: .high, confidence: 95,
            regex: regex("\\b((?:AKIA|ABIA|ACCA|ASIA)[0-9A-Z]{16})\\b"), captureGroup: 1, gate: .none,
            description: "AWS access key ID found. Rotate immediately and remove from binary.",
            cwe: "CWE-798", owasp: "M9", masvs: "STORAGE-14"),
        AuditSecretDef(id: "aws_secret_access_key", name: "AWS Secret Access Key", severity: .high, confidence: 80,
            regex: regex("\\b((?:[A-Za-z0-9+/]{40}))\\b"), captureGroup: 1, gate: .awsSecretContext,
            description: "AWS secret access key candidate (40-char base64 near AWS context).",
            cwe: "CWE-798", owasp: "M9", masvs: "STORAGE-14"),
        AuditSecretDef(id: "google_api_key", name: "Google API Key", severity: .high, confidence: 90,
            regex: regex("\\bAIza[0-9A-Za-z_-]{35}\\b"), captureGroup: 0, gate: .none,
            description: "Google API key in code. Restrict by referrer/bundle and rotate.",
            cwe: "CWE-798", owasp: "M9", masvs: "STORAGE-14"),
        AuditSecretDef(id: "google_oauth_token", name: "Google OAuth Access Token", severity: .high, confidence: 90,
            regex: regex("\\bya29\\.[0-9A-Za-z\\-_]+\\b"), captureGroup: 0, gate: .none,
            description: "Google OAuth access token detected.",
            cwe: "CWE-798", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "firebase_url", name: "Firebase Database URL", severity: .warning, confidence: 85,
            regex: regex("\\bhttps?://[a-zA-Z0-9-]+\\.(?:firebaseio\\.com|firebasedatabase\\.app)[^\\s\"'<>]*", caseInsensitive: true), captureGroup: 0, gate: .none,
            description: "Firebase database URL found. Verify security rules.",
            cwe: "CWE-200", owasp: "M1", masvs: "STORAGE-12"),
        AuditSecretDef(id: "github_token", name: "GitHub Personal Access Token", severity: .high, confidence: 95,
            regex: regex("\\b(gh[pousr]_[A-Za-z0-9]{36,255})\\b"), captureGroup: 1, gate: .none,
            description: "GitHub PAT found. Revoke and rotate.",
            cwe: "CWE-798", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "slack_token", name: "Slack Token", severity: .high, confidence: 90,
            regex: regex("\\b(xox[abprs]-[A-Za-z0-9-]{10,})\\b"), captureGroup: 1, gate: .none,
            description: "Slack token found.",
            cwe: "CWE-798", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "slack_webhook", name: "Slack Webhook URL", severity: .high, confidence: 95,
            regex: regex("\\bhttps://hooks\\.slack\\.com/services/T[A-Z0-9]+/B[A-Z0-9]+/[A-Za-z0-9]+\\b"), captureGroup: 0, gate: .none,
            description: "Slack webhook URL embedded.",
            cwe: "CWE-200", owasp: "M1", masvs: ""),
        AuditSecretDef(id: "stripe_secret", name: "Stripe Secret Key", severity: .high, confidence: 95,
            regex: regex("\\b(sk_(?:test|live)_[0-9A-Za-z]{16,99})\\b"), captureGroup: 1, gate: .none,
            description: "Stripe secret/restricted key. Never ship secret keys to clients.",
            cwe: "CWE-798", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "stripe_publishable", name: "Stripe Publishable Key", severity: .info, confidence: 95,
            regex: regex("\\b(pk_(?:test|live)_[0-9A-Za-z]{16,99})\\b"), captureGroup: 1, gate: .none,
            description: "Stripe publishable key (safe to expose, but tag for tracking).",
            cwe: "", owasp: "", masvs: ""),
        AuditSecretDef(id: "twilio_sid", name: "Twilio Account SID", severity: .warning, confidence: 80,
            regex: regex("\\b(AC[a-f0-9]{32})\\b"), captureGroup: 1, gate: .none,
            description: "Twilio account SID (low risk alone but tag for rotation review).",
            cwe: "CWE-200", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "twilio_auth_token", name: "Twilio Auth Token", severity: .high, confidence: 70,
            regex: regex("\\b([a-f0-9]{32})\\b"), captureGroup: 1, gate: .twilioTokenContext,
            description: "Twilio auth token candidate.",
            cwe: "CWE-798", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "sendgrid_api", name: "SendGrid API Key", severity: .high, confidence: 95,
            regex: regex("\\b(SG\\.[A-Za-z0-9_-]{22}\\.[A-Za-z0-9_-]{43})\\b"), captureGroup: 1, gate: .none,
            description: "SendGrid API key.",
            cwe: "CWE-798", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "mailgun_api", name: "Mailgun API Key", severity: .high, confidence: 90,
            regex: regex("\\b(key-[a-f0-9]{32})\\b"), captureGroup: 1, gate: .none,
            description: "Mailgun API key.",
            cwe: "CWE-798", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "square_token", name: "Square Access Token", severity: .high, confidence: 90,
            regex: regex("\\b(sq0(?:atp|csp)-[A-Za-z0-9_-]{22,43})\\b"), captureGroup: 1, gate: .none,
            description: "Square access token.",
            cwe: "CWE-798", owasp: "", masvs: ""),
        AuditSecretDef(id: "paypal_token", name: "PayPal/Braintree Token", severity: .high, confidence: 95,
            regex: regex("\\baccess_token\\$(?:production|sandbox)\\$[a-z0-9]{16}\\$[a-f0-9]{32}\\b", caseInsensitive: true), captureGroup: 0, gate: .none,
            description: "PayPal/Braintree access token.",
            cwe: "CWE-798", owasp: "", masvs: ""),
        AuditSecretDef(id: "private_key_pem", name: "Private Key (PEM)", severity: .high, confidence: 99,
            regex: regex("-----BEGIN (?:RSA|DSA|EC|OPENSSH|PGP|ENCRYPTED|ANY)?\\s*PRIVATE KEY-----"), captureGroup: 0, gate: .none,
            description: "PEM-encoded private key embedded in the bundle.",
            cwe: "CWE-321", owasp: "M9", masvs: ""),
        AuditSecretDef(id: "pkcs12_marker", name: "PKCS12 / .p12 / .pfx Reference", severity: .warning, confidence: 60,
            regex: regex("\\b(?:\\.p12|\\.pfx|PKCS12)\\b"), captureGroup: 0, gate: .none,
            description: "PKCS#12 reference (may indicate embedded cert+key). Verify the .p12 is protected.",
            cwe: "CWE-321", owasp: "", masvs: ""),
        AuditSecretDef(id: "jwt_token", name: "JWT Token", severity: .warning, confidence: 80,
            regex: regex("\\beyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\b"), captureGroup: 0, gate: .none,
            description: "JWT token detected in code or strings. Verify it is not a long-lived secret.",
            cwe: "CWE-798", owasp: "", masvs: ""),
        AuditSecretDef(id: "generic_bearer", name: "Bearer Token Header", severity: .high, confidence: 75,
            regex: regex("Authorization\\s*:\\s*Bearer\\s+([A-Za-z0-9._\\-]{20,})"), captureGroup: 1, gate: .none,
            description: "Hardcoded Bearer authorization header.",
            cwe: "CWE-798", owasp: "", masvs: ""),
        AuditSecretDef(id: "basic_auth_url", name: "Basic Auth in URL", severity: .high, confidence: 90,
            regex: regex("\\b(?:https?|ftp)://[^\\s:@/]+:[^\\s@/]+@[^\\s'\"]+"), captureGroup: 0, gate: .none,
            description: "URL contains embedded credentials (user:pass@host).",
            cwe: "CWE-522", owasp: "", masvs: ""),
        AuditSecretDef(id: "high_entropy_assigned_secret", name: "High-Entropy Hardcoded Secret", severity: .high, confidence: 70,
            regex: regex("(?:secret|api[_-]?key|api[_-]?secret|access[_-]?token|client[_-]?secret|auth[_-]?token|private[_-]?key|encryption[_-]?key)\\s*[:=]\\s*[\"']([A-Za-z0-9+/=_\\-.]{16,})[\"']", caseInsensitive: true), captureGroup: 1, gate: .assignedHighEntropy,
            description: "A high-entropy string is assigned to a \"secret\"-like key.",
            cwe: "CWE-798", owasp: "M9", masvs: "STORAGE-14")
    ]

    static let permissionKeys: [(key: String, label: String)] = [
        ("NSCameraUsageDescription", "Camera"),
        ("NSMicrophoneUsageDescription", "Microphone"),
        ("NSPhotoLibraryUsageDescription", "Photo Library"),
        ("NSPhotoLibraryAddUsageDescription", "Photo Library (Add)"),
        ("NSLocationWhenInUseUsageDescription", "Location (When In Use)"),
        ("NSLocationAlwaysUsageDescription", "Location (Always)"),
        ("NSLocationAlwaysAndWhenInUseUsageDescription", "Location (Always & When In Use)"),
        ("NSContactsUsageDescription", "Contacts"),
        ("NSCalendarsUsageDescription", "Calendar"),
        ("NSRemindersUsageDescription", "Reminders"),
        ("NSBluetoothAlwaysUsageDescription", "Bluetooth"),
        ("NSBluetoothPeripheralUsageDescription", "Bluetooth (Legacy)"),
        ("NSFaceIDUsageDescription", "Face ID"),
        ("NSMotionUsageDescription", "Motion"),
        ("NSHealthShareUsageDescription", "Health (Share)"),
        ("NSHealthUpdateUsageDescription", "Health (Update)"),
        ("NSHomeKitUsageDescription", "HomeKit"),
        ("NSSpeechRecognitionUsageDescription", "Speech Recognition"),
        ("NSAppleMusicUsageDescription", "Apple Music"),
        ("NSSiriUsageDescription", "Siri"),
        ("NSUserTrackingUsageDescription", "App Tracking (IDFA)"),
        ("NSNearbyInteractionUsageDescription", "Nearby Interaction"),
        ("NSLocalNetworkUsageDescription", "Local Network"),
        ("NFCReaderUsageDescription", "NFC")
    ]

    static let textExtensions: Set<String> = [
        "m", "mm", "h", "c", "cpp", "swift",
        "js", "json", "xml", "plist", "strings", "stringsdict",
        "html", "css", "yaml", "yml", "config", "conf", "ini",
        "txt", "csv", "log", "mobileconfig"
    ]

    static let databaseExtensions: Set<String> = ["sqlite", "sqlite3", "db", "db-wal", "db-shm"]
    static let certificateExtensions: Set<String> = ["cer", "crt", "pem", "der", "p12", "mobileprovision"]
}

enum AuditEntropy {
    static func shannonEntropy(_ value: String) -> Double {
        guard !value.isEmpty else { return 0 }
        var freq: [Character: Int] = [:]
        for ch in value {
            freq[ch, default: 0] += 1
        }
        let len = Double(value.count)
        var h = 0.0
        for count in freq.values {
            let p = Double(count) / len
            h -= p * log2(p)
        }
        return h
    }

    private static let commonWords: Set<String> = [
        "placeholder", "example", "lorem", "ipsum", "test", "testing", "demo", "sample",
        "password", "passw0rd", "changeme", "default", "admin", "username", "guest",
        "unknown", "null", "undefined", "foobar", "foo", "bar", "true", "false",
        "yes", "no", "enabled", "disabled", "required", "optional", "localhost",
        "apikey", "token", "secret", "key", "auth", "authorization", "bearer",
        "email", "phone", "name", "value", "data", "string"
    ]

    static func looksLikePlaceholder(_ value: String) -> Bool {
        let s = value.lowercased()
        if s.count < 4 { return true }
        if s.allSatisfy({ $0 == "x" }) || s.allSatisfy({ $0 == "*" }) || s.allSatisfy({ $0 == "." }) { return true }
        if s.hasPrefix("test") || s.hasPrefix("demo") || s.hasPrefix("example") || s.hasPrefix("sample") || s.hasPrefix("placeholder") || s.hasPrefix("todo") { return true }
        if s.range(of: "^your[_-]?(api|secret|token|key|password)", options: .regularExpression) != nil { return true }
        if s.range(of: "^<[a-z]+>$", options: .regularExpression) != nil { return true }
        if s.range(of: "^\\$\\{[a-z]+\\}$", options: [.regularExpression, .caseInsensitive]) != nil { return true }
        if commonWords.contains(s) { return true }
        return false
    }

    static func isHighEntropySecret(_ value: String, minEntropy: Double = 4.0, minBase64Entropy: Double = 4.5, minHexEntropy: Double = 3.0, minLength: Int = 16) -> Bool {
        guard value.count >= minLength else { return false }
        if looksLikePlaceholder(value) { return false }
        let chars = Array(value)
        if chars.count > 1, chars.allSatisfy({ $0 == chars[0] }) { return false }
        let entropy = shannonEntropy(value)
        let isHex = value.range(of: "^[0-9a-fA-F]+$", options: .regularExpression) != nil
        let isBase64 = value.range(of: "^[A-Za-z0-9+/=_-]+$", options: .regularExpression) != nil
        let threshold = isHex ? minHexEntropy : (isBase64 ? minBase64Entropy : minEntropy)
        return entropy >= threshold
    }

    static func computeConfidence(finding: AuditFinding) -> Int {
        var conf = 50
        if let entropy = finding.entropy {
            if entropy >= 5.0 {
                conf += 30
            } else if entropy >= 4.5 {
                conf += 20
            } else if entropy >= 4.0 {
                conf += 10
            } else if entropy < 3.0 {
                conf -= 20
            }
        }
        let path = finding.file.lowercased()
        if path.range(of: "test|fixture|mock|example|sample", options: .regularExpression) != nil {
            conf -= 25
        }
        if looksLikePlaceholder(finding.match) {
            conf = min(conf, 15)
        }
        return max(0, min(100, conf))
    }

    static func confidenceLabel(_ c: Int) -> String {
        if c >= 85 { return "high" }
        if c >= 60 { return "medium" }
        if c >= 30 { return "low" }
        return "noise"
    }
}
