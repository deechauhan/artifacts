# Architecture decision records

One file per decision: `NNNN-short-title.md`, using [`0000-template.md`](0000-template.md).
Status moves Proposed → Accepted → (Superseded by NNNN).

| ADR | Title | Status | Issue |
|---|---|---|---|
| [0001](0001-minimum-ios-version.md) | Minimum iOS version (iOS 26+) | Accepted | #7 |
| 0002 | Sync strategy: SwiftData + CloudKit vs GRDB + CKSyncEngine | Proposed | Spike in E10 |
| 0003 | Map clustering: MKMapView vs ClusterMap | Superseded by 0007 | Spike in E9 |
| [0004](0004-cabinet-riffle-hand.md) | Cabinet, riffle and hand: how they're built | Accepted (device timings pending, #149) | #148 |
| [0005](0005-photo-insight.md) | Finding keepsakes in your photos, on the phone | Accepted | #267 |
| [0006](0006-pictures-for-things.md) | Pictures for things | Accepted | #282 |
| [0007](0007-atlas-rendering.md) | Atlas rendering: ink, pins and bubbles at thousands of places | Accepted, amended by 0008 | #120, #307 |
| [0008](0008-atlas-unroll.md) | The Atlas unrolls into Apple's map, drawn on the GPU | Accepted | Design pass |
| [0009](0009-accent-inks.md) | A choice of ink | Accepted | Design pass |

Decisions already settled during planning (see `CLAUDE.md`): native SwiftUI, local-first SwiftData,
CloudKit-compatible schema from day one, MapKit for places, bundled Natural Earth polygons, Wikidata
for films (TMDB until #269), photos stored in-app.
