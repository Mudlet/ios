# App icon

The app icon is Mudlet's logo, the stone arch looking out on a day sky and green hills, over a radial gradient of the
sky Mudlet/android's launcher icon uses, `#5CC3EC` at the centre to `#17549A` at the edge. It is one 1024 × 1024
image without transparency, `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`, from which Xcode makes
every size. It is a placeholder: there is no dark or tinted variant yet.

## Making it

The PNG is Mudlet's SVG rendered by Chromium at 800 × 800, centred on the gradient, with the alpha channel dropped
(ImageMagick: `convert raw.png -alpha off -strip PNG24:AppIcon.png`). The page rendered is:

```html
<div style="width:1024px;height:1024px;background:radial-gradient(circle at 50% 50%,#5CC3EC 0%,#17549A 72%);
  display:flex;align-items:center;justify-content:center"><img src="mudlet.svg" style="width:800px;height:800px"></div>
```

## Provenance and licence

- **Source**: `mudlet.svg` at the root of [Mudlet/Mudlet](https://github.com/Mudlet/Mudlet), commit `bfc932d`
  (14 November 2026), as for Mudlet/android's launcher icon (its `docs/launcher-icon.md`).
- **Author**: Thorsten Wilms, whom Mudlet's About dialog credits with designing "our beautiful logo".
- **Licence**: Mudlet/Mudlet is licensed GPL-2.0-or-later, and the logo is distributed in it with no licence of its
  own. The icon here is a derivative of that GPL-distributed SVG, for the Mudlet project's own app. Whether the logo
  is meant to be under the GPL or held apart, as a project mark, is for Mudlet's maintainers to confirm.
