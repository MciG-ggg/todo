import AppKit
import ImageIO
import SwiftUI

/// Links from the clipboard and cover paths from the board.
enum ReadingLink {
    private static let detector: NSDataDetector? = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Whether a string is a complete http(s) URL with a host. Other schemes (ftp, file, javascript) are refused.
    static func isHTTP(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: { $0.isWhitespace }) else { return false }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), let host = url.host else {
            return false
        }
        return (scheme == "http" || scheme == "https") && !host.isEmpty
    }

    /// Every http(s) link in the clipboard text, in the order they appear, each link once.
    static func httpURLs(in text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if isHTTP(trimmed) { return [trimmed] }
        var seen = Set<String>()
        func unique(_ links: [String]) -> [String] {
            links.filter { seen.insert($0).inserted }
        }
        guard let detector else {
            return unique(trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter(isHTTP))
        }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let found = detector.matches(in: trimmed, options: [], range: range).compactMap { match -> String? in
            guard let url = match.url?.absoluteString, isHTTP(url) else { return nil }
            return url
        }
        return unique(found.isEmpty ? trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter(isHTTP) : found)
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

    /// The host of a link without a leading ``www.``, for articles the board saved without a source.
    static func hostLabel(for raw: String) -> String? {
        guard let host = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines))?.host, !host.isEmpty else {
            return nil
        }
        let trimmed = host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return trimmed.isEmpty ? nil : trimmed
    }

    /// What the card shows as the source: the board's source, or the link's host when the board has none.
    static func displaySource(for entry: ReadingEntry) -> String? {
        if let source = entry.source?.trimmingCharacters(in: .whitespacesAndNewlines), !source.isEmpty { return source }
        return hostLabel(for: entry.url)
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

/// The order the reading list can be shown in. The newest-first order is the board's own order.
enum ReadingSort: String, CaseIterable, Identifiable {
    case newest
    case oldest
    case source
    case title

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: return "最新加入"
        case .oldest: return "最早加入"
        case .source: return "按来源"
        case .title: return "按标题"
        }
    }

    /// Articles whose title, source or link contains the query (ignoring case and surrounding spaces).
    static func filtered(_ entries: [ReadingEntry], query: String) -> [ReadingEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return entries }
        return entries.filter { entry in
            if entry.title.localizedCaseInsensitiveContains(needle) { return true }
            if let source = ReadingLink.displaySource(for: entry), source.localizedCaseInsensitiveContains(needle) { return true }
            return entry.url.localizedCaseInsensitiveContains(needle)
        }
    }

    /// Stable: equal keys keep the board's order, so sorting never shuffles articles between equal sources.
    static func sorted(_ entries: [ReadingEntry], by sort: ReadingSort) -> [ReadingEntry] {
        switch sort {
        case .newest:
            return entries
        case .oldest:
            return Array(entries.reversed())
        case .source, .title:
            return entries.enumerated().sorted { left, right in
                let order: ComparisonResult
                switch sort {
                case .source:
                    let a = ReadingLink.displaySource(for: left.element) ?? ""
                    let b = ReadingLink.displaySource(for: right.element) ?? ""
                    order = a.localizedCaseInsensitiveCompare(b)
                case .title:
                    order = left.element.title.localizedStandardCompare(right.element.title)
                default:
                    order = .orderedSame
                }
                return order == .orderedSame ? left.offset < right.offset : order == .orderedAscending
            }.map(\.element)
        }
    }
}

/// Covers are fetched once and kept in memory. Redrawing the reading list never downloads the same cover again;
/// a cover that could not be loaded is not retried on every redraw either.
@MainActor
final class ReadingCoverStore: ObservableObject {
    @Published private(set) var images: [String: NSImage] = [:]
    @Published private(set) var loading: Set<String> = []
    @Published private(set) var failed: Set<String> = []
    private let session: URLSession
    private let passwordProvider: () -> String?
    private let boardURLProvider: () -> URL
    private let cacheLimit: Int
    private var recency: [String] = []
    private var active: Set<String> = []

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

    /// A loaded cover. Looking one up also marks it as recently used, so the cache evicts the least recently used.
    func image(for cover: String?) -> NSImage? {
        guard let cover = normalizedCover(cover), let image = images[cover] else { return nil }
        recency.removeAll { $0 == cover }
        recency.append(cover)
        return image
    }

    func isLoading(_ cover: String?) -> Bool {
        guard let cover = normalizedCover(cover) else { return false }
        return loading.contains(cover)
    }

    func isFailed(_ cover: String?) -> Bool {
        guard let cover = normalizedCover(cover) else { return false }
        return failed.contains(cover)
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
        let session = self.session
        Task { [weak self] in
            guard let self else { return }
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    self.loading.remove(cover)
                    self.failed.insert(cover)
                    return
                }
                // Decoding a large cover on the main thread drops frames; do it off the actor and come back to store it.
                let decoded = await Task.detached(priority: .utility) { Self.decode(data) }.value
                self.loading.remove(cover)
                guard let decoded else {
                    self.failed.insert(cover)
                    return
                }
                let image = NSImage(cgImage: decoded, size: NSSize(width: decoded.width, height: decoded.height))
                self.store(image, for: cover)
            } catch {
                self.loading.remove(cover)
                self.failed.insert(cover)
            }
        }
    }

    nonisolated private static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Lets a later explicit load try failed covers again (used when the reading list changes).
    func retryFailed() {
        failed.removeAll()
    }

    /// One failed cover gets another try, without touching the other failures.
    func retry(_ cover: String?) {
        guard let cover = normalizedCover(cover) else { return }
        failed.remove(cover)
        load(cover)
    }

    /// Fetches a cover again even when it is already cached (the card's "重新加载封面").
    func reload(_ cover: String?) {
        guard let cover = normalizedCover(cover) else { return }
        failed.remove(cover)
        images.removeValue(forKey: cover)
        recency.removeAll { $0 == cover }
        load(cover)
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
    @State private var query = ""
    @State private var linkDraft = ""
    @AppStorage("TodoDesk.readingSort") private var sortRaw: String = ReadingSort.newest.rawValue

    private let spacing: CGFloat = 16
    private let minColumnWidth: CGFloat = 190

    init(state: AppState) {
        self._state = ObservedObject(wrappedValue: state)
        self._covers = ObservedObject(wrappedValue: state.readingCovers)
    }

    private var entries: [ReadingEntry] { state.readingList }

    private var sort: ReadingSort { ReadingSort(rawValue: sortRaw) ?? .newest }

    private var shownEntries: [ReadingEntry] {
        ReadingSort.sorted(ReadingSort.filtered(entries, query: query), by: sort)
    }

    private var searching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var subtitle: String {
        if entries.isEmpty { return "没有未读文章。" }
        if searching { return "\(shownEntries.count) / \(entries.count) 篇未读 · 点卡片用默认浏览器打开原文" }
        return "\(entries.count) 篇未读 · 点卡片用默认浏览器打开原文"
    }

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
            header
            if let error = state.errorText {
                ErrorBanner(text: error)
            }
            noticeArea
            if entries.isEmpty {
                emptyState
            } else {
                controls
                content(layout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: entries.map(\.cover)) { _, _ in
            covers.retryFailed()
            covers.sync(with: entries)
            for entry in entries { covers.load(entry.cover) }
        }
        .onAppear {
            covers.retryFailed()
            covers.sync(with: entries)
            for entry in entries { covers.load(entry.cover) }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("阅读清单")
                    .font(.system(size: 20, weight: .bold))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                openRandom()
            } label: {
                Label("随机读一篇", systemImage: "dice")
                    .font(.system(size: 11.5))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(shownEntries.isEmpty)
            .help("从未读文章里随机挑一篇，用默认浏览器打开")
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
    }

    @ViewBuilder
    private var noticeArea: some View {
        if let undo = state.readingUndo {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("已读完：\(undo.title)")
                    .lineLimit(1)
                Button("撤销") {
                    Task { await state.undoCloseReading() }
                }
                .buttonStyle(.link)
                .font(.system(size: 10.5, weight: .semibold))
                .disabled(state.closingReadings.contains(undo.url))
                Spacer(minLength: 0)
            }
            .font(.system(size: 10.5))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().strokeBorder(Color.green.opacity(0.28), lineWidth: 1))
        } else if let notice = state.actionNotice {
            NoticeToast(text: notice)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            searchField
            sortPicker
            Spacer(minLength: 8)
            linkField
        }
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField("搜索标题、来源或链接", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("清空搜索")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.055)))
        .frame(width: 230)
    }

    private var sortPicker: some View {
        HStack(spacing: 4) {
            Text("排序")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Picker("排序", selection: $sortRaw) {
                ForEach(ReadingSort.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)
            .labelsHidden()
            .frame(width: 96)
            .help("阅读清单的排序方式")
        }
    }

    private var linkField: some View {
        HStack(spacing: 6) {
            TextField("手动添加：粘贴文章链接…", text: $linkDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .onSubmit { addDraft() }
            Button("添加") { addDraft() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(linkDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.addingReading)
        }
        .padding(.leading, 8)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.055)))
        .frame(width: 260)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "newspaper")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text("把文章链接复制到剪贴板，再点「从剪贴板添加链接」；也可以在上面手动粘贴链接。标题、来源和封面会保存到看板。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
    }

    @ViewBuilder
    private func content(_ layout: (columns: [GridItem], width: CGFloat)) -> some View {
        Group {
            if shownEntries.isEmpty {
                VStack(spacing: 6) {
                    Text(searching ? "没有匹配「\(query)」的文章。" : "没有未读文章。")
                    if searching {
                        Button("清空搜索") { query = "" }
                            .buttonStyle(.link)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else if availableWidth <= 0 {
                // Width not measured yet: show nothing rather than flashing a single column for one frame.
                Color.clear.frame(maxWidth: .infinity).frame(height: 180)
            } else {
                LazyVGrid(columns: layout.columns, alignment: .leading, spacing: 18) {
                    ForEach(shownEntries) { entry in
                        ReadingCard(
                            entry: entry,
                            covers: covers,
                            width: layout.width,
                            isClosing: state.closingReadings.contains(entry.url)
                        ) {
                            Task { await state.closeReading(url: entry.url) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: ReadingWidthKey.self, value: proxy.size.width)
        })
        .onPreferenceChange(ReadingWidthKey.self) { width in
            guard width > 0, abs(width - availableWidth) > 0.5 else { return }
            availableWidth = width
        }
    }

    private func openRandom() {
        guard let entry = shownEntries.randomElement() else { return }
        ReadingLink.open(entry.url)
    }

    private func addDraft() {
        let link = linkDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty, !state.addingReading else { return }
        Task {
            let outcome = await state.addReading(url: link)
            if case .added = outcome { linkDraft = "" }
        }
    }
}

/// One article card: the cover on top, the title, the source. Clicking the card opens the article in the default browser.
struct ReadingCard: View {
    let entry: ReadingEntry
    @ObservedObject var covers: ReadingCoverStore
    let width: CGFloat
    let isClosing: Bool
    let onClose: () -> Void
    @State private var hovering = false

    private var sourceText: String? { ReadingLink.displaySource(for: entry) }

    private var hasCover: Bool {
        !(entry.cover ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 7) {
                coverArea
                Text(entry.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
                Text(sourceText ?? " ")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(sourceText == nil ? 0 : 1)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { ReadingLink.open(entry.url) }
            .contextMenu { cardMenu }
            .help(entry.url)

            closeButton
        }
        .frame(width: width, alignment: .leading)
        .onHover { hovering = $0 }
    }

    private var coverArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.055))
            if let image = covers.image(for: entry.cover) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else if covers.isFailed(entry.cover) {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15))
                    Text("封面加载失败 · 点击重试")
                        .font(.system(size: 10))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
                .onTapGesture { covers.retry(entry.cover) }
                .help("重新加载封面")
            } else if covers.isLoading(entry.cover) || hasCover {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.65)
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
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .frame(width: 24, height: 24)
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isClosing)
        .padding(6)
        .opacity(isClosing ? 0.3 : (hovering ? 1 : 0.55))
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(isClosing ? "正在标记已读…" : "读完关掉")
        .accessibilityLabel("读完关掉")
    }

    @ViewBuilder
    private var cardMenu: some View {
        Button("打开原文") { ReadingLink.open(entry.url) }
        Button("打开并标记已读") {
            ReadingLink.open(entry.url)
            onClose()
        }
        .disabled(isClosing)
        Button("复制链接") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.url, forType: .string)
        }
        Divider()
        Button("重新加载封面") { covers.reload(entry.cover) }
            .disabled(!hasCover)
        Button("标记已读") { onClose() }
            .disabled(isClosing)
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
                    if let source = ReadingLink.displaySource(for: entry) {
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
