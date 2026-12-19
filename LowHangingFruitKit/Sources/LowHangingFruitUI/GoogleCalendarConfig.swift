import Foundation
import LowHangingFruitKit

/// Where Google Calendar's OAuth client id lives.
///
/// The id is **not a secret**: Google's installed-app flow has no client
/// secret (PKCE replaces it) and the id is visible in every authorization URL
/// the student's browser opens. The owner creates it in Google Cloud (an iOS
/// OAuth client for bundle id `com.lhf.lowhangingfruit`, the Calendar API
/// enabled, the `calendar.app.created` scope on the consent screen;
/// `docs/CALENDAR_SYNC.md` has the steps) and pastes it here. Until then it
/// is a placeholder that `GoogleCalendarOAuth.Config.isUsable` refuses, so
/// even with `FeatureFlags.googleCalendar` flipped early no sign-in can start
/// against a nonsense id.
enum GoogleCalendarConfig {
    static let clientID = "REPLACE-WITH-CLIENT-ID.apps.googleusercontent.com"

    static var oauth: GoogleCalendarOAuth.Config { .init(clientID: clientID) }

    /// Whether the Google row may be drawn and a sign-in started: the flag
    /// and a usable client id, both.
    static var isReady: Bool { FeatureFlags.googleCalendar && oauth.isUsable }
}
