import ServiceManagement
import SwiftUI

/// メインウィンドウ。左にセッション一覧、右に選んだセッションの詳細。
/// ↑↓ / j k で選択を動かし、x → y で一覧から消せる（ターミナル版の cs と同じキー）。
/// 右ペインは、待ち時間用のミニゲームにも切り替えられる。
struct MainWindow: View {
    let store: SessionStore
    let windows: WindowManager
    @State private var selectedID: String?
    @State private var playing = false
    @State private var game = Game2048()
    /// 「一覧から消しますか？」を出している間 true。詳細の帯と x キーで共有する。
    @State private var confirmingDismiss = false
    @FocusState private var listFocused: Bool

    /// 表示順に並べた全セッション（キー操作の移動先を決めるのに使う）
    private var ordered: [Session] { store.grouped.flatMap(\.sessions) }

    private var zoom: CGFloat { windows.zoom }

    private var selected: Session? {
        guard let id = selectedID else { return nil }
        return store.sessions.first { $0.id == id }
    }

    var body: some View {
        HStack(spacing: 0) {
            SessionListPane(store: store, windows: windows, selectedID: $selectedID, playing: $playing)
                .frame(width: 360 * zoom)
            Rectangle().fill(Theme.line).frame(width: 1)
            Group {
                if playing {
                    GameView(game: game) { playing = false }
                } else if let session = selected {
                    SessionDetailView(store: store, session: session, confirming: $confirmingDismiss) {
                        dismiss(session)
                    }
                    .id(session.id)
                } else {
                    EmptyDetail()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 460)
        .background(Theme.background)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .environment(\.zoom, zoom)
        .focusable()
        .focused($listFocused)
        .focusEffectDisabled()
        .onKeyPress { press in
            // ゲーム中のキーはゲーム側が受ける。ここまで来ても一覧は動かさない。⌘ 付きはメニューに任せる
            guard !playing, !press.modifiers.contains(.command) else { return .ignored }
            let char = press.characters.lowercased()
            if confirmingDismiss {
                // 確認中は全キーをここで食う。y だけが消し、ほかのキーはやめる（cs と同じ）
                if char == "y", let session = selected { dismiss(session) }
                confirmingDismiss = false
                return .handled
            }
            switch press.key {
            case .upArrow: move(-1)
            case .downArrow: move(1)
            default:
                switch char {
                case "k": move(-1)
                case "j": move(1)
                case "x" where selected != nil: confirmingDismiss = true
                default: return .ignored
                }
            }
            return .handled
        }
        .onAppear(perform: keepSelection)
        .onChange(of: store.sessions) { keepSelection() }
        .onChange(of: selectedID) { confirmingDismiss = false }
        // ゲームを閉じたら、キー操作を一覧に戻す
        .onChange(of: playing) { _, on in
            confirmingDismiss = false
            if !on { listFocused = true }
        }
    }

    /// 一覧から消す。消したのが選択中なら、選択を次（無ければ前）のセッションへ寄せる（cs と同じ）
    private func dismiss(_ session: Session) {
        let list = ordered
        if session.id == selectedID, let i = list.firstIndex(where: { $0.id == session.id }) {
            selectedID = i + 1 < list.count ? list[i + 1].id : i > 0 ? list[i - 1].id : nil
        }
        confirmingDismiss = false
        store.dismiss(session)
    }

    /// 選択中のセッションが消えたら（または未選択なら）先頭を選ぶ
    private func keepSelection() {
        if let id = selectedID, store.sessions.contains(where: { $0.id == id }) { return }
        selectedID = ordered.first?.id
    }

    private func move(_ delta: Int) {
        let list = ordered
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selectedID } ?? 0
        let next = min(max(current + delta, 0), list.count - 1)
        selectedID = list[next].id
    }
}

private struct EmptyDetail: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.stack")
                .scaledFont(30, weight: .light)
            Text("セッションを選ぶと、プロンプトと返答が表示されます")
                .scaledFont(12.5)
        }
        .foregroundStyle(Theme.textTertiary)
    }
}

// MARK: - 一覧

private struct SessionListPane: View {
    let store: SessionStore
    @Bindable var windows: WindowManager
    @Binding var selectedID: String?
    @Binding var playing: Bool
    @Environment(\.zoom) private var zoom

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.line).frame(height: 1)
            if store.sessions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .scaledFont(26, weight: .light)
                    Text("動いているセッションはありません")
                        .scaledFont(12.5)
                }
                .foregroundStyle(Theme.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(store.grouped, id: \.group) { entry in
                                GroupSection(store: store, group: entry.group, sessions: entry.sessions,
                                             selectedID: $selectedID, playing: $playing)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                    }
                    .scrollIndicators(.never)
                    .onChange(of: selectedID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                    }
                }
            }
            Rectangle().fill(Theme.line).frame(height: 1)
            ListFooter()
        }
    }

    /// 上端はタイトルバーを隠しているので、信号機ボタンの分だけ左を空ける
    private var header: some View {
        HStack(spacing: 6) {
            ForEach(store.grouped, id: \.group) { entry in
                CountChip(group: entry.group, count: entry.sessions.count)
            }
            Spacer(minLength: 0)
            IconButton(symbol: windows.pinned ? "pin.fill" : "pin",
                       help: windows.pinned ? "固定をやめる（よそをクリックしたら引っ込める）"
                                            : "固定する（よそをクリックしても引っ込めない）") {
                windows.pinned.toggle()
            }
            IconButton(symbol: "gearshape", help: "設定（⌘,）") { windows.showSettings() }
            IconButton(symbol: playing ? "gamecontroller.fill" : "gamecontroller",
                       help: playing ? "詳細に戻る" : "ミニゲーム（2048）") { playing.toggle() }
        }
        .padding(.leading, 84)
        .padding(.trailing, 14)
        .frame(height: 48 * zoom)
    }
}

private struct CountChip: View {
    let group: SessionGroup
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: group.symbol)
                .scaledFont(9.5)
            Text("\(count)")
                .scaledFont(11, weight: .semibold, monospacedDigit: true)
        }
        .foregroundStyle(group.color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(group.color.opacity(0.16), in: Capsule())
        .help(group.title)
    }
}

private struct GroupSection: View {
    let store: SessionStore
    let group: SessionGroup
    let sessions: [Session]
    @Binding var selectedID: String?
    @Binding var playing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(group.color).frame(width: 6, height: 6)
                Text(group.title.uppercased())
                    .foregroundStyle(Theme.textSecondary)
                Text("\(sessions.count)")
                    .foregroundStyle(Theme.textTertiary)
            }
            .scaledFont(11, weight: .semibold)
            .padding(.leading, 4)

            ForEach(sessions) { session in
                SessionRow(store: store, session: session, group: group,
                           selected: session.id == selectedID && !playing) {
                    selectedID = session.id
                    playing = false
                }
                    .id(session.id)
            }
        }
    }
}

private struct SessionRow: View {
    let store: SessionStore
    let session: Session
    let group: SessionGroup
    let selected: Bool
    let onSelect: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(group.color)
                .frame(width: 3)
                .opacity(selected ? 1 : 0.75)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.projectName)
                        .scaledFont(13, weight: .semibold)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if group == .idle || group == .kept {
                        Text(session.state.label)
                            .scaledFont(10, weight: .medium)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.08), in: Capsule())
                    } else if session.kept {
                        Image(systemName: SessionGroup.kept.symbol)
                            .scaledFont(10)
                            .foregroundStyle(SessionGroup.kept.color)
                            .help("キープ中")
                    }
                    StaleNote(store: store, session: session)
                        .scaledFont(10.5)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    RelativeTimeText(store: store, date: session.updatedDate)
                        .scaledFont(11, monospacedDigit: true)
                        .foregroundStyle(Theme.textTertiary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(session.parentPath.isEmpty ? " " : session.parentPath)
                        .lineLimit(1)
                        .truncationMode(.head)
                    if !session.repo.isEmpty {
                        Spacer(minLength: 0)
                        RepoLabel(repo: session.repo)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .layoutPriority(1)
                    }
                }
                .scaledFont(10.5)
                .foregroundStyle(Theme.textTertiary)

                if !session.promptSummary.isEmpty {
                    Text(session.promptSummary)
                        .scaledFont(12)
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .lineLimit(2)
                        .padding(.top, 2)
                }
                if !session.intent.isEmpty {
                    Label(session.intent, systemImage: "flag.fill")
                        .scaledFont(11)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                if session.state == .subagent, session.subagentCount > 0 {
                    Label("サブエージェント \(session.subagentCount)件", systemImage: "person.2.fill")
                        .scaledFont(11)
                        .foregroundStyle(SessionGroup.subagent.color)
                        .lineLimit(1)
                }
                ForEach(session.watches, id: \.kind) { w in
                    Label("\(w.kind) \(w.count)件", systemImage: SessionGroup.watching.symbol)
                        .scaledFont(11)
                        .foregroundStyle(SessionGroup.watching.color)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Theme.surfaceSelected : hovering ? Theme.surfaceHover : Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selected ? group.color.opacity(0.55) : .clear, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering = $0 }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("パスをコピー") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(session.cwd, forType: .string)
            }
            Button(session.kept ? "キープを外す" : "キープする") { store.setKept(session, !session.kept) }
            Divider()
            Button("一覧から消す", role: .destructive) { store.dismiss(session) }
        }
    }
}

// MARK: - フッタ

private struct ListFooter: View {
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @Environment(\.zoom) private var zoom

    var body: some View {
        HStack(spacing: 10) {
            Toggle("ログイン時に起動", isOn: $launchAtLogin)
                .toggleStyle(.checkbox)
                .scaledFont(11)
                .foregroundStyle(Theme.textSecondary)
                .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
            if let loginError {
                Text(loginError)
                    .scaledFont(10)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
            Spacer()
            if zoom != 1 {
                Text("\(Int((zoom * 100).rounded()))%")
                    .scaledFont(10.5, monospacedDigit: true)
                    .foregroundStyle(Theme.textTertiary)
                    .help("⌘0 で元の大きさに戻す")
            }
            Text("↑↓ で選択 · x で消す")
                .scaledFont(10.5)
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 14)
        .frame(height: 36 * zoom)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "設定できませんでした"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// 小さなアイコンボタン。ホバーで背景が出る。
struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.zoom) private var zoom

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .scaledFont(12, weight: .semibold)
                .frame(width: 26 * zoom, height: 24 * zoom)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(hovering ? 0.12 : 0))
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.textSecondary)
        .onHover { hovering = $0 }
        .help(help)
    }
}
