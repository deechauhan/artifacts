# 0007 — Atlas rendering: ink, pins and bubbles at thousands of places

- **Status:** Accepted (device timings pending, #149); amended by [0008](0008-atlas-unroll.md)
- **Date:** 2026-11-29
- **Issue:** #120 (spike), built in #307
- **Supersedes:** 0003 (map clustering: MKMapView vs ClusterMap)

## Context

The Atlas shows everything you've savoured in one view: every country you've been to washed in
ink, and every place (café, restaurant, city…) pinned in its collection's colour, at every zoom
(#307). A heavy user has thousands of places (the stress set is 5,000) and up to 195 inked
countries. Three styles share this: a hand-drawn ink globe (the default), Apple's map, and its
satellite imagery. SwiftUI's `Map` has no clustering API, which is why ADR-0003 asked whether to
wrap `MKMapView` (its clustering) or adopt ClusterMap.

## Options considered

1. **`MKMapView` wrapper with `MKClusterAnnotation`** — clustering for free, but a UIKit island
   inside a SwiftUI app: two annotation systems, two tap paths, and the overlays redone as
   `MKPolygonRenderer`s. The globe style couldn't use it at all.
2. **ClusterMap (third-party)** — quadtree clustering for SwiftUI `Map`; a dependency for one
   screen, and again nothing for the globe.
3. **Our own grouping over SwiftUI `Map`, and a Canvas globe** — a fixed world grid about a
   seventh of the view across, then neighbouring bubbles merged so none overlap; the same place
   list feeds the globe, drawn as dots in a `Canvas`.
4. **Pre-rendered pin images (snapshots)** — the spike's other question: render mini keepsake
   pins once and show images rather than views.

## Decision

**Option 3.** `AtlasLogic.places` turns items into plain values once per change;
`AtlasLogic.clusters` groups them for the map's current region: a grid fixed to the world (so a
bubble doesn't jump as the map pans) at `clusterCells` (7) cells across, then the biggest bubble
first takes in any neighbour closer than about a cell. However many places there are, the map
hosts at most about (7 + 1)² ≈ 64 annotations: tested with 5,000 places at world and city zoom
(`fiveThousandPlacesGroupIntoAHandfulOfBubbles`). Zoomed in far enough, every place stands alone.
Tapping a bubble zooms to its bounding region.

Countries are ink: `MapPolygon`s from the bundled Natural Earth outlines, built once per country
and cached (`AtlasRingCache`, #53), so they're there offline and cost nothing to recompute.

The globe is the stamp pad's ink globe (`GlobeRenderer`) given colours (`GlobeColours`: Paper,
Night, Ocean, Pop), with each place a dot drawn in the same `Canvas` pass. While it moves it draws
the coarse outlines, as the stamp pad does. Pins are plain views: with at most ~64 hosted at once,
pre-rendered pin images (option 4) aren't needed; that becomes a question only if the device
timings say so.

## Consequences

- One code path for grouping, tested without a map; no UIKit wrapper and no dependency. ADR-0003
  is settled by this.
- The globe draws every dot every frame. At 5,000 places that's 5,000 small ellipses per frame
  while rolling: cheap next to the country outlines, but unmeasured on device. #149 records it
  with the cabinet's timings; if it misses the budget, the globe draws only the dots facing you
  in the coarse pass, or groups them like the map.
- Map and Satellite use `elevation: .realistic`, so zoomed out they're a 3D globe too, and the
  satellite globe shows the night side.
- Follow-ups: device frame timings for the globe roll and the map at 5,000 places (#149).
