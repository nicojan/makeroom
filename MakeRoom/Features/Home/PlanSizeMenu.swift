import MakeRoomCore
import SwiftUI

/// The pencil next to the plan size: common plans, a custom size, or no plan size at all.
struct PlanSizeMenu: View {
    let plan: Int64?
    let onChange: (Int64?) -> Void
    @State private var askingCustom = false
    @State private var customText = ""
    @State private var customInvalid = false

    var body: some View {
        Menu {
            ForEach(AppSettings.planTiers, id: \.self) { tier in
                Button(PlanSize.label(tier)) { onChange(tier) }
            }
            Button("Other size…") {
                customText = ""
                askingCustom = true
            }
            if plan != nil {
                Button("Don’t show a plan size", role: .destructive) { onChange(nil) }
            }
        } label: {
            label
        }
        .accessibilityIdentifier(AXID.homePlan)
        .alert("Plan size in GB", isPresented: $askingCustom) {
            TextField("For example 100", text: $customText).keyboardType(.decimalPad)
            Button("Save") {
                if let bytes = PlanSize.parseGB(customText) { onChange(bytes) } else { customInvalid = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type how many GB of iCloud storage you pay for. You can find this in Settings. Tap your name, then iCloud. You can skip this.")
        }
        .alert("That doesn’t look like a size", isPresented: $customInvalid) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Type a number of 1 or more, like 100.")
        }
    }

    @ViewBuilder private var label: some View {
        if let plan {
            HStack(spacing: 6) {
                Text("of \(PlanSize.label(plan))").font(.title3)
                Image(systemName: "pencil").accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("of \(PlanSize.label(plan)). Change plan size"))
        } else {
            Text("Add your plan size")
                .font(.body.weight(.semibold))
                .frame(minHeight: 44)
        }
    }
}
