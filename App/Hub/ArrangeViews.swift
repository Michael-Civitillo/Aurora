import AuroraCore
import SwiftUI

/// Stands in for the greeting while the family arranges the board: what to do, a way
/// to undo it all, and the way out. The emergency button stays, since it must always
/// be one touch away.
struct ArrangeHeader: View {
    @Environment(HubModel.self) private var hub
    /// The board being arranged, or nil for the list a phone or a narrow window shows.
    let shape: BoardShape?
    @State private var isConfirmingReset = false

    var body: some View {
        if shape == nil {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    title
                    Spacer(minLength: 8)
                    EmergencyButton(size: 44)
                }
                hint
                HStack(spacing: 12) {
                    resetButton
                    Spacer(minLength: 8)
                    doneButton
                }
            }
        } else {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    title
                    hint
                }
                Spacer(minLength: 12)
                resetButton
                doneButton
                EmergencyButton()
            }
        }
    }

    private var title: some View {
        Text("Arrange your board")
            .font(shape == nil ? Font.title2.weight(.bold) : Font.system(size: 32, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }

    private var hint: some View {
        Text(shape == nil
            ? "Use the arrows to put the tiles in order, and choose how tall each one is."
            : "Drag a tile to move it. Drag the bars between tiles to resize them.")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.subdued)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var resetButton: some View {
        Button("Reset") {
            isConfirmingReset = true
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(!hub.isArranged(shape))
        .confirmationDialog("Put the tiles back the way Aurora had them?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Reset the layout", role: .destructive) {
                withAnimation(.snappy(duration: 0.35)) {
                    hub.resetArrangement(shape)
                }
            }
        }
    }

    private var doneButton: some View {
        Button("Done") {
            hub.stopArranging()
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

/// A tile as a short row while the list is arranged, so the whole list can be seen at
/// once: arrows move it up and down, and a menu sets how tall it is.
struct ArrangeRow: View {
    @Environment(HubModel.self) private var hub
    let module: any HubModule

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                name
                Spacer(minLength: 4)
                heightMenu
                moveButtons
            }
            // A window too narrow for one line, such as an iPad's Slide Over.
            VStack(alignment: .leading, spacing: 10) {
                name
                HStack(spacing: 10) {
                    heightMenu
                    Spacer(minLength: 4)
                    moveButtons
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard(cornerRadius: 22, tint: module.tint)
    }

    private var name: some View {
        HStack(spacing: 10) {
            IconChip(symbol: module.symbol, tint: module.tint, size: 36)
            Text(module.title)
                .font(.headline)
                .lineLimit(1)
        }
    }

    private var heightMenu: some View {
        let current = hub.listHeight(for: module)
        return Menu {
            Picker("Height", selection: height) {
                ForEach(TileHeight.allCases, id: \.self) { choice in
                    Text(choice.title).tag(choice)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(current.title)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Color.primary.opacity(0.1), in: Capsule())
        }
        .accessibilityLabel("Height of the \(module.title) tile")
        .accessibilityValue(current.title)
    }

    /// The tile's height in the list. Choosing the height it would have anyway forgets
    /// the choice, so a list set back by hand counts as untouched.
    private var height: Binding<TileHeight> {
        let id = module.id
        let usual = TileHeight(weight: module.boardWeight)
        return Binding(
            get: { hub.settings.board.listHeights[id] ?? usual },
            set: { chosen in
                hub.update { settings in
                    settings.board.listHeights[id] = chosen == usual ? nil : chosen
                }
            }
        )
    }

    private var moveButtons: some View {
        HStack(spacing: 6) {
            moveButton(by: -1)
            moveButton(by: 1)
        }
    }

    private func moveButton(by step: Int) -> some View {
        let id = module.id
        let canMove = hub.settings.canMoveModule(id, by: step)
        return Button {
            withAnimation(.snappy(duration: 0.3)) {
                hub.update { $0.moveModule(id, by: step) }
            }
        } label: {
            Image(systemName: step < 0 ? "chevron.up" : "chevron.down")
                .font(.headline.weight(.bold))
                .frame(width: 44, height: 40)
                .background(Color.primary.opacity(0.1), in: Capsule())
                .opacity(canMove ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!canMove)
        .accessibilityLabel(step < 0 ? "Move \(module.title) up" : "Move \(module.title) down")
    }
}
