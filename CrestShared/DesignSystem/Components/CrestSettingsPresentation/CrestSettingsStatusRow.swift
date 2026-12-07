import SwiftUI

struct CrestSettingsStatusRow<Status: View>: View {
    let title: LocalizedStringResource
    private let status: Status

    init(
        _ title: LocalizedStringResource,
        @ViewBuilder status: () -> Status
    ) {
        self.title = title
        self.status = status()
    }

    var body: some View {
        HStack(
            alignment: .center,
            spacing: CrestSettingsPresentationMetrics.statusSpacing
        ) {
            Text(title)
            Spacer(minLength: 0)
            status
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        // A status shown as a label would otherwise start the row's separator
        // at its own title, partway across the row.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

#if DEBUG
    #Preview("Component") {
        Form {
            CrestSettingsStatusRow("Sync") {
                Label("Up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }.crestSettingsForm().frame(width: 400, height: 150)
    }
#endif
