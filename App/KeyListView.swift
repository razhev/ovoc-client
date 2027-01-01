import SwiftUI
import NetworkExtension

struct KeyListView: View {
    @ObservedObject var tunnel: TunnelManager
    @Environment(\.dismiss) private var dismiss
    @State private var showingImport = false
    @State private var renaming: VPNKeyInfo?
    @State private var deleting: VPNKeyInfo?
    @State private var name = ""
    @State private var error: String?

    private var stage: StoveStage {
        switch tunnel.status {
        case .invalid: return .lostProfile
        case .connected: return .on
        case .connecting: return .connecting
        case .reasserting: return .reconnecting
        case .disconnecting: return .stopping
        default: return .off
        }
    }

    var body: some View {
        GeometryReader { geo in
            let height = min(geo.size.width * 0.58, geo.size.height * 0.28)
            ZStack(alignment: .top) {
                Pk.smetana
                SceneView(phase: stage.scene)
                    .frame(height: height + 32)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    Color.clear.frame(height: height)
                    PanelEdge()
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            PkChip(icon: stage.chipIcon, text: stage.chip, fill: stage.chipFill)
                            if tunnel.profileOperationInProgress {
                                ProgressView().tint(Pk.izrazets)
                            }
                        }
                        HStack {
                            PkHeading(text: Text("Мои ключи"), size: 37)
                            Spacer()
                            Button { dismiss() } label: {
                                Image(systemName: "xmark").font(.system(size: 18, weight: .semibold))
                            }
                            .buttonStyle(PkRoundButtonStyle())
                            .accessibilityLabel(Text("Закрыть"))
                            .disabled(tunnel.profileOperationInProgress)
                        }
                        ScrollView {
                            VStack(alignment: .leading, spacing: 15) {
                                if let message = tunnel.keyListError {
                                    Text(verbatim: message)
                                    Button("Повторить") { Task { await tunnel.reloadKeys() } }
                                        .buttonStyle(PkSmallButtonStyle())
                                        .disabled(tunnel.profileOperationInProgress)
                                } else if !tunnel.canEditKeys && !tunnel.profileOperationInProgress {
                                    Text("Чтобы изменить ключи, отключите VPN и дождитесь завершения операции.")
                                }
                                ForEach(Array(tunnel.keys.enumerated()), id: \.element.id) { index, key in
                                    row(key, index: index, selected: key.id == tunnel.activeKey?.id)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 10)
                            .font(.pkText(15))
                            .foregroundStyle(Pk.zola)
                        }
                        Button { showingImport = true } label: {
                            Label("Добавить ключ", systemImage: "plus")
                        }
                        .buttonStyle(PkButtonStyle(height: 60))
                        .disabled(!tunnel.canEditKeys)
                        .padding(.bottom, geo.safeAreaInsets.bottom + 16)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 6)
                    .background(Pk.smetana)
                }
            }
            .ignoresSafeArea()
        }
        .task {
            await tunnel.reloadKeys()
            if tunnel.keys.isEmpty && tunnel.keyListError == nil { dismiss() }
        }
        .sheet(isPresented: $showingImport) { ImportView(tunnel: tunnel) }
        .alert("Переименовать ключ", isPresented: isPresented($renaming), presenting: renaming) { key in
            TextField("Название ключа", text: $name)
            Button("Сохранить") { run { try await tunnel.renameKey(key.id, to: name) } }
                .disabled(VPNKeyRing.validName(name) == nil || !tunnel.canEditKeys)
            Button("Отмена", role: .cancel) {}
        } message: { _ in
            Text("Введите название от 1 до 64 символов.")
        }
        .alert("Удалить ключ?", isPresented: isPresented($deleting), presenting: deleting) { key in
            Button("Удалить", role: .destructive) {
                run {
                    try await tunnel.deleteKey(key.id)
                    if tunnel.keys.isEmpty { dismiss() }
                }
            }
            .disabled(!tunnel.canEditKeys)
            Button("Отмена", role: .cancel) {}
        } message: { key in
            deletionMessage(key)
        }
        .alert("Не удалось изменить ключи", isPresented: isPresented($error)) {
            Button("Закрыть", role: .cancel) {}
        } message: { Text(verbatim: error ?? "") }
    }

    private func deletionMessage(_ key: VPNKeyInfo) -> Text {
        if tunnel.keys.count == 1 {
            return Text("«\(key.name)» — последний ключ. Профиль VPN и настройки «Без VPN» будут удалены. Для подключения понадобится снова импортировать ключ.")
        }
        if tunnel.activeKey?.id == key.id, let next = tunnel.keys.first(where: { $0.id != key.id }) {
            return Text("После удаления «\(key.name)» активным станет «\(next.name)». Для восстановления удалённого ключа потребуется повторный импорт.")
        }
        return Text("Чтобы восстановить «\(key.name)», понадобится снова импортировать ключ.")
    }

    private func row(_ key: VPNKeyInfo, index: Int, selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        let ink = tunnel.canEditKeys || selected ? Pk.sazha : Pk.zola
        return HStack(spacing: 0) {
            Button {
                guard !selected else { return }
                run { try await tunnel.selectKey(key.id) }
            } label: {
                HStack(spacing: 10) {
                    KeySack(index: index)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: key.name)
                            .font(.pkText(18, .semibold))
                            .foregroundStyle(ink)
                            .multilineTextAlignment(.leading)
                        if key.name != key.serverIP {
                            Text(verbatim: key.serverIP)
                                .font(.pkMono(14))
                                .foregroundStyle(Pk.zola)
                        }
                    }
                    Spacer(minLength: 0)
                    Circle()
                        .fill(selected ? Pk.izrazets : Pk.muka)
                        .overlay(Circle().strokeBorder(selected ? Pk.sazha : Pk.zola, lineWidth: 2))
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Pk.muka)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .accessibilityHidden(true)
                }
                .padding(.leading, 12)
                .padding(.vertical, 12)
                .frame(minHeight: 76)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            Menu {
                Button {
                    name = key.name
                    renaming = key
                } label: { Label("Переименовать", systemImage: "pencil") }
                Button(role: .destructive) { deleting = key } label: {
                    Label("Удалить", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Pk.izrazets)
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Действия с ключом «\(key.name)»"))
        }
        .background {
            ZStack {
                shape.fill(ink).offset(y: 4)
                shape.fill(selected ? Pk.medTint : (tunnel.canEditKeys ? Pk.muka : Pk.mukaTint))
                shape.strokeBorder(ink, lineWidth: 2)
            }
        }
        .disabled(!tunnel.canEditKeys)
    }

    private func isPresented<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        Task { @MainActor in
            do { try await operation() }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct KeySack: View {
    let index: Int

    var body: some View {
        let style = index % 3
        let color = [Pk.ryabina, Pk.izrazets, Color(hex: 0xBD7419)][style]
        let sack = SVGPath(d: "M18 14 Q13 7 17 3 Q24 10 31 3 Q36 6 30 14 C44 23 48 41 39 47 Q26 54 10 48 C0 44 3 24 18 14 Z",
                           box: CGSize(width: 48, height: 54))
        ZStack {
            sack.fill(Color(hex: 0xE4D2B0))
            sack.stroke(Pk.sazha, style: StrokeStyle(lineWidth: 2.25, lineJoin: .round))
            Capsule().fill(color).overlay(Capsule().strokeBorder(Pk.sazha, lineWidth: 1.8))
                .frame(width: 19, height: 6).offset(y: -12)
            Image(systemName: ["heart.fill", "sparkle", "star.fill"][style])
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 23, height: 19)
                .background(RoundedRectangle(cornerRadius: 4).fill(Pk.muka))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Pk.sazha, lineWidth: 1.8))
                .rotationEffect(.degrees(-6))
                .offset(y: 7)
        }
        .frame(width: 46, height: 52)
        .accessibilityHidden(true)
    }
}
