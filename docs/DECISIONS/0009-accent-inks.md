# 0009 — A choice of ink

- **Status:** Accepted
- **Date:** 2026-12-01
- **Issue:** the design pass (see the PR)
- **Amends:** CONCEPT.md §3 (Aubergine & Saffron)

## Context

Plum is the brand's ink everywhere: buttons, links, ranks, the ā seal, visited countries. The
owner: "I don't think every person would want to see a purple map or purple theme."

## Decision

**A short, curated list in Settings → Ink**: Plum (the default), Ink blue, Jade, Terracotta,
Graphite and Rose. Each is a light and dark shade, a pale wash, and a Night globe (sea, land,
backdrop). A free colour picker was turned down: most colours fail as text on some paper.

- `Palette.brand` and `Palette.plumWash` read the chosen ink from `InkStore`, an `@Observable`
  store. Every view drawing in them observes the choice, so changing it redraws the app in place.
- Keepsakes keep their collections' inks, saffron stays the macron's spark, and the aubergine
  field (icon, onboarding, share cards) stays as the ā's identity.
- `AccentInkTests` holds every ink to WCAG AA: as text on every paper and its own wash, under
  `onBrand`, and the text and collection inks on its wash, light and dark.

## Consequences

- An ink added later must pass the same tests.
- The app icon stays plum; matching alternate icons are a possible follow-up.
