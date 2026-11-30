# 0005 — Finding keepsakes in your photos, on the phone

- **Status:** Accepted
- **Date:** 2026-11-30
- **Issue:** #267 (spike), built through #279, #290, #297–#299, #306, #309, #332–#337

## Context

The owner wanted the app to find cafés, restaurants, flights, films and trips in their photo
library rather than have every keepsake typed in. The constraints are the app's: everything on
the phone (no server, no analytics), free sources only, and nothing added without a tap. The
spike (#267) asked whether on-device Vision, MapKit and Apple's on-device model could do it well
enough, and what shape the real feature should take.

## What we learned (the owner's library, TestFlight 125.x)

- **Trips** from where and when photos were taken are reliable, once three things are fixed. The
  three photos had to be within 40 km of each other, so road trips were dropped: they're now
  counted per country (#309). Home is never a trip (#275, #315). Camera photos with no location
  borrow one from a phone photo within 3 hours, or get a guess to confirm (#332).
- **Cafés and restaurants** were found well where the photos showed the food and a place was
  near. They were wrong when the nearest place wasn't the one: a pizza called McDonald's,
  chopsticks called a Greek place, a restaurant upstairs taken for the one below. Two fixes:
  cross-checking what the photos show against the place (#335), and choosing from what it
  considered before keeping (#336).
- **Flights and films** read well from boarding passes and tickets (Vision text), stills and
  videos alike (#299).
- **iCloud** holds most of a real library (Optimise iPhone Storage). Reading only what's on the
  phone missed most moments; reading previews or medium downloads on Wi-Fi fixed it (#306), at
  the cost of time. The scan now says what it's doing (#337).
- **The model is worth it.** Rules alone named the nearest place. The model weighs the food,
  text and places and explains itself. It's held to the evidence: a name it gives must be among
  the nearby places or the text, or it's dropped.

## Decision

**Go.** Photo memories are a feature, not Labs:

1. **Whole library, in the background, resumable** (#290). Newest first, saved every few moments,
   carried on while charging, then only new photos. Trips come from place and time; content from
   up to three photos (or three frames of a video) per moment.
2. **Evidence, then judgement.** Vision labels and text, then MapKit's points of interest nearby
   when the labels or text suggest something, then rules, then Apple's on-device model where
   there is one. It's given text and labels, never images, and has the last word, grounded in
   the evidence.
3. **One quiet stream in the Journal** (#297). The card appears only while memories wait, one
   at a time, newest first. Each says why, and offers what else it considered and Not this.
   Nothing is kept without a tap.
4. **Honest about itself.** Places in your photos (#309) says why each trip is or isn't
   offered. Check a photo (#334) says what the app makes of any one photo. Labs stays in Settings
   as the place to see how it decides.

## Consequences

- No accuracy numbers were measured systematically. The owner's corrections drove the fixes
  above, and Check a photo is how the next ones get found. A measured pass (right, wrong, missed
  over 90 days) can be added to Labs if accuracy needs tracking.
- Scans of a big iCloud library take a while and use Wi-Fi. They run in the background while
  charging, and can be paused.
- Memories found before a fix keep their old guess; Start over looks again.
