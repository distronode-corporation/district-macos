# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions
are the app's version (`MARKETING_VERSION` in `project.yml`), the same on the Mac App
Store and the direct download.

⚠️ A version's `## [x.y]` section is its App Store release notes, word for word:
`scripts/asc_release.py` sends that section and nothing else (never `[Unreleased]`, never
the development history), and refuses one over 4000 characters. Write it for App Store
readers: what changed for them, with no Sparkle, direct-download or build details. Detail
for this repository goes under `[Unreleased]` until the version is on sale, then under
`## <version> in detail` below the version's section, which the lane never reads, or in the
history below. App Store Connect takes no release notes for a platform's first version, so
1.0's section is checked but not sent.

## [Unreleased]

What main holds since 3.4.1, in detail. When a version is released, its `## [x.y]` section
is the App Store What's New, which the release lane sends verbatim, and these entries move
to a `## x.y in detail` section under it, as earlier releases' entries have.

### Known limits

- Dial: a whole number typed without its trunk prefix may lose a leading digit when that digit
  equals the trunk prefix (Russia's `800 555 35 35` typed without its `8`). Only Belarus, the UK
  and Lithuania check a prefix against libphonenumber's number patterns; modelling every
  country's pattern is left out. The line under the field shows the whole number before Call.

## [3.4.1] - 2027-01-02

Fixes for messages, bookings, phone numbers, Desk, contacts and calls.

- Inbox: a message you send again because no answer came goes out only once. If it may already
  have been sent, the app says so and asks before it sends another.
- Inbox: closing the new message form keeps what you wrote.
- Desk: a reply or a new ticket that you send again after a failure is recognized as the same
  one, so it is not posted twice. What you wrote stays until it is saved.
- Desk: a ticket's subject can have up to 200 characters, and the form says so when it is
  longer.
- Contacts: renaming a contact changes only its name and keeps what was changed on the web in
  the meantime.
- A call keeps ringing, and a call you are answering goes on, when the app could not check your
  sign-in for a moment.
- Rescheduling a booking always shows the free times of the day you picked. Picking a second day
  quickly could show the first day's times, and the booking then moved to that day.
- Working hours: when your hours cannot be loaded, the app says so and offers Try again. It no
  longer shows an empty week that you could save.
- Phone numbers: the result of an action shows only on the number it belongs to, and a number
  you released leaves the list.
- The persona preview asks for your microphone before the call starts, so a first preview
  answers with your business's hours and services. A preview you close while it is starting
  stays closed.
- Calls reconnect sooner after your network drops.

If you come from 3.3.0, this version also brings what 3.4.0 added: setup, two-step verification
and account deletion in the app, and more fixes.

## 3.4.1 in detail

What 3.4.1 shipped, for this repository. Not release notes: the lane reads only the
`[3.4.1]` section above, and the Mac App Store takes `release-notes/<locale>/3.4.1-mas.txt`:
3.4.0 was there and was never a direct download.

### Changed

- LiveKit `exactVersion` 2.21.0 (from 2.17.0), the same pin as district-ios (#174). It brings
  WebRTC 150.7871.10 and moves LiveKit's FFI binary to `livekit-ffi-xcframework` 0.13.4. The API
  this app calls is unchanged; the room now opens one peer connection by default (falling back
  to two), reconnects sooner after a network loss, and fixes data messages lost at join. Rooms
  already used `encryptionOptions`, so nothing changes in how they are encrypted.
- DistrictCore `exactVersion` 9.3.1 (from 9.0.1). A sign-out after a refused token store write
  revokes the live session instead of the spent one on disk, and a login over such a session
  revokes it; the contract fixtures add the Claudia voice option; the server's error messages
  add 33, in English and French: 24 for hosted mail, one for a sending domain set up for hosted
  mail, four for a carrier registration, and four more, and three say what to do next; in French,
  a workflow step that was not sent because of the do-not-contact list says so in a full sentence;
  a list that asks for more rows twice at the same moment no longer skips a page; a telemetry
  socket that breaks is closed before the connection tries again; a path id that is exactly `.`
  or `..` is refused before any request is sent;
  swift-crypto 5.4.0 (from 5.1.2) comes through the core's exact pin. swift-asn1 stays 1.7.3,
  which 9.3.1's `Package.resolved` records too. After an account deletion the app now clears the session
  with the core's local-only `forgetDeletedAccount()`, which sends no revoke and leaves an
  earlier sign-out's pending revoke in place, instead of `forget()`.
  With 9.2.2, a token request or a login waits for a core sign-out that has started. If the
  app ends after that sign-out recorded its revoke, the next launch removes the old session
  from the device, keeps the recorded revoke, and retries it. A quit during
  a sign-out can take up to 5 seconds.

### Fixed

- Inbox: a reply, a new message and a WhatsApp template carry an idempotency key, and the same message
  sent again after a lost answer carries the same one, so the service answers with the first. Other
  words, an emptied box and whatever follows a send that succeeded get a new key. When the service
  cannot tell whether a message went out, the screen says so and reads the conversation again, and
  only "Send again" makes a new message. An answer clears the box only while it still holds what went
  out, and one that comes after a sign-out changes nothing. Closing the new message form keeps what is
  in it (#233). Until DistrictCore's send requests take the key, the app adds it on the way out.
- Desk: a ticket or a reply is done only when the answer carries the saved one; until then the words
  and their key stay. Create is off for a subject over 200 characters, counted as the service counts
  them, and the form says so (#233).
- Contacts: a rename sends the contact's id, the workspace and the new name, and no other field (#233).
- Persona preview: a join that finishes after the sheet was closed leaves the room (#233).
- Persona preview: the microphone permission is asked for before the preview call is set up. On a
  first preview, a slow answer to the prompt could let the assistant leave the call before the
  person joined, and it then answered without the business's hours and services. A preview closed
  while it is still starting now stays closed (district-ios#205).
- Working hours: when the hours cannot be read, the editor says so and offers Try again. It used
  to show every day as not bookable with Save enabled, so a save could add hours the scheduler
  already had. The same holds when a save partly lands and the read after it fails (#216).
- Phone numbers: each number's actions report only their own result. A release whose answer was
  lost used to disable Release and Reapply on every number and show its error under all of them.
  A released number now leaves the list, and cannot be released a second time (#217).
- A call keeps ringing, and a call being answered goes on, when the app could not check the
  sign-in for a moment (a Mac that has just started, or too many checks at once). Only a session
  that has ended stops one, as on the iPhone.
- Reschedule a booking: the times on screen are always the picked day's. Picking a second day before
  the first one's times had arrived could leave the first day's times under it, and choosing one
  moved the booking to that day (#214).
- Desk: a reply or a new ticket sent again after a failure keeps its idempotency key, so the
  service can recognise one whose answer was lost and not post or open it twice. Changed
  text gets a new key, and so does a ticket written after the new-ticket form was closed,
  unless it repeats one that was still being sent then (fixes #218).

## [3.4.0] - 2026-12-10

- Finish setting up opens the setup steps in the app: find your business, choose your
  receptionist's name, greeting and voice, add what callers should know, and choose how calls
  are answered.
- Turn two-step verification on or off from Account, with an authenticator app and recovery
  codes.
- Delete your account from Account. The app first says what is deleted and what is kept, then
  you sign in again and type your email address to confirm.
- Signing in again while the app refreshes your session no longer loses the new sign-in. If a
  request was running at that moment, the app asks you to try again.
- A conversation opens at its newest message.
- A new workspace's Analytics says there were no calls instead of drawing an empty chart.
- HQ shows bold, italics and code in its replies instead of asterisks.
- In French, the reschedule calendar's month and day names are in French. In English, the
  usage month shows its name instead of numbers, and minutes are grouped.
- Smaller fixes: leaving a meeting room while it is still connecting stops the join, each
  warning after releasing a number is on its own line, every setup step opens at its top,
  and the call note box and the authenticator code field keep a steady height.

## 3.4.0 in detail

What 3.4.0 shipped, for this repository. Not release notes: the lane reads only the
`[3.4.0]` section above.

### Added

- Account deletion in the app (App Store Guideline 5.1.1(v)), on DistrictCore 8.4.2's
  `NativeReauthRepository`, ported from district-ios #114 (`80f622b`). Account, Delete account
  opens a sheet that says what is deleted (the profile, the settings and every workspace the
  person owns, whose subscriptions are cancelled at once) and what is kept (workspaces they
  belong to but do not own). A fresh re-authentication comes first: a fresh sign-in at Google,
  Microsoft or Apple in the sign-in window (`/auth/native/reauth`, PKCE and `state` as at sign-in,
  the installation id sent only as its SHA-256), or the password, with the authenticator code
  when two-step verification is on. The typed email address then deletes. Every refusal has a
  sentence saying what to do; a block the service answers (a subscription it could not cancel)
  is shown under "Your account was not deleted."; a delete lost in transport or answered in a way
  this build cannot read says it cannot tell, and a 401 never claims the account was kept. The
  final button is single-flight and is not the sheet's default button, so Return never deletes.
  After the deletion the Mac forgets the session, the push token and the workspace choice, and
  ends the ringing, with no revoke and no push or presence unregister (the account is gone);
  the sign-in screen says the account was deleted, and when vendor-held support data is still
  being erased. The row no longer opens the deletion page; its address stays as the store
  listings' data-deletion URL. On the Mac the sheet is drawn in `MacSheetChrome` (Cancel takes
  Esc, Continue takes Return; every button in its bottom row is the palette's, one height, so
  Cancel is no small grey system pill in dark mode) and the re-authentication window is built by
  `WebAuthLoginController.makeSession`, whose completion handler is not main-actor isolated.
  36 strings from district-ios in English and French (the 3.4.0 sign-off's French), with "click"
  where iOS says "tap"; the French needs the next release's sign-off.
  `DeleteAccountModelTests` (17) and `ReauthSheetControllerTests` (7) from district-ios, and
  `MacDeleteAccountTests` (5).
- Two-step verification settings, on DistrictCore 8.5.0's `TwoStepSettingsRepository`, ported
  from district-ios #119 (`885b84b`). Account, Two-step verification (a Security card above Your
  account) opens a sheet that says whether it is on, since when and how many recovery codes are
  left. Turning it on or off starts with the same fresh re-authentication as account deletion,
  for the `2fa-change` action (a fresh sign-in at Google, Microsoft or Apple, or the password
  with the authenticator code when it is on; no passkeys). Turning it on then shows the new
  secret as a QR code and a copyable key (with a button that hands the `otpauth://` link to an
  authenticator app on this Mac), asks for the app's code, and shows the recovery codes once,
  with Copy all and a warning that they are not shown again. An account with no password turns
  it off after a provider sign-in, which the website cannot do. Every refusal has a sentence in
  both languages, the core's own for its `MFA_*`, `mfa_code_invalid`, `rate_limited` and
  `browser_session_required` codes; a confirm or a disable whose answer is lost says it cannot
  tell and reads the status again. Each call is single-flight. The secret and the codes are
  never logged (the model and its enrolment redact `print` and `dump`), are copied to this Mac
  only (`.currentHostOnly`, so never Universal Clipboard, with the concealed and transient
  markers a clipboard history skips) and cleared after two minutes or when the app quits,
  whichever is first, unless something else was copied since, are not selectable (where iOS's
  are: a ⌘C would bypass all of that), are covered, for VoiceOver too, while the app is not
  active (`NSApplication`'s, since the scene phase stays active behind another app; the password
  step is covered too), and are dropped when the sheet closes, including from an answer that
  lands after it went. Open in an authenticator app opens only an `otpauth://` link. On the Mac the
  sheet is drawn in `MacSheetChrome`: Back, Close (Esc) and the step's own button (Return) are
  its bottom row, all the palette's and one height, and Close and Esc are off over the recovery codes and mid-request. It lives on
  Account, not in the Settings window, which holds only what belongs to this Mac. 40 strings from
  district-ios in English and French, with "this Mac" where iOS says "this device"; the French
  needs the next release's sign-off. `TwoStepModelTests` (15) and `TwoStepGuardTests` (10) from
  district-ios (their single-flight cases hold the first request on the wire), and
  `MacTwoStepTests` (10).
- The setup wizard in the app, on DistrictCore's `SetupWizardRepository`, `WorkspaceRepository`
  and `CallHandlingRepository`, ported from district-ios #120 and #127. Finish setting up on the
  Overview now opens the web's six steps in a sheet, in the web's order and words, resuming on the
  first step still to do: find your business (with a draft read from the owner's website), your
  number, your receptionist (name, greeting, voice), what callers should know (time zone, opening
  hours, address, services and common questions, each with Use on calls), calls, people and
  bookings (who answers first, caller profiles), and test and go live (a test call to the owner's
  mobile and the forwarding check). Buying a number stays on the web, and is offered only on the
  United States App Store storefront (Guideline 3.1.3(f)): there an owner who holds none opens the
  setup page in the default browser, and the wizard reads its state again when the app is active
  again; on any other storefront, and in the direct download, which has none, the step says new
  numbers cannot be purchased in this app, with no link. The same re-read follows the Skills page
  (the email identity and the transfer number) and the Integrations page (a calendar sign-in).
  Every step saves as it goes, so Finish later loses nothing saved; one step write at a time, and
  no move while one is in flight. A member who is not the owner, and a workspace from before the
  wizard, are told why, never shown an error. On the Mac the sheet is drawn in `MacSheetChrome`:
  Back, Skip and Finish later (Esc) are its bottom row, one height and treatment, and Done
  (Return) closes a finished or refused wizard. 214 strings: 213 from district-ios in English and
  French (the 3.4.0 sign-off's French), with "click" where iOS says "tap" and "come back here"
  where it says "close it"; the French needs the next release's sign-off, and
  `setup.number_none_body_no_purchase` is new. The country and province pickers are drawn as
  fields, not as macOS pop-up bars. `SetupWizardModelTests`, `SetupFlowTests`,
  `SetupStepModelTests`, `SetupLaterStepModelTests` and `SetupBusinessFactsTests` from
  district-ios, and `MacSetupWizardTests` (6).

### Changed

- Crash reporting is off in this build and returns after launch
  ([#146](https://github.com/distronode-corporation/district-macos/issues/146)): the Sentry SDK
  is removed from both builds. Its static XCFramework made two clean builds of the same commit
  differ at the link, and its dynamic one adds about 47 MB.
- Release builds are built with `Reproducible.xcconfig`, which turns off Objective-C selector
  stubs (`-fno-objc-msgsend-selector-stubs`) for every target, LiveKit's included, and links the
  Intel slice with the classic linker
  ([#153](https://github.com/distronode-corporation/district-macos/issues/153)). With stubs, the
  linker ordered LiveKit's selector references differently from one link to the next; with the
  default linker, the Intel slice's table of pointers to other modules came out in either order.
  The release archive (`scripts/archive.sh`, both lanes) and CI's `repeatable` job pass the same
  file. The `repeatable` job builds the Mac App Store app twice from clean, compares every file,
  and now blocks; the direct download adds `App/Direct` and Sparkle on the same settings, and
  that build is not checked.
- The contact block confirmation's accessibility identifier is `district-contact-block-confirm`,
  Android's and iOS's string, so one test plan addresses the same button in all three apps
  (#103). It was `district-contact-confirm-block` through 3.3.0; the unblock confirmation keeps
  `district-contact-confirm-unblock`. Nothing a user sees or hears changes.
- CI: the public hygiene check for issue and pull request text is pinned to v1.4.0 (#105, #106),
  and four GitHub Actions take their minor updates (#108).
- DistrictCore `exactVersion` 9.0.1 (from 8.3.0). 8.4.2 brings account deletion, 8.5.0 the
  two-step verification settings, 9.0.0 the sign-in fixes, and 9.0.1 the
  `assurance_config_stale` error message and a stricter base64url decoder (with swift-crypto
  5.1.2 through the core's exact pin); the rest is additive. swift-asn1 stays 1.7.3, which
  9.0.1's `Package.resolved` records too. ⚠️ 8.6.0 resolves the Studio's Integrations link
  (`/dashboard/district/studio/integrations`) to a Studio destination, for an app that draws that
  screen; this one does not, so `AppLinkRouting.outcome(for:)` keeps sending it to the browser,
  as before (`test_MAC_STUDIOLINK_05`).
- Sparkle 2.10.1 (from 2.10.0) in the direct download (#194).

### Fixed

From [#129](https://github.com/distronode-corporation/district-macos/issues/129):

- Phone numbers: a release's warnings each sit on their own line under the eyebrow (#143).
- Reschedule: in French, the calendar's month and day names are in French, whatever the Mac's
  region format (#138, merged in #155).
- Analytics and billing: in English, the usage month is written out ("Aug 2026", not
  "2026-08") and minutes are grouped ("1,204.25"), as in French (#144, merged in #155).
- HQ: the console's inline Markdown is rendered (bold, italics, code), with no link to click,
  instead of showing its asterisks. A fenced block is kept as sent (#145).

- Calls: a room join ends if a leave or an audio yield lands during one of its awaits, as on
  district-ios (#115).
- Thread: a conversation opens at its newest message; a history at its end scrolls back to
  its end when its height changes, and one scrolled up keeps its place (#162, fixes #159).
- Analytics: a window where every day is zero shows "No calls in this window." where the
  chart would be, not a flat chart (#182, fixes #180).
- Setup wizard: a new step opens at the very top of its content, not 16 points below it
  (#181, fixes #164).
- Fields: the supervise note box and the authenticator code field hold the taller line
  height, so they draw the same on every run (#200, fixes #149 and #193).

## [3.3.0] - 2026-11-06

- Live calls: see your receptionist's calls in progress and listen in. The caller does not
  hear you. Send your receptionist a note during the call and see whether it was used, take
  over the call yourself, and hand it back when you are done. Viewers can listen only.
- The Inbox answers WhatsApp, Messenger and Instagram customers on their own channel, so a
  WhatsApp customer is no longer answered by SMS.
- Messenger and Instagram conversations are in the Inbox, and you can answer them.
- Assign a conversation to a teammate with Assign… in the toolbar or a row's menu. Each row
  shows who it is assigned to, and Assigned to me shows yours.
- When WhatsApp allows only a template, the reply box offers your approved templates, with
  their variables and a preview before you send.
- When Messenger or Instagram no longer accepts a reply, the reply box says why and turns
  Send off, keeping your text. A human agent reply shows its badge.
- Images you attached stay in the draft when you switch to a channel that sends text only.
- The dial screen has a country button with a searchable list. Numbers format as you type
  them, and before you call, the line under the field shows the whole number and the
  country it rings.

## 3.3.0 in detail

What 3.3.0 shipped, for this repository. Not release notes: the lane reads only the
`[3.3.0]` section above.

### Added

- Messenger and Instagram reply window (3.3.0, web parity), on DistrictCore 8.3.0's
  `InboxRepository.metaWindow`, ported from district-ios. A Messenger or Instagram reply reads
  Meta's window when its channel is selected and again after a send, with the WhatsApp
  window's guards (latest read only, a cancelled read dropped, an answer for another address
  dropped). Closed shows the website's warning and disables Send (the text is kept); a 409
  `messenger_window_closed` closes it at once. The 7-day human agent window shows the
  website's badge and offers no AI draft. Open and an unknown state block nothing, and no
  countdown is drawn. Two strings, the website's English and French.

### Changed

- Live supervise, on DistrictCore 8.2.0, ported from district-ios #101 (`9f317b7`) with the
  fixes from its two reviews. A Live calls section (sidebar and Overview) lists the workspace's
  calls in progress, read from the call log and kept current by the workspace's call events. A
  call's screen offers Listen (a listen-only seat: this Mac never publishes its microphone while
  listening), a note to the receptionist with its receipt ("Your receptionist used your note"
  with the first words, or the reason it could not), Take over (the microphone is asked first,
  then the coach seat, then the listen room is left and the coach room joined) and Hand back.
  A viewer may only listen; on a colleague's own softphone call the note and Take over are
  replaced by « Votre réceptionniste ne participe pas à cet appel ». The server's refusals are
  said by their codes (`call_ended` is « Cet appel est terminé. »). There is no CallKit on a Mac:
  a supervision takes the Mac's one call claim, so a dial, a room or a second supervision is
  refused during it, and sleep, quit and sign-out end it. It also ends when the session ends or
  must sign in again, and on a workspace switch; a call placed from the keypad now ends when the
  session ends or must sign in again too, but not on a workspace switch. The participants
  already in the room are counted as joins, and the SDK's teardown leaves are ignored, so a web
  supervisor stopping or a network drop never reads as the call ending; after a takeover the
  microphone starting is reported. The listen seat is asked for as `macos`. New strings: the
  supervise catalog from district-ios, reviewed copy, in English and French.
- App parity with the web Inbox, on DistrictCore `exactVersion` 8.2.0 (district-core-swift#52),
  ported from district-ios `f78ff97`. WhatsApp, Messenger and Instagram threads are answered on
  the channel the server's `replyOptions` name (first is the default, `[]` is no reply box, an
  unknown channel is skipped), so a WhatsApp-only customer is no longer answered by SMS; the SMS
  stopgap's 409 (`sms_reply_not_customer_channel`) is said in English and French. Messenger and
  Instagram threads are listed, labelled and answered as text. The Inbox asks for
  `assignments=1`: an assignee badge on each row, an Assigned to me filter in the toolbar, and an
  assign sheet (members, no viewers; Unassigned) with the `assignee_is_viewer` and
  `assignee_not_member` refusals. On the Mac, Assign… is a toolbar button for the open
  conversation and an item in each row's context menu (iOS uses a swipe). A closed WhatsApp
  window replaces the reply box with the approved templates (variables, preview,
  `sendWhatsAppTemplate`) in one two-step sheet, and an open one names its sender. The alert push
  register declares `metaChannels`. 25 new strings in English and French, the French reviewed
  (signed off 2026-11-05). The held-images sentences then replace the three "removed" ones
  with four new strings (`inbox.attachments_held_*`, `inbox.attachments_switch_to_sms`), the
  French reviewed too (signed off 2026-11-05).
  The composer's three bindings move verbatim to `ComposerBar+Support.swift` for SwiftLint's
  `file_length`.
  The max review's findings, all but the ninth: an image that finishes uploading after a
  switch to a text-only channel, or is handed over after one, is held rather than lost, and Send
  and the channel picker wait for an upload; held images show in the reply box as dimmed chips
  with Held under them, each with Remove (which updates the saved draft), and VoiceOver names the
  channel they are not sent on; a text-only send keeps them; the assign sheet cannot be closed
  mid-save (Esc included) and re-reads the current owner when it opens; overlapping WhatsApp
  window reads apply only the latest, and the read at the window's close re-arms while the answer
  is already past. After an assignment the Inbox closes only the conversation that was assigned,
  once a list read that applies hides it, and the open reply is written before any close (the
  filter's too). Three new strings (`inbox.attachment_held`, `inbox.attachment_held_by_email`,
  `inbox.attachment_held_on`), the French reviewed (signed off 2026-11-06).
  A blank reply box deletes the saved draft only once the draft has been read, so removing an
  image or clearing the box after a failed read cannot delete a reply nobody has seen; a save
  that lands counts as read, since the server then holds only this composer's text. A draft
  restored after an image was attached merges its images with it (by URL) instead of replacing it,
  and an upload that lands once that merge filled the five is dropped with the five-image sentence.
- DistrictCore 8.1.0 (district-core-swift fdb2cc5, tag 8.1.0), pinned by its tag, the release
  district-ios already names. Additive only: two Live Activity endpoints this app does not call
  and two api-error codes (`engine_unavailable`, `workflow_member_push_roles_invalid`) whose
  sentences, in English and Canadian French, now come from the core's api-error table. No app source
  changes; swift-asn1 stays 1.7.3 (8.1.0's `Package.resolved` records it).
- Dial: dialler design A, ported from district-ios #95 (`e23c4fc`). A flag and calling-code
  button in front of the number opens a searchable country list in a popover (Suggested first:
  the workspace's home country, the one on screen, then Canada and the United States); the
  arrow keys move through it, Return picks and Escape closes. The number is typed the local way
  and formats as it is typed, and a `+`, `011` or `00` number moves the flag to its country (a
  pasted `+44 20 7946 0958` shows the UK flag and `020 7946 0958`). Before Call, "Rings
  <country> · <international number>" states the whole number, and that E.164 number is what
  `POST /api/district/calls/dial` receives; it was the text as typed. The home country comes
  from the workspace's own numbers (`GET /api/district/workspace/provider/numbers`), cached per
  workspace; a workspace with none remembers the country picked. Emergency numbers stay
  refused. A number of a length its country never issues (`+4165550123`, eight digits after
  Switzerland's `+41`) keeps Call off and is said only once the operator stops: on leaving the
  field, Return or a refused Call, as the web dialler does; the next keystroke clears it. No
  API field changed. The new strings are drafts until the French is signed off.

### Fixed

- Dial: a pasted `+1 1 416 555 0199` no longer turns into a callable Canadian number. The field
  showed `(141) 655-50199`, and reading that again took its leading `1` as the trunk prefix,
  `416 555 0199` with Call on. What the field shows now always reads back to the same number;
  one that would not is shown as `+114165550199` (Seer on district-core-rust #63).
- Dial: every country whose national prefix is `0` in libphonenumber drops its trunk `0`, 103
  countries where 45 were listed: `0412 123 4567` typed in Venezuela sent `+58 0412…` (also
  Ecuador, Uruguay and 55 more; Seer on district-core-rust #63). The list is the same in the
  iOS, Mac and Android apps and district-core-rust.
- Dial: the web's other no-country +1 codes, 500, 600, 700, 710 and 900, get the same "does not
  belong to one country" line as the toll-free ones, as the web's area-code table has it; 600
  said "Rings Canada" and the others "Rings United States".
- Dial: every trunk prefix follows libphonenumber-js 1.13.14. Belarus is `8` (it was `80`, which
  is still read, as is `0`), Turkmenistan `8` and the Marshall Islands `1` are added, and the
  prefixes libphonenumber also strips are read: Lithuania's old `8` (`8 612 34567` sent `+370
  8612 34567`) and the UK's `180020`.
- Dial: a +1 toll-free number (800, 833, 844, 855, 866, 877, 888) no longer says "Rings
  Canada" or "Rings United States" under the field. It says what the web dialler says, "Rings
  +1 800 555 0100. This number does not belong to one country. Check it before you call." (and
  the web's French), new key `dialer_m.rings_no_country`, the same change as district-ios
  (2026-11-04). As on the web it is said from 8 digits with the `1` (Call
  still off, the number ungrouped until whole). The button keeps its +1 country. The dial
  screen's 12 French strings are marked reviewed.
- Dialler: three cases Seer found in district-core-rust #63's port of `DialPlan`, which
  this copy had too (and district-ios, fixed the same way). `+7` then `812` typed one key at a
  time kept its 8: a `+` and a calling code with no digit after it now stay in the field, so
  the 8 is read after the code instead of as Russia's trunk prefix; a country picked over
  such a field clears it (`DialPlan.entryForPick`). A Russian number typed with its `7` and
  no `+` (`79161234567`) is too long rather than offered as an eleven-digit Kazakh number:
  every +7 number now needs exactly ten digits after the code. And `+911` is still refused
  but keeps its plus, so the next digit reaches India (`+91 1…`) instead of reading `91…` as
  a local number.
- Dial (design A, #91): three fixes found after it merged, the same as district-ios #96.
  `+7` typed one key at a time now reaches Kazakhstan for a `6` or `7` after it, as a pasted
  `+7 701 …` does; it stayed on Russia, because the digits after `+7` arrived as a national
  number read only in the country on the button. The country search is ranked: the ISO code
  exactly, then a name that starts with the query, then a calling code, then a name that only
  contains it, so `us` and Return pick the United States, not Australia. And a click on the
  disabled Call button says a wrong length, as the entry above promises: a disabled button
  never ran `placeCall()`, so its refusal branch was unreachable. `DialPlan` stays identical to
  district-ios's; pinned by `DialPlanTests` (`test_MAC_DIALER_09` to `11`).

## [3.1.0]

- When you decline a call, this Mac tells the assistant right away: once everyone it rang
  has declined, the assistant takes the caller's message instead of letting it ring on.
- If you decline a call on another device and everyone else it rang declines it too, it
  stops ringing on this Mac and shows "Call ended · declined".
- District Desk is now simply the Desk.
- Text fields have a clearer edge. The Desk name field and the To field of a new message
  now say what goes in them.
- In French, working hours read as « 9 h » and « 13 h 30 » when you edit them.
- Phone numbers now tells a viewer once, not twice, who can change numbers.

## 3.1.0 in detail

What 3.1.0 shipped, for this repository. Not release notes: the lane reads only the
`[3.1.0]` section above.

### Changed

- A person's Decline is reported to the server (decided
  2026-10-24), so once everyone rung has declined the ring ends at once and the
  receptionist takes a message instead of waiting out the ring. DistrictCore 8.0.0
  (district-core-swift ab36d31, tag 8.0.0), pinned by its tag; swift-asn1 stays 1.7.3 (8.0.0's
  `Package.resolved` records it). The ring panel's Decline and the notification's Decline,
  for the call ringing here, feed `.declinePressed`, and the reducer answers it with
  `.requestDecline`, which `IncomingCallModel` sends once to
  `POST /api/district/calls/{id}/decline` (`InboundCallRepository.decline`): spawned, never
  awaited, never retried and never cancelled by the call's release, so the ring ends on
  screen whatever the answer, and a failure is only logged (`Logger`, category `Call`). A
  ring nobody declined still sends nothing: sleep, quit, a setting switched off
  (`withdraw()`) and a missing session (`endForNoSession()`) feed the new
  `.withdrawnLocally`, the decline's local ending without its request, where they fed
  `.declinePressed`. The server's ring cancel with the new reason `declined` (everyone rung
  declined, this Mac's person on another device) stops the ring here through
  `.withdrawnLocally` too, so it reads "Call ended · declined", the sentence this Mac shows
  after its own Decline, never "nobody answered", and sends nothing; the push copy still
  takes the call's delivered alerts away. ⚠️ Known residual: Decline on the server's alert
  for a call this app never rang (the app was quit, or the socket missed the ring) sends
  nothing; that ring ends by the server's timeout. No string is added. Tested in
  `MacIncomingCallModelTests` and `MacRingCancelTests`.

### Fixed

- Visual QA: Cancel and Save on Edit working hours, Edit date overrides and the three
  event-type forms sit at the sheet's bottom trailing edge, the save rightmost, as on every
  other sheet; they sat at the leading edge (`SchedulingWriteButtons`). Pinned by
  `MacSheetFitTests.testTheSchedulingFormButtonsAreTrailing`.
- The GitHub Release's notes are the direct download's again, not the Mac App Store's.
  `release-publish.sh notes` read English through the store's reader, which prefers
  `release-notes/en-US/<version>-mas.txt`, so the 3.0.2 Release opened with the store's "District
  AI is now in Canadian French" (shipped to direct-download users in 3.0.0). It now asks
  `asc_release.py whats-new --direct`, which prints the CHANGELOG section and nothing else.
  Tested in `scripts/release-publish.test.sh` (new, run by CI) and `asc_release_test.py`.

## [3.0.3] - 2026-10-22

- Call outcomes have clearer labels: "Callback requested", "Passed to a person" and
  "Information only".
- When a meeting room or a persona preview ends on its own, District AI says so in plain
  words, never with a technical message.
- In French, a workflow run says why a team notification did not go out (for example, no
  team member has the app on a device that can receive notifications), where it said
  « Autre ».

## 3.0.3 in detail

What 3.0.3 shipped, for this repository. Not release notes: the lane reads only the
`[3.0.3]` section above.

### Changed

- Crash reporting runs on Sentry 9.30.1 (was 9.29.2), the same as District AI for iOS.
- DistrictCore 7.0.3 (district-core-swift 6b32120, tag 7.0.3), pinned by its tag: the i18n
  contracts from the service. A call's Outcome reads the portal's disposition labels
  (`callback` "Callback requested" « Rappel demandé », `escalated` "Passed to a person"
  « Transmis à une personne », `info` "Information only", `booked` « Rendez-vous pris » in
  French), and in French a workflow action's team-push and signing reasons (`no-devices`,
  `no-message`, `push-lookup-failed`, `push-not-delivered`, `signing-unavailable`) read their
  own label where they read « Autre ». swift-asn1 stays 1.7.3.

### Fixed

- Tests only: `MacDesktopLiveSessionTests` 03 and 04 wait for the socket's close
  instead of asserting it the moment `stop()` or `signOut()` returns. DistrictLive's runner
  fires the close in a task of its own, so the assertion raced it and failed CI now and then
  (main run 38858412617 on 2026-10-16, and the Sentry 9.30.1 pull request #69). The app's
  behaviour is unchanged.
- A room or a persona preview that ends on its own no longer shows LiveKit's own
  text. A meeting whose room was deleted read "You were disconnected from this room. (Room
  deleted)", and the preview "The preview ended without being stopped here. Room deleted":
  the SDK's English error description passed through as the reason, English on a French
  screen too. A failed join showed the SDK's message the same way. The banner and the
  preview now always say the catalog's sentence (`rooms.state_dropped`,
  `rooms.state_failed`, `settings.preview_dropped`), and `RoomEngine` logs the SDK's text
  (`Logger`, category `Rooms`), as the call screens have done since 3.0.1. The two
  catalog entries that carried the reason (`rooms.state_dropped_because`,
  `settings.preview_dropped_because`) are removed; no string is added. Tested in
  `RoomEndWordingTests` and `PersonaPreviewStateTests`.

## [3.0.2] - 2026-10-16

- Text on coloured badges, avatars and District Desk chips has more contrast and is easier
  to read.
- Section and field labels are in sentence case, no longer in spaced-out capitals.
- Text fields have a clear edge and easier-to-read placeholder text, and a field whose label
  is shown above it no longer repeats that label inside.
- An empty Calls, Contacts or Inbox list fills its column instead of showing a grey band.
- Revoke key, Revoke access and Delete webhook look like destructive actions instead of
  plain text.
- In Working hours, the Edit working hours and Edit date overrides buttons say what they do
  and no longer look like tabs.
- In French, a call's length is never split across two lines, the intelligence dossier's
  headings are in French, and the Inbox search prompt fits its field.

## 3.0.2 in detail

What 3.0.2 shipped, for this repository. Not release notes: the lane reads only the
`[3.0.2]` section above.

### Changed

- The Apple batch after 3.0.1 (the 3.0.1 visual QA's MEDIUM and LOW findings, the
  queued contrast and type items, and the French notes from the 3.0.1 round):
  - Every tinted badge clears WCAG AA. A badge's label (and an avatar's initials, and a
    desk chip's) is drawn in a chip ink, its tone moved a fifth of the way towards
    `foreground`, on the same 12% tint: the six pairs that sat between 3.91:1 and 4.44:1
    now measure 4.71:1 or better, and `DistrictContrastTests` asserts all fifty instead of
    pinning the gap. The destructive button's label takes the same ink (it was 4.20:1 on
    its own 10% tint in dark).
  - Section and field labels (`DistrictEyebrow`) are sentence case in the system face,
    with no capitals and no letter spacing, as the design system now asks (AP-011).
  - Text fields take the site's field grammar, a `card` ground inside an `input` edge,
    instead of a grey `input` fill on which the dark placeholder was 4.34:1; a field whose
    label is drawn above it no longer repeats that label as its placeholder (AP-021).
  - An empty Calls, Contacts or Inbox list fills its column instead of drawing a grey band
    across it (AP-022). Revoke key, Revoke access and Delete webhook look destructive
    rather than like plain text (AP-023). A workspace name that ends in a period no longer
    closes the Account sentence twice (AP-024). The Numbers footnote drops the second
    sentence that contradicted the first (AP-031). Every item the app adds to a system
    menu carries a symbol, as macOS 26 draws on its own items (AP-032).
  - Working hours: the two buttons say what they do (Edit working hours, Edit date
    overrides) in one style, so they no longer read as tabs.
  - French: a call length never wraps between its minutes and seconds (« 3 min 4 s »);
    the contact dossier heads the keys the vocabulary lists in the portal's words
    (« Enjeux CRM déduits », not « Core pain points »); the Inbox search field says
    « Rechercher », which fits (AP-025). A test holds every French ellipsis to U+2026
    attached to its word (« Sonnerie… » already was).
  - Sign in, Decline, Answer and the app's icon buttons carry a plain accessibility
    label, so AXDescription names them for AppleScript and other AX clients, not only
    AXAttributedDescription. VoiceOver and the visible text are unchanged.
- DistrictCore 7.0.2 (district-core-swift 5d03f80, tag 7.0.2), pinned by its tag: the i18n
  contracts from the service (in French, the number status `in-use` reads « Actif »,
  the research keys `estimatedValue`, `person` and `callerIntel` take the portal's headings
  « Évaluation DGI », « Profil du contact » and « Renseignements sur l'appelant », the skip
  reasons `email-misconfigured` and `ses-missing` have labels, and the error
  `sending_domain_provider_changed` its sentence), and a French call length that never
  breaks (« 1 min 5 s », every space U+00A0). swift-asn1 stays 1.7.3. district-ios
  names the same release.

### Fixed

- APNs delivery to the Mac can be diagnosed from the Mac itself. No APNs alert has
  ever reached the QA Mac, with the app running or quit: APNs answered 200 to every one
  (production, `com.distronode.district`), and apsd logged none arriving (2026-10-15 and
  10-16, 3.0.0 and 3.0.1). The app's push lifecycle is now logged under subsystem
  `com.distronode.district`, category `push`, at the default level, so `log show` keeps it.
  The log covers the authorization answer, the APNs registration, the token's length (never
  the token), the service's answer to the register, APNs and authorization failures (domain
  and code), the unregister on sign-out, and each push the running app receives (its `type`
  only). The cause of the non-delivery is not fixed here; it is still being traced.

## [3.0.1]

- When a call is answered on another device, this Mac stops ringing and says so.
- Answering a call shows the call screen and keeps it while you are connected, instead of
  "Call ended".
- Answering a call no longer starts your microphone twice.
- Quitting District AI no longer signs you out the next time you open it.
- Once you are signed out, this Mac stops receiving that account's notifications.
- The open call or contact beside the list is wider and easier to read, and the labels on a
  selected row stay readable.
- A more compact reply box in conversations: Command-Return sends the message.

## 3.0.1 in detail

What 3.0.1 shipped, for this repository. Not release notes: the lane reads only the
`[3.0.1]` section above.

### Changed

- DistrictCore 7.0.1 (district-core-swift d7bf46d, tag 7.0.1), pinned by its tag. 3.0.1 was
  built and reviewed against the 7.0.1 pull request's head, 1972dc9, by revision; the tag's
  tree is the same tree, so nothing in the app changes.

### Fixed

- An answered call joins before its microphone starts. The softphone joined with LiveKit's
  concurrent microphone mode (`ConnectOptions(enableMicrophone: true)`), which starts Core
  Audio on the SDK's one serial WebRTC queue while the join builds its peer connections on
  that same queue. A slow start (VoiceProcessingIO building its aggregate device, about 5 s
  on the first answer after a launch) held the join past its 10 s transport wait: the server
  saw the session start and never become active, and the call ended "the call could not be
  connected" (3.0.1 build 20058, 2026-10-16, 05:46:05Z). `LiveKitCallEngine.connect` now
  joins with nothing published (`LiveKitCallRoom`) and then calls `setMicrophone(enabled: true)`
  once; `CallJoinGate` still holds the reducers' unmute until that publish is done, so a call
  still has exactly one microphone track. A microphone that cannot start after the join no
  longer ends anything: the call stays connected and shows muted, and Unmute tries again.
  3.0.0 joined the same way. Tested at the engine seam (`CallRoom`,
  `LiveKitCallEngineJoinTests`).
- The end screen no longer shows LiveKit's own text. A caller hanging up read "Call ended ·
  Room deleted" (the SDK's English error description, passed through as the end reason), and
  a failed join could show the SDK's message the same way. `InCallCopy.word(for:)` now always
  says the catalog's sentence for both (`wordRemoteEnded`, `wordFailed`, English and French);
  the SDK's text goes to the log (`Logger`, category `Call`). No new strings.

### Release process

- The Mac App Store can have its own What's New for a version:
  `release-notes/<locale>/<version>-mas.txt`, English in `release-notes/en-US/`, replaces the
  CHANGELOG section and every `<version>.txt` for the store when it exists, in every language
  or none (a missing language stops the run before anything is written). The GitHub Release
  keeps the CHANGELOG section. 3.0.1 uses it: Mac 3.0.0 never reached the store, so store
  readers go from 2.0.1 to 3.0.1, and their notes open with what 3.0.0 brought. `whats-new`
  and `submit` print which source they used.

## [3.0.0]

District AI is now in Canadian French.

- Calls ring with the window closed: District AI stays in the menu bar (Open District AI,
  Open at Login, Quit) and keeps ringing. Open at Login is off until you turn it on.
- See a call's transcript live while it is in progress, then the full transcript in the same
  place once it ends.
- Raise a ticket on a customer's behalf from District Desk, with the New ticket button or
  File > New Ticket.
- Knowledge: Read a text file fills a new document's title and text from a plain text file
  (.txt or .md, up to 1 MB). Nothing is added until you click Add document.
- If your account has an authenticator app turned on, Sign in with Apple asks for its code.
- Clicking a notification opens the right place: a message opens its conversation, a call
  opens the call log.

## 3.0.0 in detail

What 3.0.0 shipped, for this repository. Not release notes: the lane reads only the
`[3.0.0]` section above.

### Added

- New ticket on District Desk, as on iPhone and iPad (district-ios #37): a New ticket button
  in the Desk toolbar, and File > New Ticket, open the form that raises a ticket on a
  customer's behalf (a walk-in, an email), as Android, Linux and Windows already offer. It
  is offered on the same rule as theirs: a role that may write, a desk that is on and a
  queue that loaded (`DeskModel.canStartTicket`). The menu command is enabled wherever Desk
  is offered to a role that may write; it opens Desk and then the form once the desk has
  loaded, and nothing if the desk turns out to be off or unreadable. A failed submit is now
  said in the form rather than on the queue behind it.
- Read a text file into a knowledge document, as on Windows (and district-ios #38).
  Knowledge's add form has a Read a text file button that fills the title (when it is
  empty) and the text from a plain text file (.txt or .md) of up to 1 MB. Nothing is added
  until Add document. The same files are refused for the same reasons as on Windows: too
  large, empty, no text, or not plain text by its bytes (UTF-8, or UTF-16 with its mark, is
  read). `KnowledgeFileReader` is iOS's file unchanged.
- App links and notification clicks open the right section, as on iPhone and iPad. A
  `www.distronode.com/dashboard/district/...` link (through `onOpenURL` or a continued
  browsing-web `NSUserActivity`; `applinks:www.distronode.com` was already in both
  entitlements files) opens its section, switching workspace when the link names another
  one, and a page this app does not draw opens in the default browser. Clicking a message
  notification opens its conversation beside the Inbox and refreshes the list; clicking a
  call notification opens the call log. `AppLinkRouting` and `PushRouting` are iOS's,
  driven by DistrictCore's `AppLinkResolver` and `PushDeepLinks`; the scheduling link cases
  of `SchedulingRoutingTests` are ported with them.

### Changed

- Calls ring with the window closed. Closing the window no longer quits District AI: it
  stays in the menu bar (Open District AI, Open at Login, Quit) and its telemetry socket
  keeps ringing. `SessionModel` checks the session and starts the ringing when the app
  finishes launching, not from a view, so a launch at login with no window rings too, and
  the app delegate takes the registrar and the call objects at launch rather than from the
  window. Open at Login (`SMAppService.mainApp`) is off until you turn it on. The app's own
  ring notification is Time Sensitive (the new
  `com.apple.developer.usernotifications.time-sensitive` entitlement, in both
  distributions), and `ring.wav` (25 s) is bundled for the server's APNs incoming-call alert,
  which since the server's 3.0 batch is Time Sensitive and names that sound. Whether that
  alert reaches a Mac where the app has quit is under investigation: in the 3.0.1 round,
  APNs accepted the pushes to the Mac's token (200) and the Mac never received them. A
  native Mac app has no VoIP push or CallKit provider, which is why the app stays running.
  Ring on this computer says so.
- Every sentence the `*Copy` enums say comes from one catalog, `l10n/macos.toml` (1,286
  entries), with English and room for Canadian French side by side, keyed as district-ios's
  `l10n/ios.toml` wherever the two apps share a sentence. `scripts/gen-l10n.py` writes
  `App/Sources/L10n/Generated/Copy.swift` from it with the vendored tools in `tools/l10n/`,
  as extensions of the hand-written enums, so every call site reads as before; the enums
  keep only their logic, which builds its text from catalog entries. CI's `l10n` job fails
  on a stale generated file or a broken catalog rule, and `StoreCopyTests` scans the
  catalog as well as the sources. English is unchanged and nothing is French: `AppL10n`
  keeps the language English until a build ships French.
- Two CalDAV sentences lose their em dash, the one deliberate change to English in 3.0's
  catalog work: "The server address must start with https://, because an app password sent
  over http:// travels in the clear." and "Finish in the browser, then come back: this page
  re-reads itself." (the same change in district-ios). The public-hygiene dash rule no
  longer exempts `l10n/` and the generated Swift, which now hold no dash.
- The rest of the app's own words joined the catalog: the inline `Text`, `Button`, `Label`,
  alert and empty-state literals of the views (new `*Copy` namespaces in
  `App/Sources/L10n/CopyNamespaces.swift` for the screens that had none), the Mac's own
  tables' column headings, menu bar commands, sidebar and Settings window, sentences that
  were joined from two pieces as whole entries with placeholders, the English plural
  ternaries as catalog plurals, and the month abbreviations from the core's calendar
  words. Money stays exactly as English shows it today; in French it goes through the
  core's `L10nFormat`. Copy read from a stored `static let` is computed now, so it follows
  the language.
- French is ready to switch on and stays off, in both builds. `project.fr.yml`, included
  only when `DISTRICT_FRENCH` is set for `xcodegen generate`, adds
  `App/Localization/fr-CA.lproj` to the Mac App Store and the Developer ID targets alike;
  the push loc-keys (`Localizable.strings`, from `l10n/push.toml`) moved from the bundle
  root, where they would shadow every `.lproj`, into `en.lproj`, beside an
  `InfoPlist.strings` for the permission prompts (`l10n/infoplist.toml`, held equal to
  project.yml). `scripts/check-bundle-l10n.sh` refuses an app with a root table, with
  `fr-CA.lproj` while French is off, or with any `fr.lproj`: CI runs it on both targets,
  `scripts/archive.sh` on both lanes' archives (deleting a refused one) and
  `scripts/direct-package.sh` before notarising. The unit tests run pinned to English,
  the Overview and settings rows, the report's Done and the block confirmations carry
  identifiers that are the same in every language, and `StoreCopyTests` scans the
  catalog's French too.
- DistrictCore 7.0.0 (district-core-swift 1292c25), the release of the three betas below
  with the reviewed v3.0 French in the core's catalog: in French, a cancelled-bookings
  view reads « Annulés » and the scheduling team roles « Administrateur » and « Membre ».
  English is unchanged.
- DistrictCore 7.0.0-beta.3: the contracts from the service (French API errors,
  masculine desk statuses), the billing currency, and the portal's four booking webhook
  events. Billing amounts come from its `BillingMoneyFormat`: English exactly as before
  ("$249.00"), French naming the currency (« 249,00 $ CA », « 249,00 $ US »); the five
  billing sentences that placed a "$" around the amount no longer do. The webhook editor
  offers the four booking events, and a save keeps an event already subscribed that the
  form no longer offers. 7.0.0-beta.2: the scheduling formatters write French dates and times as the
  website does (« 12 sept. 2026, 15 h 04 », « 9 h 05 », « 1er août »), and a French range
  inside one year drops its first year; English is unchanged. 7.0.0-beta.1: the core's
  sentences come from its catalogs, every request
  sends `Accept-Language` (`en`), and errors are shown through `ApiError.localizedMessage`
  (the same sentence in English).
- The catalogs carry their reviewed Canadian French (fr-CA): 1,753 entries in
  `l10n/macos.toml`, `l10n/push.toml` and `l10n/infoplist.toml`, regenerated into `Copy.swift`
  and the `fr-CA.lproj` strings, so `FR_COMPLETE` is true.
- French is on, in both builds (3.0.0). `project.fr.yml` is gone: project.yml copies
  `App/Localization/fr-CA.lproj` into the Mac App Store and the Developer ID apps alike, so
  a Mac whose languages put any French first (fr-CA, fr-FR, fr-BE, fr-CH) reads Canadian
  French, and any other Mac reads English. `AppL10n` decides, as before; nothing else
  changes in English.
- The server learns the app's language. Every request says it as `Accept-Language` (`fr-CA`
  or `en`), the scheduler hand-off included, and `AccountLanguageSync` stores it as the
  account's language (`POST /api/settings` with `{"profile":{"locale":"fr"}}` or `"en"`,
  nothing else) on every completed sign-in, at a launch whose language differs from the one
  last stored, and when the language changes while the app runs, so email and the server's
  own text match the app. The last writer wins against the website's language menu. A
  failed write is tried again at the next of those, never on a timer, and a sign-out
  forgets what was stored.
- Placeholder titles never break inside a word: beside the call log at the smallest window
  the detail column is about 160 points wide, and a long French word was hyphenated.
  `WholeWordTitle` picks the largest of five fonts at which every word fits on its line.
  The sign-in screen's and the placeholder's symbols are hidden from VoiceOver, which read
  their names aloud.

### Release process

- The release guard requires the Canadian French: `DISTRICT_FRENCH` is `"YES"` for both
  lanes in `release.yml` (and for CI's own check of both targets), so
  `scripts/check-bundle-l10n.sh` refuses an app lacking `fr-CA.lproj`'s two tables, and
  any other French `.lproj` in `Contents/Resources` (`fr.lproj`, `fr_CA.lproj`,
  `fr-FR.lproj`, any case) is refused. Sparkle's own `fr.lproj`, under
  `Contents/Frameworks`, is not this app's French and is not checked.

## [2.0.1] - 2026-10-13

### Fixed

- The Billing page names your plan ("Voice Pro") instead of its internal key ("VoicePro").

## 2.0.1 in detail

What 2.0.1 shipped, for this repository. Not release notes: the lane reads only the
`[2.0.1]` section above.

### Release process

- Submitting a version with no App Store Connect record of its own renames the platform's one
  editable version (a rejected version that was never approved, as Mac 1.0 is) rather than
  creating a second one, which App Store Connect refuses, and only upwards. A review
  submission in Unresolved Issues that carries the version is resubmitted (its rejected
  items marked resolved, then submitted again) instead of being reported as already
  submitted; when Apple refuses, the run stops with Apple's words and the App Store
  Connect step to take.

## [2.0] - 2026-10-08

District Studio, Voice and live call transcripts come to the Mac.

- Your receptionist's settings are grouped under District Studio in workspace settings, in
  the same order and with the same names as on the web: Persona, Voice, call handling,
  Skills and Knowledge.
- Voice: start from a recipe, or build your receptionist's voice from its ear, turn-taking,
  brain and voice, each showing where it is processed and how quickly it answers.
- See how long your receptionist takes to say its first word before you save, from
  measured calls.
- Choose a voice, let your receptionist start speaking sooner, and fine-tune each step
  under Advanced.
- When you change your receptionist's language, a voice setup that no longer speaks it is
  adjusted to one that does, and you are told what changed.
- Persona keeps your receptionist's name, greeting, personality, language and answer
  length, with a link to Voice.
- See a call's transcript live while the call is in progress, then the full transcript in
  the same place once it ends.
- If your account has an authenticator app turned on, Sign in with Apple now asks for its
  code, as the website does. Enter the 6-digit code, or one of your recovery codes. A wrong
  code can be typed again, and if the step times out, start again with Sign in with Apple.

## 2.0 in detail

What 2.0 shipped, for this repository. Not release notes: the lane reads only the
`[2.0]` section above.

### Added

- A live transcript on a call in progress, as on iPhone and iPad: a call's screen shows the
  conversation as it happens, then the full transcript in the same place once the call
  ends. It rides the telemetry socket the Mac already holds for ringing, as one
  subscription per watched call, sent again on every reconnect and renewal; the socket
  keeps the workspace's events, which ringing needs. With Ring on this computer off,
  watching a call runs that socket without ringing, and it stops when no call is watched.
  ⚠️ When the assistant fails mid-call (`agent_error`) the pane says "Reconnecting…" rather
  than "Call ended", also when a snapshot says so (`endedReason`), and goes live again if a
  fresh assistant takes the call. After `not_live` the screen keeps hearing the call (its
  `call_started` and `call_updated` status, its end) with no subscription, and subscribes
  again only when a signal or a load of the call row shows it in progress, at most once
  per 30 s, never on a timer. A
  second screen on a call already watched sends the subscribe again, for the fresh snapshot
  it needs.
- Sign in with Apple (Mac App Store build) asks for the authenticator code when the account
  has one turned on: a sheet takes the 6-digit code or a recovery code, keeps the sheet open
  for a wrong code, and sends a timed-out step back to the Apple button. The Developer ID
  build has no native Apple door, so it never shows the sheet.

### Changed

- DistrictCore 6.0.0: 5.0.0 (the live transcript's models, ops and reducer, and `send` on
  the socket adapter) plus `CodeExchangeResult.mfaRequired`, the Apple door's authenticator
  code step.
- DistrictCore 4.0.0. Nothing changes in the app: this Mac build handles no web links, so the
  new District Studio link section is not used here.
- The settings hub groups the receptionist's settings under District Studio, in the web's
  order, and the Voice screen is called Voice everywhere, its title before the read lands
  included. The [2.0] notes below say so for App Store readers.
- Release notes per language: What's New for every App Store localization other than English
  comes from `release-notes/<locale>/<version>.txt`, as on district-android, and a
  localization with no notes in its language stops the submission rather than showing
  English.
- The repository meets the public-repo standard: a Scorecard badge, the README and
  SECURITY.md describe the real release state, CodeQL runs one at a time per ref, pull
  requests get dependency review, and a test uses a fictional email address.

### Release process

- The Developer ID build can be published: `publish.yml` (called by `release.yml` on an
  approved tag, or dispatched for a tag built earlier) makes it an immutable GitHub
  Release with its Sparkle signature, checksums and provenance attestation, and adds it
  to the appcast in distronode-corporation/updates. A `dry_run` checks all of it and
  publishes nothing.

## [1.0] - 2026-10-04

The first release of District AI for Mac.

- Inbox: read and answer conversations, with search, drafts, image attachments, and
  reporting and blocking.
- Calls: the call log and each call's details and transcript. Calls handed to you ring
  on this Mac while the app is open, with Answer, Decline, Mute and Hang up.
- Dial: place calls from your Mac, with the country each number rings shown beside it
  and recent callers to call back.
- Rooms: start or join a meeting room with video, share a guest link, and read past
  meetings' minutes.
- Contacts: sortable tables, adding a contact, and each contact's details.
- Scheduling: your booking page, event types, hours, bookings, calendar connections and
  your team.
- Overview, Account, Workspaces and Devices, including signing devices out and deleting
  your account.
- Menu commands and keyboard shortcuts, and the unread count on the Dock icon.

## Development history before 1.0

### Added

- The Overview, Account, Workspaces and Devices screens of the iPad app, with the same
  words: the workspace header and switcher, the four headline figures and recent
  activity, Finish setting up, Calls to you, notifications status, signing devices out,
  and account deletion.
- The Inbox, Calls and Contacts screens of the iPad app: conversations, search, new
  messages, threads with drafts and image attachments, reporting and blocking; the call
  log and each call's detail; contacts, adding one, and each contact's dossier.
- The call log and contacts are tables you can sort by any column.
- The unread count on the Dock icon.
- The sidebar offers what your role can open, as on the iPad, and marks read-only
  sections.
- Calls handed to you ring on this Mac while the app is open: a small call window that
  floats above other apps, a notification with Answer and Decline, and a ring. Answer
  in either place joins the call; the call window has Mute and Hang up.
- Ring on this computer, in Account and in Settings, on by default. Ringing stops while
  the Mac sleeps, when the app quits and when you sign out, and starts again on wake.
- Choose the microphone and speaker for calls, in the call window and in Settings.
- Dial: place a call from the Mac, with the country the number rings shown beside it,
  recent callers to call back, and emergency numbers handed off rather than dialled.
- Rooms: start or rejoin a meeting room, with video tiles, your camera and microphone,
  the note-taking Companion shown, a guest link to share, and past meetings' minutes.
- A contact's Video call button, which sends them a guest link and opens the room.
- Scheduling, as on the iPad: the booking page's state and Enable, the register, event
  types, hours, bookings with each booking's answers, calendar connections, the team,
  settings and the developer tab.
  Bookings and event types are tables you can sort by any column, and the week's hours
  are laid out as a week. "Open in browser" opens the scheduler in your browser, signed
  in.
- Scheduling's editing, as on the iPad: cancel, reschedule or reassign a booking; create
  and edit event types, their hosts and questions; set weekly hours and date overrides;
  connect calendars; manage teams, branding, your profile and notifications,
  API keys and webhooks. Command-N creates on the screen that offers it (an event type, a
  team, a key or a webhook).
- Menu commands: File > New Message (Command-N) and New Contact (Shift-Command-N),
  Edit > Search Messages (Command-F), View > Refresh (Command-R) and a Refresh button in
  the toolbar, and the Go menu follows the sidebar.

### Changed

- Both builds are now named District AI.app.
- The sidebar stays on screen in every section (it vanished in Inbox, Calls, Contacts,
  Desk and Support), with a sidebar button in the toolbar and View > Show Sidebar /
  Hide Sidebar (Control-Command-S); your choice is kept as you move between sections.
- The call log and contacts tables show every column without scrolling sideways, at the
  default window size and at the smallest; the open row beside them gives way instead.
  A contact's badges sit under the name, and the Added column shows the day.
- Inbox, Support and recent-activity rows put their badges under the text when they do
  not fit beside it, so names and dates read in full.
- A caller known only by number, or with no caller ID, shows a person glyph rather than
  "+" or a dot.
- Ring on this computer, and the update check in Settings, are switches like every other
  setting.
- Rooms no longer offers "Read the minutes" for a meeting with no minutes.
- Call details no longer offer a recording, and Scheduling no longer has a Recordings
  section, a recording setting or booking notes: District AI keeps no call or meeting
  recordings, and the service no longer offers those features.
- The booking page's Share button matches Copy link beside it.
- Devices names each platform properly (macOS, iOS, Android, Linux) and shows when a
  device was last active as a date.
- A screen opened from one list section (a contact opened from a call) no longer stays
  beside another section's list.

- The app's first scaffold: a sidebar with all sixteen sections of the iPad app, sign-in
  through the website or with Apple, the Overview, and the Account page with this
  account's signed-in devices. The other sections are placeholders until they are
  ported.
- Notifications on this Mac: after sign-in the app asks for permission and registers
  with District AI as a Mac.
- Opening the scheduler's admin in your browser, already signed in.
- Two builds of the same app: one for the Mac App Store, and one for direct download
  that updates itself with Sparkle.
- The app icon, the District AI mark from the iPhone and iPad app on the Mac's icon shape.
- In the direct download, Sign in with Apple is offered on the website's sign-in page
  (beside Google and Microsoft) rather than as a button in the app.
