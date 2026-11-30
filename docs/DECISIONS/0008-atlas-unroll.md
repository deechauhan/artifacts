# 0008 — The Atlas unrolls into Apple's map, drawn on the GPU

- **Status:** Accepted
- **Date:** 2026-12-01
- **Issue:** the design pass (see the PR), tested on TestFlight 147.2–147.4
- **Amends:** 0007 (Atlas rendering)

## Context

The owner found rolling and unrolling the Atlas "really bad". On a clean build of main the
unroll ran a short morph in the stamp pad's grey colours without the pins, then froze for 0.81 s
handing over to Apple's map, which at that zoom drew its own 3D globe (`elevation: .realistic`).
Rolling up was a fade. Time Profiler showed why the hand-over froze: SwiftUI rebuilt every
country `MapPolygon` (hundreds of rings, each resolving a light/dark colour) whenever anything on
the Atlas changed, because the map view held closures it couldn't compare.

## Decision

1. **One morph, both ways.** `AtlasMorphRenderer` draws the globe `progress` of the way to a flat
   map in Apple's own Mercator projection, framed exactly as the map then shows it
   (`AtlasFlatFrame`, its `mapRect`). The globe's colours, pins and routes travel with the land.
   Rolling up runs it backwards from the map's visible rect, easing the map out first if it's
   zoomed in. It's timed by a `TimelineView`, not a timer.
2. **Apple's map is flat** (`elevation: .flat`), so the unroll ends on a map, not another globe.
3. **The map only redraws when its data changes.** `AtlasMapView` is `Equatable` on what it
   draws, its ink is a fixed colour per appearance, and countries are drawn from
   `AtlasLogic.mapRings` (islands too small to see dropped, points within ~2 km merged). Pins are
   added once the map shows, not during the morph.
4. **The map is made when an unroll starts, not kept under the globe** (kept there, it never let
   the app go idle). The morph's clock starts once it's made, so starting it never costs the
   animation frames.
5. **The globe and the morph are shapes, not a `Canvas`**: a handful of combined paths a frame
   (`InkLayer`: all the land in one, the visited countries one per ink, the borders in one), which
   the GPU fills. The `Canvas` was rasterised on the CPU, hundreds of fills a frame.
6. The globe's outlines are built off the main thread at launch.

## Consequences

- The unroll now pauses about 0.4 s (simulator) before it moves while Apple's map starts up, then
  never drops a frame longer than 0.14 s. Device timings stay with #149.
- Satellite is `.hybrid(elevation: .flat)`: no 3D terrain or night side any more.
- At a city's zoom a country's ink is only a tint (0.1), so the streets show.
