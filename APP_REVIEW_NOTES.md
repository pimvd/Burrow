<!-- App Store Connect caps App Review Information → Notes at 4000 characters.
     Everything below the heading is pasted into that field — keep it under the cap. -->

# App Review Notes — Burrow

Version 1.2: new monetization. An annual subscription (14-day free trial) and a lifetime purchase now unlock everything; the free tier stays.

Burrow is a media player for young children that plays only what a parent puts into it. A parent creates "tiles" — each is one playlist, music or video — and fills them with audio/video files from the device, Apple Music songs, or YouTube links. The child sees only those tiles: no search, no browsing, no recommendations, no way to reach anything the parent did not add. There is no account or sign-in, so no demo account applies. Localized in English, German, Spanish, French and Dutch.

Reaching the parent area:
- Tap the person icon in the top-left of the child screen, then the gear icon.
- A parental gate asks for a year of birth. Enter any year that makes the person an adult (for example 1990). This guards all settings, statistics, and the purchase.

In-app purchases (all StoreKit 2, verified on device, no server; all purchase UI is behind the parental gate):
- `com.pvd.burrow.yearly` (Burrow Annual), **auto-renewable subscription**, €7.99/year, 14-day free introductory offer for new subscribers.
- `com.pvd.burrow.pro` (Burrow Lifetime), **non-consumable**, €19.99. Sold as "Burrow Full" up to 1.1; earlier buyers keep everything.
- `com.pvd.burrow.trial`, the free 14-day trial item of 1.1: removed from sale, only read so running trials end on their own date.
- Free: one profile, five tiles per profile, three items per playlist, two games. Paid: unlimited, 50 items per playlist, all nine games.
- Paywall: hit any limit (e.g. a second profile) or Parent settings → Unlock Burrow. It shows both plans with their StoreKit prices, renewal terms, Restore Purchases, Manage Subscription, Privacy Policy and Terms of Use (Apple's standard EULA).

Content and third-party playback:
- **YouTube:** added only by the parent: a pasted link, or picked in the YouTube browser in the parent area (behind the gate; it cannot leave YouTube). Played through YouTube's embedded player. The child cannot search, browse, or follow links out; the embed is overlaid so taps cannot reach YouTube's own controls. In a music tile only the sound plays.
- **Apple Music:** requires the parent's own subscription. Its permission prompt appears only when an Apple Music item is added, not at launch.
- Because YouTube is involved, the app is **not** submitted under the Kids Category and is not marked "Made for Kids".
- The app tells the parent, where YouTube items are added and on the purchase screen, that YouTube playback works only as long as YouTube allows it, and that unlocking lifts Burrow's own limits, not a payment for YouTube or Apple Music.

Permissions and privacy:
- No data collected: no analytics, ads, tracking, ATT prompt, or account. We run no server.
- Profiles, tiles, playlists and statistics sync through the user's **own** private CloudKit database (`iCloud.com.pvd.burrow`). The developer has no access.
- Media the parent adds stays in the app's own storage on the device.
- Local notifications only, for an optional monthly backup reminder the parent turns on.
- After a week of use the parent area may show Apple's rating request (never on the child side).
- Privacy policy: `vandijkcloud.nl/Burrow/privacy.html`

Suggested reviewer flow:
1. On first launch, create a child profile, then open a tab.
2. Parent area: person icon → gear → gate (any adult birth year).
3. Tiles → add a tile → add an item: a local file, a YouTube link, or Search YouTube.
4. On the child side, tap the tile to play. Closing the player keeps music going with a bar to stop it; video stops.
5. Games: nine calm games, two free.
6. Trigger the paywall: Profiles → add a second profile.
7. Start the annual free trial, or buy lifetime, and confirm the limits lift.
8. Export and import: create a backup — a zip through the share sheet.

Support: `pim@vandijkcloud.nl`. Happy to clarify in the Resolution Center.
