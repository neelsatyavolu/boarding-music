# Gate: shared design system for AirportSwitch and Boarding Music

Airport wayfinding signs: charcoal panels, white lettering, one signal yellow.

- Colour: canvas `#17191C`, panel `#202327`, hover `#2A2E33`, line `#363B41`, field border `#7D858E`,
  ink `#F5F5F2`, muted `#AEB4BB`, signal `#FFC72C` with ink-on-signal `#17191C`.
  State only: ok `#6FD39A`, danger `#FF8A7A`. Logo plates are `#FFFFFF`.
- Yellow means one thing: the active item or the single main action. Never decoration.
- Type: Bahnschrift (DIN, built into Windows) for names, codes, titles and buttons. Segoe UI for sentences.
  On a Mac: DIN Alternate and San Francisco.
  Sizes 26 / 18 / 14 / 12. Sentence case everywhere.
- Shape: 4px corners on controls and plates. Panels run edge to edge and are split by lines, not boxed cards.
- Controls at least 40px high, always with a visible yellow or white focus outline.
- Motion: only fades of sound and progress. No decorative animation.
- Boarding Music: the two sections are the page title (26, white when open). Pack cards share the tile's shape with a strip of up to four logos.
