import Foundation
import LowHangingFruitKit

/// Where Google Calendar's OAuth client id lives.
///
/// The id is **not a secret**: Google's installed-app flow has no client
/// secret (PKCE replaces it) and the id is visible in every authorization URL
/// the student's browser opens. The owner creates it in Google Cloud (an iOS
/// OAuth client for bundle id `com.lhf.lowhangingfruit`, the Calendar API
/// enabled, the `calendar.app.created` scope on the consent screen;
/// `docs/CALENDAR_SYNC.md` has the steps). This one is the iOS client
/// "Smooth iOS" in the Google Cloud project `smooth-518204`, created
/// 2026-12-19; the project is in "Testing", so only the test users listed on
/// its Audience page can connect. A placeholder id is refused by
/// `GoogleCalendarOAuth.Config.isUsable`, so no sign-in can start against a
/// nonsense id.
enum GoogleCalendarConfig {
    static let clientID = "1062137742552-so4i8heq8rmlffg8ho0g523e2uvu00m5.apps.googleusercontent.com"

    static var oauth: GoogleCalendarOAuth.Config { .init(clientID: clientID) }

    /// Whether the Google row may be drawn and a sign-in started: the flag
    /// and a usable client id, both.
    static var isReady: Bool { FeatureFlags.googleCalendar && oauth.isUsable }
}
