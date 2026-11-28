# 0006 — Pictures for things

- **Status:** Accepted
- **Date:** 2026-11-28
- **Issue:** #282

## Context

Every row and keepsake looks alike. A picture of the place would give them soul. The app will be
**paid**, so every source has to be free for commercial use, with no key or per-use fee, and the
app must be able to keep what it fetches (it's local-first and works offline).

## Options considered

1. **The owner's own photos.** Free, private, nothing fetched. Always the most personal.
2. **Apple Maps Look Around** (`MKLookAroundSnapshotter`) for cafés and restaurants found through
   Apple Maps. **Rejected.** Reading the Apple Developer Program License Agreement, Attachment 6
   ("Additional Terms for the use of the Apple Maps Service"): §2.5 says Map Data (which includes
   imagery) "may not be cached, pre-fetched, or stored by You or Your Application" beyond a
   temporary and limited basis, after which it must be deleted; §2.2 bars use in "any secondary or
   derived database"; §2.3 bars copying or publicly displaying it. So a Look Around picture can't
   be saved with a thing, kept in a backup, or put on a share card or poster. Showing one live,
   each time, would be allowed but needs a network and still couldn't appear in anything shared.
   (The MapKit documentation pages for the snapshotters could not be read when this was decided;
   if they grant more, this can be revisited. Paid apps are not prohibited by the text, but
   "solely" in §2.6 is ambiguous: confirm with Apple before relying on Apple Maps at all in a
   paid app.)
3. **Wikimedia Commons via Wikidata** (P18 image, P154 logo) for cities, countries, landmarks and
   airlines. Free and keepable. Each file has its own licence (CC0, public domain, CC BY, CC BY-SA;
   Commons disallows non-commercial ones), so showing one needs its author and licence credited,
   and a logo may still be a trademark. **Not built yet.**
4. **Google Places, Brandfetch, Clearbit.** Rejected: paid or restricted.

## Decision

Cover pictures come from **the owner's own photos first** (built: the chosen photo, else the
newest, stuck on the keepsake as a taped polaroid). **Wikimedia Commons** is the only online
source to add next, for cities, countries and airlines, with the credit shown. **Look Around is
not used.** Nothing from Apple Maps imagery is ever stored, backed up or shared.

## Consequences

- Cafés and restaurants get a picture only when the owner has a photo of them (which the photo
  memories now provide), not an automatic street view.
- A cover is the id of one of the thing's own photos, kept in the item's `metadataJSON` next to
  a place's address, so it needs no schema change and travels in backups.
- Wikimedia pictures will need a per-picture credit (author, licence, source link) stored with
  them, and shown on the keepsake's back or the thing's page.
