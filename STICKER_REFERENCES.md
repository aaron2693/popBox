# Sticker visual references, v1

Six bundled photographic crops: Chase, Glow in the Dark, GameStop, Hot Topic, FYE, Target.

Source listing: https://www.ebay.com/itm/224598130852
Source photograph: https://i.ebayimg.com/images/g/ivoAAOSwao9hNKgm/s-l1600.jpg
Retrieved 2026-11-15. These are **replacement-sticker photographs**, not an official Funko dataset, and do not authenticate an item. Image/brand rights remain with their respective owners; no redistribution license has been established. Review/replace these reference assets before public distribution.

`Tools/prepare_sticker_references.py` records crop coordinates and reproducibly normalizes the photographed quadrilaterals. Supply the downloaded source image as its argument (Pillow required).

## Recognition

Vision revision-2 feature prints compare contour/text-region crops to bundled references on device. The matcher does not send photographs to a server. A match requires distance below 0.35 and a margin above 0.08 from the next reference. These initial conservative thresholds are not calibrated accuracy estimates; validate against independent physical-box photos, including negatives, lighting, angles, blur and different editions. Feature-print distance is not a confidence percentage.

Users can add one square sample photo per custom sticker, with an optional OCR match word. Samples are saved locally in SwiftData. OCR word matches add the sticker tag; visual matches show a suggested sticker that must be confirmed in the scan form. For custom photos, the initial suggestion cutoff is 0.35 with a 0.06 distance margin between the top two custom labels. This score is not a probability and has not been validated on-device. Adding another sample with the same name replaces its photo.

Up to 90 candidate regions, with a seven-second loop budget. Unmatched logos remain available via OCR/manual entry. Accepted matches add editable toggles and explicitly identified visual evidence to sticker details. Failure of visual recognition does not discard OCR/photo data. Source and coverage are visible in the in-app gallery.

## Validation on 2026-11-15

Xcode device build succeeded. Reference crops inspected and asset manifest checked. Running Vision from the sandboxed terminal failed with CVPixelBufferPool error -6662, so physical-photo accuracy is **not yet verified**. No measured recall/precision is claimed. Acceptance check on iPhone: photograph each supported sticker plus boxes without stickers; confirm correct toggles and visual details, test glare/tilt, retake from the figure editor, and verify saved tags/details after reopening.
