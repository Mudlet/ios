# Where the app differs from Mudlet desktop

Mudlet desktop is the reference for anything a script or a game can see. A gap is closed upstream, carried here as a
patch until Mudlet/Mudlet has it, or in the app's renderer, and never with an iOS-only Lua function or event. What is
left here differs on purpose. Each entry says what differs, why matching the desktop would be worse, and where the
behaviour is described. A pull request that adds a difference adds its entry; one that takes a difference away removes
it.

## Labels

- A border whose colour the sheet does not name (`border: 2px solid`, or `border-width` and `border-style` alone) is
  drawn in the text's colour, the sheet's `color` or else the app's; Qt draws it black whatever the `color`. One it
  names but Qt reads no colour off (`border: 2px solid none`) is drawn as Qt draws it, in the sheet's `color`, or clear
  where it has none (`LabelStyle.borderColor`). A black frame in dark mode would not show, and the text's colour is
  what a frame with no colour has in CSS and in the browsers that scripts' authors test their sheets in. As on Android
  (its `docs/divergences.md`, "Labels and TalkBack").
- A border whose top edge is left native (`border: 2px solid red; border-top-style: native`) is not drawn on a label,
  a text box or a bar, and leaves its content no room, as on the desktop; where the sheet also has a background, Qt
  draws the other edges, in their style (`LabelStyle.drawnBorderWidth`). The app draws one border for all four edges,
  and a native top edge is what Qt draws no border of where the sheet draws nothing else. As on Android.
