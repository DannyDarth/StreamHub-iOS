# StreamHub iOS 1.9.7

## New
- YouTube: **SponsorBlock is looked up ahead.** As videos show in a list, StreamHub looks up their SponsorBlock segments (a couple at a time), so a video you open has them already (Settings → YouTube → Look up SponsorBlock for videos on screen).

## Fixed
- YouTube: a video that starts with a sponsor or intro no longer sits on a black, silent screen: it starts right after the segment, and a skip that doesn't take is retried.
- YouTube: a video YouTube holds on a black screen starts again in a fresh player after 5 seconds (as closing and reopening it did), up to twice.
- YouTube: the picture fills the player; it was pushed down, with its bottom under the SponsorBlock bar.
- SponsorBlock lookups can't get stuck on "checking" any more (a time limit on each whole lookup).

## Install
The update banner offers this version: **Get it** can copy the IPA's link or download the IPA for your signing service. Or download **StreamHub-iOS-1.9.7-unsigned.ipa** below. Use the same bundle ID as before so it replaces the app and keeps your settings and sign-ins. The `.sha256` file is its checksum.

The ad-free Twitch servers are run by the TTV LOL PRO / Luminous community and see which channel you open and your IP address.
