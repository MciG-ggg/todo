import AppKit
import SwiftUI

/// Links from the clipboard and cover paths from the board.
enum ReadingLink {
    /// Whether a string is a complete http(s) URL with a host. Other schemes (ftp, file, javascript) are refused.
    static func isHTTP(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: { $0.isWhitespace }) else { return false }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), let host = url.host else {
            return false
        }
        return (scheme == "http" || scheme == "https") && !host.isEmpty
    }

    /// Every http(s) link in the clipboard text, in the order they appear.
    static func httpURLs(in text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if isHTTP(trimmed) { return [trimmed] }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter(isHTTP)
        }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let found = detector.matches(in: trimmed, options: [], range: range).compactMap { match -> String? in
            guard let url = match.url?.absoluteString, isHTTP(url) else { return nil }
            return url
        }
        return found.isEmpty ? trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter(isHTTP) : found
    }

    /// The first http(s) link in the clipboard text, whether the clipboard holds only a URL or a sentence around it.
    static func firstHTTPURL(in text: String) -> String? {
        httpURLs(in: text).first
    }

    /// A cover path on the board (``/covers/<name>``) resolved against the board's address.
    static func coverURL(for cover: String?, base: URL = TodoCredentials.boardURL()) -> URL? {
        let path = (cover ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/covers/"), path.count > "/covers/".count, !path.contains("..") else { return nil }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    /// Opens an article in the default browser.
    @discardableResult
    static func open(_ raw: String, using opener: (URL) -> Bool = { NSWorkspace.shared.open($0) }) -> Bool {
        guard isHTTP(raw), let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        return opener(url)
    }
}

/// Covers are fetched once and kept in memory. Redrawing the reading list never downloads the same cover again;
/// a cover that could not be loaded is not retried on every redraw either.
@MainActor
final class ReadingCoverStore: ObservableObject {
    @Published private(set) var images: [String: NSImage] = [:]
    private let session: URLSession
    private let passwordProvider: () -> String?
    private let boardURLProvider: () -> URL
    private let cacheLimit: Int
    private var recency: [String] = []
    private var active: Set<String> = []
    private var loading: Set<String> = []
    private var failed: Set<String> = []

    init(
        cacheLimit: Int = 40,
        session: URLSession = TodoAPI.session,
        passwordProvider: @escaping () -> String? = TodoCredentials.password,
        boardURLProvider: @escaping () -> URL = TodoCredentials.boardURL
    ) {
        self.cacheLimit = max(1, cacheLimit)
        self.session = session
        self.passwordProvider = passwordProvider
        self.boardURLProvider = boardURLProvider
    }

    private func normalizedCover(_ cover: String?) -> String? {
        guard let cover else { return nil }
        let trimmed = cover.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func image(for cover: String?) -> NSImage? {
        guard let cover = normalizedCover(cover) else { return nil }
        return images[cover]
    }

    /// Keeps only covers the current reading list still refers to and drops stale failure marks.
    func sync(with entries: [ReadingEntry]) {
        let next = Set(entries.compactMap { normalizedCover($0.cover) })
        active = next
        for key in Array(images.keys) where !next.contains(key) {
            images.removeValue(forKey: key)
        }
        recency.removeAll { images[$0] == nil }
        failed.formIntersection(next)
    }

    func load(_ cover: String?) {
        guard let cover = normalizedCover(cover) else { return }
        guard images[cover] == nil, !loading.contains(cover), !failed.contains(cover) else { return }
        guard let url = ReadingLink.coverURL(for: cover, base: boardURLProvider()) else {
            failed.insert(cover)
            return
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        request.timeoutInterval = 10
        if let password = passwordProvider(), !password.isEmpty {
            request.setValue("Bearer \(password)", forHTTPHeaderField: "Authorization")
        }
        loading.insert(cover)
        Task { [weak self] in
            guard let self else { return }
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let image = NSImage(data: data) else {
                    self.loading.remove(cover)
                    self.failed.insert(cover)
                    return
                }
                self.loading.remove(cover)
                self.store(image, for: cover)
            } catch {
                self.loading.remove(cover)
                self.failed.insert(cover)
            }
        }
    }

    /// Lets a later explicit load try failed covers again (used when the reading list changes).
    func retryFailed() {
        failed.removeAll()
    }

    private func store(_ image: NSImage, for cover: String) {
        if images[cover] == nil, images.count >= cacheLimit {
            if let victim = recency.first(where: { !active.contains($0) }) ?? recency.first {
                images.removeValue(forKey: victim)
                recency.removeAll { $0 == victim }
            }
        }
        images[cover] = image
        recency.removeAll { $0 == cover }
        recency.append(cover)
    }

    var isLoadingForTest: Bool { !loading.isEmpty }
    var failedCoversForTest: Set<String> { failed }
}

private struct ReadingWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// The reading list in the main window: a grid of articles with their cover, title and source.
struct DesktopReadingView: View {
    @ObservedObject var state: AppState
    @ObservedObject var covers: ReadingCoverStore
    @State private var availableWidth: CGFloat = 0

    private let spacing: CGFloat = 16
    private let minColumnWidth: CGFloat = 190

    init(state: AppState) {
        self._state = ObservedObject(wrappedValue: state)
        self._covers = ObservedObject(wrappedValue: state.readingCovers)
    }

    private var entries: [ReadingEntry] { state.readingList }

    /// Fixed columns sized from the measured width: an adaptive LazyVGrid leaves the card at its ideal width, and a
    /// long title then makes the card wider than its column and overflow sideways.
    private var grid: (columns: [GridItem], width: CGFloat) {
        let total = max(availableWidth, minColumnWidth)
        let count = max(1, Int((total + spacing) / (minColumnWidth + spacing)))
        let width = (total - spacing * CGFloat(count - 1)) / CGFloat(count)
        return (Array(repeating: GridItem(.fixed(width), spacing: spacing, alignment: .top), count: count), width)
    }

    var body: some View {
        let layout = grid
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("阅读清单")
                        .font(.system(size: 20, weight: .bold))
                    Text(entries.isEmpty ? "没有未读文章。" : "\(entries.count) 篇未读 · 点卡片用默认浏览器打开原文")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await state.addReadingFromClipboard() }
                } label: {
                    Label(state.addingReading ? "正在抓取…" : "从剪贴板添加链接", systemImage: "plus")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.addingReading)
                .help("取剪贴板里的 http(s) 链接，服务端抓标题、来源和封面")
            }

            if let error = state.errorText {
                ErrorBanner(text: error)
            }
            if let notice = state.actionNotice {
                NoticeToast(text: notice)
            }

            if entries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "newspaper")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text("把文章链接复制到剪贴板，再点「从剪贴板添加链接」。标题、来源和封面会保存到看板。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 42)
            } else {
                LazyVGrid(columns: layout.columns, alignment: .leading, spacing: 18) {
                    ForEach(entries) { entry in
                        ReadingCard(entry: entry, covers: covers, width: layout.width) {
                            Task { await state.closeReading(url: entry.url) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: ReadingWidthKey.self, value: proxy.size.width)
                })
                .onPreferenceChange(ReadingWidthKey.self) { availableWidth = $0 }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: entries.map(\.cover)) { _, _ in
            covers.sync(with: entries)
            for entry in entries { covers.load(entry.cover) }
        }
        .onAppear {
            covers.sync(with: entries)
            for entry in entries { covers.load(entry.cover) }
        }
    }
}

/// One article card: the cover on top, the title, the source. The whole card opens the article in the default browser.
struct ReadingCard: View {
    let entry: ReadingEntry
    @ObservedObject var covers: ReadingCoverStore
    let width: CGFloat
    let onClose: () -> Void
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                ReadingLink.open(entry.url)
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.055))
                        if let image = covers.image(for: entry.cover) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "doc.richtext")
                                .font(.system(size: 22))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .frame(height: 126)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                hovering ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                                lineWidth: 1
                            )
                    )
                    .animation(.easeOut(duration: 0.12), value: hovering)

                    Text(entry.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let source = entry.source, !source.isEmpty {
                        Text(source)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
                .frame(width: width, alignment: .leading)
            }
            .buttonStyle(.plain)
            .help(entry.url)

            Button(action: onClose) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(6)
            .help("读完关掉")
            .accessibilityLabel("读完关掉")
        }
        .frame(width: width, alignment: .leading)
        .onHover { hovering = $0 }
        .onAppear { covers.load(entry.cover) }
    }
}

/// The menu-bar popover's reading strip: every unread article in a list that scrolls, and the clipboard add button.
struct MenuReadingSection: View {
    @ObservedObject var state: AppState

    /// The strip grows with the articles and stops at a height the popover can spare; past that it scrolls.
    private static let rowHeight: CGFloat = 22
    private static let maxHeight: CGFloat = 168

    private var listHeight: CGFloat {
        min(CGFloat(state.readingList.count) * Self.rowHeight + 4, Self.maxHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            header
            if state.readingList.isEmpty {
                Text("没有未读文章。把链接复制到剪贴板，再点「从剪贴板添加」。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(state.readingList) { entry in
                            row(entry)
                        }
                    }
                }
                .frame(height: listHeight)
                .scrollIndicators(.automatic)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "newspaper")
                .font(.system(size: 10))
            Text("阅读")
                .font(.system(size: 11, weight: .semibold))
            if !state.readingList.isEmpty {
                Text("\(state.readingList.count)")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await state.addReadingFromClipboard() }
            } label: {
                Label(state.addingReading ? "抓取中…" : "从剪贴板添加", systemImage: "plus")
                    .font(.system(size: 10))
            }
            .buttonStyle(.borderless)
            .disabled(state.addingReading)
        }
    }

    @ViewBuilder
    private func row(_ entry: ReadingEntry) -> some View {
        HStack(spacing: 4) {
            Button {
                ReadingLink.open(entry.url)
            } label: {
                HStack(spacing: 5) {
                    Text(entry.title)
                        .font(.system(size: 11))
                        .lineLimit(1)
                    if let source = entry.source, !source.isEmpty {
                        Text("· \(source)")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entry.url)

            Button {
                Task { await state.closeReading(url: entry.url) }
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(state.closingReadings.contains(entry.url))
            .help("读完关掉")
            .accessibilityLabel("读完关掉")
        }
    }
}
