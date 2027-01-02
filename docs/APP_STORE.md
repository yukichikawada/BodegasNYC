# App Store Connect: the listing, field by field

Everything App Store Connect asks for before the first submission, with the
text to paste. `docs/RELEASE.md` says when to do each step; this file says
what to type. Keep it in step with the app: when the name, the data the app
collects, or the permissions change, change the matching field here and in
App Store Connect.

Character limits are App Store Connect's. Counts below were checked with
`wc -m` on 2026-11-03.

## 1. New app record (App Store Connect → My Apps → +)

| Field | Value |
| --- | --- |
| Platforms | iOS |
| Name | `My Bodegas` (10 of 30). Store names are unique; a search of the US store on 2026-11-03 found "My Bodega" (La Bodega Ltd) but no "My Bodegas". App Store Connect is the only authority: if it rejects the name, fall back to `My Bodegas: NYC Corner Stores` (29). |
| Primary language | English (U.S.) |
| Bundle ID | `Yukichi.BodegasNYC` (pick from the list; it is registered with Sign in with Apple, team `3BAMVTHBKF`) |
| SKU | `bodegasnyc-ios` (never shown to users, cannot change later) |
| User access | Full Access |

Before this step, in Certificates, Identifiers & Profiles → Identifiers →
BodegasNYC → Capabilities, confirm **Sign in with Apple** is checked. It must
be, since the key `R8XB2FQA54` and the device sign-in already work, but the
record will not pass review without it.

## 2. App Information

| Field | Value |
| --- | --- |
| Subtitle | `NYC corner stores, mapped` (25 of 30) |
| Primary category | Food & Drink |
| Secondary category | Travel |
| Content rights | **Yes**, the app contains third-party content (user photos and reviews), and you have the rights or permission to use it. The privacy policy and the in-app flow make posted content public; the standard Apple EULA covers the license. |
| Age rating | Fill the questionnaire (section 3). |
| License agreement | Apple's standard EULA (leave the custom one blank). |
| Privacy Policy URL | `https://yukichikawada.github.io/BodegasNYC/privacy/` |
| Privacy Choices URL | leave blank |

## 3. Age rating questionnaire

Apple replaced the old tiers in 2025 with 4+, 9+, 13+, 16+ and 18+, and
in July 2026 added questions about user-generated content surfaced in
feeds. Answer **No** to everything except the rows below. Expect the result
to be **13+** because of user-generated content; accept it, do not override
down.

| Question | Answer | Why |
| --- | --- | --- |
| User-generated content | **Yes** | Photos, reviews, added bodegas and flags are posted by users and visible to everyone. |
| Does the app show user-generated content in a feed or recommend it | **No** (if asked) | Content is attached to a place on a map and to that place's detail screen; there is no feed and no ranking of people. |
| Does the app let users share their location with others | **Yes** (since 1.1.0, set 2026-11-25; the rating stayed 13+) | Share a Walk (#177) lets a user send a picture and a link of streets they walked, and Export History (#180) hands the whole walk history, as a file, to the system share sheet. Nothing is shared live and nothing goes to our servers: the nearby query sends coordinates and does not store them. |
| Messaging, chat, user profiles | **No** | There is no messaging and no public profile. |
| Gambling, contests | **No** | "Lotto" is a data point about the store, not a feature. |
| Alcohol, tobacco | **No** (reference only) | "Beer" and "Cigarettes" are yes/no facts about a store, with no sale, promotion or imagery. If the questionnaire offers "infrequent/mild references", pick that over "none". |
| Unrestricted web access, medical, violence, horror, mature themes, parental controls | **No** | |

Guideline 1.2 (user-generated content) is what App Review checks against
this answer. The app has: a report path (Flag an Issue on every bodega,
review and photo, `BodegasNYC/Views/FlagIssueView.swift`), automatic
filtering (three flags hide the item, `trg_flags_auto_hide`), and published
contact information (the privacy page lists the owner's email). The one
1.2 item it does **not** have is a way for a user to block another user. A
reviewer may or may not ask for it; if they do, the answer is a "hide
everything from this author" toggle, tracked as a follow-up when it comes.

## 4. Pricing and Availability

| Field | Value |
| --- | --- |
| Price | Free (USD 0, tier "Free") |
| Availability | United States only (owner's decision 2026-11-05, set in App Store Connect under Pricing and Availability → App Availability → Manage → Manage Availability; the "future countries or regions" box at the bottom of the list left unchecked). The record was first saved as all 175 regions on 2026-11-03. The data is NYC-only; widening later is the same dialog. |
| Pre-order | No |
| Apple Silicon Macs, Apple Vision Pro | Both "Make this app available" boxes unchecked (iPhone-only app, untested on either; one checkbox each to turn on later). |
| Tax category | leave the default (free app, no agreements beyond the free-apps one) |

## 5. App Privacy

Source of truth: `BodegasNYC/PrivacyInfo.xcprivacy`. "Do you or your
third-party partners collect data from this app?" → **Yes**. Then one row
per data type. For every type: tracking **No**. "Linked" means linked to
the user's identity.

| App Store Connect category → type | Collected | Linked | Purposes |
| --- | --- | --- | --- |
| Location → Precise Location | Yes | No | App Functionality |
| Contact Info → Email Address | Yes | Yes | App Functionality |
| Identifiers → User ID | Yes | Yes | App Functionality |
| User Content → Photos or Videos | Yes | Yes | App Functionality |
| User Content → Other User Content | Yes | Yes | App Functionality |
| Diagnostics → Crash Data | Yes | Yes | App Functionality |
| Diagnostics → Performance Data | Yes | Yes | App Functionality |
| Diagnostics → Other Diagnostic Data | Yes | Yes | App Functionality |
| Usage Data → Product Interaction | Yes | Yes | Analytics |
| Usage Data → Other Usage Data | Yes | Yes | Analytics |

Everything else (Name, Phone, Contacts, Health, Financial, Browsing or Search
History, Purchases, Sensitive Info, Coarse Location, Device ID, Advertising
Data, Audio) → not collected. Tracking → **No, we do not track**. Streets
Walked and Motion data stay on the device and are not "collected" in
Apple's sense; a picture of a walk the user shares through the system share
sheet (#177) goes where the user sends it and never to our servers, so it
is not collected either.

Diagnostics and usage are linked because a signed-in user's Sentry and
PostHog events carry their user id (#147). If the answers change, change the
manifest first, then this table, then App Store Connect.

## 6. Version 1.0 page

### Screenshots

The app is iPhone only, so App Store Connect wants one iPhone set. Upload
the **6.9" set** (1320 × 2868) and let App Store Connect scale it down; add
a 6.5" set only if the scaled frames look wrong. Source: the dark set under
`~/.gstack/projects/yukichikawada-BodegasNYC/app-store-screenshots-6.9/dark/`
(#138; owner sign-off pending), or the framed marketing versions from the
same shots once the marketing session delivers them. Order, first frame is
the one most people see:

1. `02-map-pins.png` — the map, the poster shot
2. `06-detail.png` — bodega detail, photos and the glowing pin
3. `03-filters.png` — Filters, cat on
4. `04-streets-walked.png` — the cyan trail
5. `05-your-blocks.png` — Your Blocks
6. `01-onboarding.png` — onboarding page 1

Up to ten frames; six is plenty. App preview video: skip for 1.0.

### Text

**Promotional text** (can change without a new build; 157 of 170):

> Every bodega in New York on one map, with the things a business listing never tells you: the cat, the hot food, the beer, the lotto, the ATM, the real hours.

**What's New** (4000 max; the text for 1.2.0, pasted when its build is
attached; `docs/RELEASE.md` step 8):

> Bathroom: the seventh thing to know before you walk in. Filter the map for bodegas with one, and add it when you add or edit a bodega. Bodegas with a bathroom get a pink pin.
>
> Export and Import History: save your whole walk history to a file, and bring it back on a new phone.
>
> Your Walks now shows the blocks you covered each day as bars.
>
> Miles in Your Walks now count walking on streets, so past days read a little lower. Blocks haven't changed.

(#192 DS2: the one-time drop in past miles is announced here, not in the app.)

**What's New for 1.3.0** (#213, #220, #221; pasted when its build is attached,
`docs/RELEASE.md` step 8):

> Rewind: a new button in the map's corner takes your Streets Walked back day by day, so you can watch the map fill in.
>
> Recap: a new tab in Your Walks plays each month's walks back on the map and saves them as a video to share. When a month ends, a card on the map offers its recap.
>
> A simpler map. Search moved into Filters: type a name or an address and tap a result to fly to it. The list view is gone.
>
> Also in the map's corner: Locate Me, and your Streets Walked progress for the borough in view. Tap it for Your Blocks, or to start recording.
>
> Your Walks is one tap on the calendar in the top bar. Recording, Export and Import History, and your account are under Settings, the gear.
>
> The blocks toggle is now called Show Blocks.

**What's New for 1.4.0** (#249, #251 and #252 ship together: Lancaster's
walking and Los Angeles County's driving (engineering review E4), and the
San Francisco Bay Area (owner decision 2026-12-06); pasted when its build is
attached, `docs/RELEASE.md` step 8; 1,387 of 4000):

> Los Angeles County and the Bay Area. Streets Walked reaches past New York: in Los Angeles County and the San Francisco Bay Area it's called Your Streets, and it counts the streets you drive as well as the ones you walk. In Los Angeles County walks draw in blue, drives in gold, and a street you've done both ways in stripes.
>
> In Los Angeles County, Your Blocks shows the county and Lancaster, each block walked or driven counted once, and a Freeways list: the 5, the 405, the 101 and the rest, with the miles you've driven of each. Each direction counts.
>
> The Bay covers San Francisco, San Mateo, Santa Clara, Alameda and Contra Costa counties. Walks there draw in blue by day and pale iron at night, drives in the same gold, and a street you've done both ways in stripes. Your Blocks shows The Bay, San Francisco and Castro Valley, and a Freeways list: 101, 280, 880 and the rest.
>
> Walks and Drives, the calendar in both places, marks a day you drove with a gold dash and opens it on its map. Rewind, Recap and Share a Walk stay walks only for now.
>
> Drives count with Motion & Fitness on: it's how a drive is told from a walk. New York City still counts walking only.
>
> Walks you recorded in either place before this update count too.
>
> Outside New York City, distances to bodegas read in miles.
>
> Recording saves fewer points at driving speed, so long drives take less room on your phone.

What else changes for 1.4.0 (#251 PR D, #252 PR C):

- **Description:** the STREETS WALKED paragraph below gains the Los Angeles
  and Bay Area sentence ("In Los Angeles County and the Bay Area it's called
  Your Streets ..."). Nothing else in the description changes; it stays
  "Made for New York", since the bodegas are.
- **Promotional text:** unchanged (it is about the bodegas).
- **Keywords:** unchanged. "walk,streets,map" already cover the feature and
  the field is at 97 of 100; adding "los angeles", "san francisco" or "bay
  area" means dropping a borough. The owner's call; nothing here assumes it.
- **App Privacy:** unchanged. Drives are recorded and counted on the device
  like walks and are never sent to us, so they are not "collected" in
  Apple's sense; the purpose strings say what is recorded ("in some places
  drive", true in both regions), and so does the privacy policy from 1.4.0:
  its driving text, Los Angeles County and the Bay Area, waits on the branch
  `release-1-4-0-privacy-policy` and is merged on release day
  (`docs/RELEASE.md`, After approval; owner decision 2026-12-06).
- **App Review notes:** the Location paragraph below says drives in Los
  Angeles County and the San Francisco Bay Area, what Motion & Fitness tells
  apart, and where blocks count. Cupertino, where the simulator's built-in
  City Run and Freeway Drive run, is inside the Bay Area.
- **Screenshots:** none need retaking. All six frames (#219,
  `neon-awning-trail-1.3.0`) are New York City screens whose strings and
  colours do not change. Optional: one Los Angeles or Bay Area frame (the
  walked, driven and striped map, or Your Blocks with its Freeways list),
  owner's call.
- **Size:** the download grows by about 16 MB for the Bay Area's street file
  (`bay-area-streets.bin`, 15,958,807 bytes, bundled), on top of Los Angeles
  County's (`la-county-streets.bin`, 14,077,306 bytes, about 14 MB).

**What's New for 1.5.0** (#280 with #307 and #318, #313, and the fixes merged
since 1.4.0; pasted when its build is attached, `docs/RELEASE.md` step 8):

> Milestones. Your Blocks now keeps a record of what you've walked and driven: your firsts, your blocks and miles, your share of each borough or area, and the freeways you've finished. A new milestone drops onto the map as a medal. Tap it to open it, or flick it down to put it away. The big ones play a celebration when you tap, and you can share one as a picture.
>
> Milestone notifications. Get a milestone when it happens, while you're recording with the app in the background. They're off until you tap Notify Me on a milestone.
>
> Messages at the bottom of the map are now flicked down and away instead of closed with an x.
>
> Locate Me makes room when a tall message is up. Import History shows its whole preview before you add. Share a Walk's date buttons fit long dates. Deleting your account tells you when you need to sign in again first.

What else changes for 1.5.0:

- **Description:** the STREETS WALKED paragraph below gains one sentence
  ("Milestones mark your firsts and how far you've come, each with a
  medal."). Nothing else changes.
- **Promotional text, keywords:** unchanged.
- **App Privacy:** unchanged. Milestones are worked out on the device from
  the walk history; the notifications are local (no push, no token, no
  server); the recorder journal (#317) stays on the device and is sent
  nowhere (a walk itself leaves the phone only when its owner shares it).
  `PrivacyInfo.xcprivacy`, `Info.plist`, the entitlements, the Swift
  packages and `supabase/` are byte-identical to `v1.4.0-10`.
- **Privacy policy:** the recorder-journal sentence is already live (#320).
  The Milestones paragraph (worked out on the phone, local notifications, a
  picture with no map) waits on the branch `release-1-5-0-privacy-policy`
  and is merged on release day, as 1.4.0's was (`docs/RELEASE.md`, After
  approval).
- **App Review notes:** a Notifications paragraph below: local only, asked
  from Notify Me, never by itself.
- **Screenshots:** frame 5, Your Blocks, predates the Milestones section the
  sheet now has under its counts; the other five screens are unchanged.
  Retaking it is the owner's call. The Header and Search Results images show
  the map without a bottom message, so the missing x does not date them.

**What's New for 1.6.0** (#297 and #323; pasted when its build is attached,
`docs/RELEASE.md` step 8):

> Neighborhoods. Each of New York City's 197 residential neighborhoods now has milestones of its own: a quarter, half and three quarters of its blocks, then finished, at 95%. The new Neighborhoods screen, in Your Blocks, has a map of each borough you've walked in and a badge for each neighborhood you've started: its shape, with the streets you've walked drawn inside. Tap one to see how many blocks are left to the next.
>
> Milestones as badges. See All, in Your Blocks, now shows your milestones as badges instead of a list. A city, county or borough is its outline with your streets in it. A freeway is a marker that fills as you drive it. Distances are medals. Tap one of these to see each step, when you reached it, and what's left to the next.
>
> Walks and drives from before this update count: what you'd already reached is there when you open it.

What else changes for 1.6.0:

- **Description, promotional text, keywords:** unchanged. The Milestones
  sentence and the Your Blocks sentence in the description are still true.
- **App Privacy:** unchanged. Neighborhoods and the badges are worked out and
  drawn on the phone from the walk history, with outlines bundled in the app
  (`nyc-neighborhoods.bin` and `place-outlines.bin`, about 210 KB together).
  Telemetry says that a neighborhood milestone was earned and whether it was
  big or small, never which. `PrivacyInfo.xcprivacy`, `Info.plist`, the
  entitlements, the Swift packages and `supabase/` are unchanged since
  `v1.5.0-11`.
- **Privacy policy:** one addition, on the branch
  `release-1-6-0-privacy-policy`, merged on release day
  (`docs/RELEASE.md`, After approval): the shared picture of a neighborhood's
  milestone shows the neighborhood's outline where the others show the medal.
- **App Review notes:** the Notifications paragraph says where Notify Me is
  (the full-screen medal), now that milestones also have screens without it.
- **Screenshots:** none need retaking. No frame shows the Milestones section
  or the screens behind it.

**Description** (4000 max; this one is about 1,990):

> New York runs on bodegas, and the big map apps treat them as an afterthought: a pin, a wrong closing time, a photo of the awning. My Bodegas is a map of the city's corner stores built by the people who actually use them.
>
> FIND THE RIGHT ONE
> Every bodega carries the seven things you want to know before you walk in: is there a cat, is there hot food, do they sell beer, lotto, cigarettes, is there an ATM, and is there a bathroom. Filter the map to the ones that matter right now, then tap a pin for hours, photos, a rating and reviews.
>
> ADD WHAT'S MISSING
> Drop a pin or use your location to add a bodega. The app checks for duplicates before it saves. Sign in with Apple to add photos, write a review, or flag a listing that closed or changed. Photos are resized on your phone before upload, so no camera or location metadata leaves it.
>
> STREETS WALKED
> An optional layer that records the streets you walk, including with the app in the background, and lights them up on your own map. In New York City, Motion & Fitness filters out rides, so the cab home doesn't count. In Los Angeles County and the San Francisco Bay Area it's called Your Streets, and it counts the streets you drive too, freeways by route. Your Blocks shows what share of the city, and of each borough, you've covered. Your Walks, one tap away, is a calendar of the days you walked. Rewind takes the map back day by day, and Recap turns a month of walks into a video you can share. Milestones mark your firsts and how far you've come, each with a medal. The history stays on your phone unless you choose to share a walk. Off by default; tap the walking figure in the map's corner to start.
>
> MADE FOR NEW YORK
> Search by name or address, pins that cluster when you zoom out and label themselves at block level, directions to the door, and a map that reads at night as well as it does at noon.
>
> Browsing works without an account. No ads. Nothing is sold.
>
> Privacy policy: https://yukichikawada.github.io/BodegasNYC/privacy/

**Keywords** (100 max, comma-separated, no spaces after commas; do not
repeat words already in the name or subtitle; 97 of 100):

```
bodega,deli,new york,manhattan,brooklyn,queens,bronx,cat,hot food,beer,lotto,atm,walk,streets,map
```

| Field | Value |
| --- | --- |
| Support URL | `https://yukichikawada.github.io/BodegasNYC/` (live; lists the privacy page, the source and the PRD; add the contact email there if App Review asks for it on the support page itself) |
| Marketing URL | `https://github.com/yukichikawada/BodegasNYC` (optional) |
| Version | `1.0.0` (must match `MARKETING_VERSION`; the record was created as `1.0` on 2026-11-03 and is renamed to `1.0.0` before submission, an editable field while the version is unreleased) |
| Copyright | `2026 Yukichi Kawada` |
| Routing app coverage file | none |
| Build | attach after the first upload (#139) |
| Version release | Manually release this version (so the owner picks the day) |

### App Review Information

| Field | Value |
| --- | --- |
| Sign-in required | **Off**. Browsing works signed out; contributing uses Sign in with Apple, which works on the reviewer's device with their own Apple Account. |
| Demo account | none (the email/password sign-in is `#if DEBUG` and absent from the Release build) |
| Contact first/last name, phone, email | the owner's; App Review calls the number if a question needs an answer today. The phone number is required: without it App Store Connect drops the whole block (notes, contact, sign-in toggle) on Save and shows no error (the API returns 409 `contactPhone` required). |
| Attachment | none |

**Notes** (paste as one block):

> Browsing the map works without signing in. Adding bodegas, photos, reviews and flags uses Sign in with Apple only, so no demo account is needed; your own Apple Account works.
>
> Location: finding nearby bodegas uses When-In-Use location only. "Streets Walked" is an optional feature, off by default, started from its own button in the app (the walking figure in the map's bottom-trailing corner; Start and Stop Recording are also under Settings, the gear in the map's top bar). It records the streets the user walks, and in Los Angeles County and the San Francisco Bay Area the streets and freeways they drive, so they can see them highlighted on their own map, and it is the only thing that asks for Always location and uses the background `location` mode. The walk history stays on the device and is never uploaded. Export History (under Settings, the gear) hands the whole history, as a file, to the system share sheet, and Import History, beside it, reads such a file back; neither sends anything to our servers. A user can share a picture of a walk through the system share sheet; nothing is sent to our servers. The share also carries a link that holds the same walk and opens it in the app on another iPhone; the link is not stored anywhere on our side. The monthly Recap video is made on the device and handed to the system share sheet the same way; the add-only Photos key is there only so the share sheet can offer Save Video and Save Image, and the app never reads the photo library. To try it: on the map, tap the walking-figure button in the bottom corner → Start Recording, grant Always, walk, or on a simulator play a GPX route that moves along streets in New York City, Los Angeles County or the San Francisco Bay Area (a single fixed location never fills in a block; the built-in City Run and Freeway Drive are in Cupertino, which is inside the Bay Area, so only their legs at walking pace count, as walks), then reopen the app. Motion & Fitness is used only to tell walking from driving and cycling; a drive counts only when it says driving, so a simulator, which has no motion data, shows walks only.
>
> Notifications: optional and local only. Milestones are a record, in Your Blocks, of what the user has walked and driven, and the app can notify the user when one is reached while it records in the background. The system prompt appears only after the user taps Notify Me under a milestone's full-screen medal (or, if they passed that row by, Milestone Notifications under Settings, the gear); the app never asks by itself. Nothing is sent from a server: there is no push and no remote-notification entitlement.
>
> User-generated content: every bodega, review and photo has a "Flag an Issue" action. Three flags hide the item automatically, and the owner reviews flags. The privacy policy (linked in the app's Settings menu, the gear, and in the listing) carries the contact email. Account deletion is in the app: Settings (the gear) → Your Account → Delete Account. It removes the account, its data and the Sign in with Apple grant.
>
> Analytics: crash reports (Sentry) and product analytics (PostHog) are on by default and can be turned off in the Settings menu (the gear) under Share Usage and Diagnostics. Neither is used for tracking or advertising.

## 7. Agreements and regulations

Digital Services Act: App Store Connect shows a banner until the account's
trader status is provided (App Information → App Store Regulations & Permits →
Digital Services Act → Set Up; non-trader is the answer for a free app with no
business behind it). Apple asks for the declaration even for apps not
distributed in the EU, so it is still answered once; with availability set to
the United States only, the EU consumer notice never shows and there is no EU
store to be removed from.


Free app: the Apple Developer Program License Agreement and the free-apps
schedule must be accepted under Business → Agreements. No banking or tax
forms until the app charges money.

## Status

Filled in and verified on 2026-11-03 (app id 6830464647): sections 1 to 6,
including the published App Privacy answers and the App Review block. 1.0.0
went live on 2026-11-06.

1.1.0 (build 4) was submitted on 2026-11-25 through the App Store Connect
API, set to release automatically on approval. Its page differs from the
text above in one place: the description says "six things" and has no
bathroom, because Bathroom (#194) is not in build 4. Paste the "seven
things" paragraph with the release that carries it. What's New for 1.1.0:

> Your Walks: a calendar of every day you've walked, a map of each day, and a Progress chart of the blocks you've covered over time.
>
> Share a Walk: send a picture of a day or a range of days, with a link that opens the walk in My Bodegas on another iPhone.
>
> The map now tilts when you zoom in to block level, and your whole walk history is drawn on it.

1.2.0 (build 7, tag `v1.2.0-7`) was submitted on 2026-11-30 through the same
API with the 1.2.0 What's New text above, the "seven things" description and the
App Review notes as they read at `3135d52` (before #213 PR 3 rewrote the
description and the notes for 1.3.0: no list, search in Filters, the floating
buttons, the calendar and the gear). It is set to manual release: once Apple
approves it, release it from App Store Connect (or switch the version to
automatic release while it waits).

1.3.0 (build 8, tag `v1.3.0-8`) was submitted on 2026-12-04 through the same
API, set to release automatically on approval, with the 1.3.0 What's New
text, the description and the App Review notes as they read at `fdda819`
(before #251 PR D added Los Angeles County to both). Its
screenshots are the six retaken frames from #219 (1206 x 2622, the
`neon-awning-trail-1.3.0` set), replacing the 1.2.0 ones through the API
(`appScreenshotSets` / `appScreenshots`). That submission left the Header
and Search Results creative assets as they were, so both still showed the
Map/List switch and the old top bar. The same day (17:46 UTC) the submission
was cancelled, both were replaced with the `neon-awning-trail-1.3.0` files
(`creative-assets/header-21x9-3840x1646.png`,
`creative-assets/search-results-3x2-3840x2560.png`), and 1.3.0 was
resubmitted at 17:47 UTC with the same build, text, screenshots and
automatic release. App Store Connect refuses a placement change while a
version waits for review, so the cancel was required (`docs/RELEASE.md`
step 8 has the calls).

1.5.0 (build 11, tag `v1.5.0-11`) was submitted on 2026-12-26 (16:26 UTC)
through the same API, set to release automatically on approval, with the
1.5.0 What's New text, the description and the App Review notes as they read
at `6cf3d56`. Keywords, promotional text and the six screenshots carried
over unchanged.
It was approved and went live on 2026-12-27 (the App Store gives 15:41 UTC
as the release time). The privacy policy's Milestones paragraph was
published the same day.

## How it was filled

App Store Connect has no API for creating the app record, the App Privacy
answers or the age rating, so the record is created by hand. Two ways to do
the rest:

- **By hand**, from this file, in one sitting (about 30 minutes).
- **Assisted**: sign in to App Store Connect in Chrome and let the Claude
  Code session drive the browser from this file, confirming each page before
  it saves. Or create an App Store Connect API key (Users and Access → Keys,
  role App Manager), store the `.p8` under `~/.config/bodegasnyc/`, and
  version metadata and screenshots can be pushed through the API; the record,
  privacy answers and age rating still need the browser.

Then #136 (the icon) and #139 (archive, TestFlight, submit) close out the
launch.
