# PopBox

PopBox is an iPhone app for organizing Funko Pop! and Hot Wheels collections and finding where each item is stored. PopBox currently opens directly to the Funko inventory. The Hot Wheels garage is temporarily hidden in the app. Organize boxes by series, put figures from different series in the same box, or track figures that have no box.

## Add figures to your collection

1. In **Boxes**, create a box, enter its location, and tap **Add New Funko**.
2. Scan the barcode, then photograph the front of the package. Drag the frame's corners or sides to resize it, or drag the four-arrow icon to move the whole frame.
3. Review the suggested character name, series, and box number. PopBox shows how many stickers it found and lets you confirm, correct, or dismiss each suggestion. You can mark stickers it missed directly on the photo.
4. If you want to attach the official listing, tap **Find Listing on Funko.com** or **Search by Photo in Funko Official** to use the details read from the front of the package. Confirm the product and choose **Save Link and Official Photo** or **Save Link Only**. The photo you took stays with the figure, and the saved official image is available offline.
5. Save the figure and scan the next one. New figures start with **Standard** selected. The size picker also includes **Premium** and supports custom sizes.

Open a saved figure to edit its details, update its photos or stickers, change its box, or open **View on Funko.com**. Use **Search by Logo** to browse related figures and **Sticker Catalog** to manage visual references. When deleting a box, you can keep its figures as **No Box**.

## Organize Hot Wheels

Open **Hot Wheels → Add Car**. Take a front photo with **Scan Package**, use one of the demo samples, or enter the details manually. The camera can suggest a model and series from printed text. Review the model, series, color or variant, box, and compartment before saving.

Tap a saved car to edit it, use the search field to find it by model or storage location, or swipe to delete it. The garage and its photos are stored locally.

## Export to Excel

Go to **Boxes → Export to Excel → Create and Save Excel File**. The `.xlsx` file includes two worksheets:

| Worksheet | Contents |
| --- | --- |
| **Boxes** | Name, series, location, and figure count. Includes empty boxes. |
| **Figures** | Box, series, number, name, size, year, tags, and a Chase checkbox. Includes figures without a box. |

Missing years are left blank. Some versions of Excel and other spreadsheet apps display the Chase checkbox as TRUE or FALSE.

## Run in Xcode

1. Clone this repository and open `PopBox.xcodeproj` in Xcode.
2. Select the **PopBox** scheme and an iOS 17 or later simulator to build and explore the interface.
3. To test barcode scanning and photography, select a compatible iPhone, configure your team in **Signing & Capabilities**, and grant camera access when prompted.

PopBox uses **SwiftUI** for the interface, **SwiftData** for local inventory storage, and **Vision** and **VisionKit** for recognition and scanning. The sticker detector uses text and visual references, with suggestions available for review before saving.

## Documentation

- [Changelog](CHANGELOG.md)
- [Sticker references](STICKER_REFERENCES.md)
