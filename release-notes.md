# StreamHub iOS 1.9.4

## New
- More ways past Twitch ads, each with its own switch in Settings → Twitch (all on):
  - **Ask for streams as you:** when you're signed in on the Twitch tab and every ad-free server has an ad, StreamHub asks Twitch for the stream as you, as twitch.tv does. Twitch usually leaves the opening ad out then, so the stream starts at full quality.
  - **Ad-free copy during ad breaks:** during an ad break, a lower-quality copy of the stream without the ad plays, then it goes back to full quality when the break is over.
  - **Hide ads instead of stopping:** when there's no ad-free stream at all, the stream plays with the ad covered and muted until it's over. The ad is never shown.
- Ad breaks are noticed faster (every 2 seconds), and more kinds of Twitch ads are recognised.
- More ad-free servers (Luminous EU and Asia).

## Fixed
- The Twitch tab no longer plays Twitch's own previews (which could show ads), and channels opened from Twitch's search results play in StreamHub's ad-free player instead of Twitch's.

## Install
The update banner offers this version: **Get it** can copy the IPA's link or download the IPA for your signing service. Or download **StreamHub-iOS-1.9.4-unsigned.ipa** below. Use the same bundle ID as before so it replaces the app and keeps your settings and sign-ins. The `.sha256` file is its checksum.

The ad-free Twitch servers are run by the TTV LOL PRO / Luminous community and see which channel you open and your IP address.
