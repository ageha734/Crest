import SwiftUI

struct BrowserCommandPaletteResultRows: View {
    let model: BrowserCommandPaletteModel
    let group: BrowserCommandPaletteGroup
    /// The rows run from the bottom, the first nearest the field below.
    var listsUpward = false

    var body: some View {
        let selectedIndex = model.selectedResultIndex
        let selectedOpening = model.selectedOpening
        ForEach(listsUpward ? group.items.reversed() : group.items) { item in
            let isSelected = selectedIndex == item.index
            let opening = isSelected ? selectedOpening : .here
            if item.ranked.isProminent {
                BrowserCommandPaletteIntentRow(
                    model: model, item: item, isSelected: isSelected, selectedOpening: opening
                )
                .equatable()
                .id(item.id)
            } else {
                BrowserCommandPaletteResultRow(
                    model: model,
                    item: item,
                    isSelected: isSelected,
                    selectedOpening: opening,
                    namesKind: item.ranked.showsCategory
                )
                .equatable()
                .id(item.id)
            }
        }
    }
}
