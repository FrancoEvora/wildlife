# Wildlife 3.0 — optics and image measurements

Implemented locally without network requests or model subscriptions.

## Geometry

Thin-lens geometry uses millimetres internally. With effective focal `f`, effective f-number `N`, circle of confusion `c`, and focus distance `s`:

- H = f²/(N c) + f.
- Near = s(H − f)/(H + s − 2f).
- Far = s(H − f)/(H − s), infinity for s ≥ H.
- Field angle = 2 atan(sensor dimension / (2f)).
- Field size at focus = sensor dimension × (s − f)/f.
- Extender: focal and f-number multiply by k; geometric light loss is 2 log₂(k).

No lens breathing, aberration, pupil magnification, MTF or stabilization performance is inferred. Macro calculations are approximate. Subject pixels describe geometric occupancy, not effective resolution.

Primary references consulted:
- Edmund Optics, Understanding Focal Length and Field of View: https://www.edmundoptics.com/knowledge-center/application-notes/imaging/understanding-focal-length-and-field-of-view/
- Edmund Optics, Depth of Field and Depth of Focus: https://www.edmundoptics.com/knowledge-center/application-notes/imaging/depth-of-field-and-depth-of-focus/
- Edmund Optics, System Throughput, f/#, and Numerical Aperture: https://www.edmundoptics.com/knowledge-center/application-notes/imaging/lens-iris-aperture-setting/
- Apple ImageIO EXIF dictionary keys: https://developer.apple.com/documentation/imageio/exif-dictionary-keys

## Measurements

The existing rendered-image pipeline reduces the image to at most 1024 pixels on its longest side. The center is the central 50% of width and height. Periphery excludes that central rectangle (the perimeter of the raster is also excluded for the Laplacian stencil). All values are variance of a four-neighbor luminance Laplacian, not focus probabilities. Clipping proxies are rendered 8-bit luma ≤2 and ≥253. RAW headroom is unknown.

The history stores numerical results explicitly selected by the user, optional equipment linkage, original EXIF values and user-entered focal/aperture/context. Deleting equipment preserves observations and photos. Deleting an observation preserves photos. No sample photos or invented measurements ship with the app.

Burst selection processes at most 24 existing local transfers sequentially and keeps small thumbnails. Optional temporal groups require actual EXIF capture dates, matching camera endpoint and folder, and a gap of at most 2 seconds between adjacent frames. These are selection groups, not verified physical bursts. Ranking is user-selected center detail, whole-frame detail or white clipping; it never asserts eye focus or automatically deletes frames.
