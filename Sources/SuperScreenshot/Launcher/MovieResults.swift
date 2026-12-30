import SwiftUI

@MainActor
final class MovieLookup: ObservableObject {
    @Published private(set) var items: [Movie] = []
    @Published private(set) var loading = false
    @Published private(set) var status: String?
    @Published var preview: CGImage?
    let title: String
    private var work: Task<Void, Never>?
    private var hover: Task<Void, Never>?

    init(_ title: String) { self.title = title }

    func run(delayed: Bool = false) {
        stop()
        items = []
        guard !title.isEmpty, title.count <= 200 else { status = L("请输入电影或电视剧名称（最多 200 字）"); return }
        loading = true
        status = nil
        work = Task {
            do {
                if delayed { try await Task.sleep(nanoseconds: 450_000_000) }
                let matches = try await Douban.search(title)
                try Task.checkCancellation()
                items = matches
                if matches.isEmpty { status = L("未找到相关影视作品") }
                await withTaskGroup(of: (Int, Movie).self) { group in
                    for (index, movie) in matches.enumerated() {
                        group.addTask { (index, await Douban.details(movie)) }
                    }
                    for await (index, movie) in group {
                        guard !Task.isCancelled else { return }
                        items[index] = movie
                    }
                }
                if !Task.isCancelled { loading = false }
            } catch {
                guard !Task.isCancelled else { return }
                status = L("豆瓣查询失败，请重试")
                loading = false
            }
        }
    }

    func stop() {
        work?.cancel()
        work = nil
        showPoster(nil)
        if loading {
            status = L("已停止")
            for i in items.indices where items[i].rating == nil && items[i].summary.isEmpty {
                items[i].unavailable = true
            }
        }
        loading = false
    }

    func showPoster(_ image: CGImage?) {
        hover?.cancel()
        preview = nil
        guard let image else { return }
        hover = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            if !Task.isCancelled { self?.preview = image }
        }
    }
}

struct MovieResults: View {
    @ObservedObject var lookup: MovieLookup
    let open: (URL) -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                HStack(spacing: 8) { LauncherIcon(brand: .douban, size: 22); Text(L("豆瓣评分")).font(.headline) }
                if lookup.loading { ProgressView().controlSize(.small) }
                Spacer()
                if lookup.loading {
                    Button(L("停止")) { lookup.stop() }
                } else {
                    Button(L("刷新")) { lookup.run() }
                }
                Button { open(Douban.searchURL(lookup.title)) } label: {
                    Label(L("在浏览器打开"), systemImage: "arrow.up.right.square")
                }
            }.font(.system(size: 12)).padding(.horizontal, 22).frame(height: 48)
            if let status = lookup.status {
                Text(status).foregroundColor(.secondary).padding(12)
            }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(lookup.items) { movie in
                        VStack(alignment: .leading, spacing: 12) {
                            Button { open(movie.url) } label: {
                                HStack(spacing: 14) {
                                    MoviePoster(url: movie.poster, lookup: lookup)
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text(verbatim: movie.title).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                                        HStack {
                                            Text(verbatim: movie.year)
                                            if let votes = movie.votes { Text(LF("%@ 人评价", votes.formatted())) }
                                        }.foregroundColor(.secondary).font(.system(size: 12))
                                    }
                                    Spacer()
                                    if let rating = movie.rating {
                                        HStack(spacing: 2) {
                                            ForEach(0..<5, id: \.self) { index in
                                                Image(systemName: "star.fill").foregroundColor(.secondary.opacity(0.3))
                                                    .overlay(alignment: .leading) {
                                                        GeometryReader { geometry in
                                                            Image(systemName: "star.fill").foregroundColor(.orange)
                                                                .frame(width: geometry.size.width * movie.star(index), alignment: .leading)
                                                                .clipped()
                                                        }
                                                    }
                                            }
                                            Text(verbatim: String(format: "%.1f", rating)).font(.system(size: 23, weight: .bold, design: .rounded)).padding(.leading, 6)
                                        }.foregroundColor(.orange).accessibilityElement(children: .ignore)
                                            .accessibilityLabel(String(format: "%.1f / 10", rating))
                                    } else if lookup.loading && !movie.unavailable && movie.summary.isEmpty {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Text(movie.unavailable ? L("评分暂不可用") : L("暂无评分")).foregroundColor(.secondary)
                                    }
                                }.contentShape(Rectangle())
                            }
                            if !movie.summary.isEmpty {
                                Divider()
                                Text(L("剧情简介")).font(.system(size: 13, weight: .semibold))
                                Text(verbatim: movie.summary).font(.system(size: 14)).lineSpacing(5)
                                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            }
                        }.padding(16).background(RoundedRectangle(cornerRadius: 16)
                            .fill(scheme == .dark ? Color.white.opacity(0.06) : Color.white))
                    }
                }.padding(.horizontal, 20).padding(.bottom, 16)
            }
        }
        .overlay {
            if let image = lookup.preview {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10)).padding(5)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .shadow(radius: 14).padding(20).allowsHitTesting(false)
            }
        }
    }
}

private struct MoviePoster: View {
    let url: URL?
    let lookup: MovieLookup
    @State private var image: CGImage?
    @State private var hovering = false
    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            else { Image(systemName: "film").foregroundColor(.secondary) }
        }.frame(width: 66, height: 96).clipShape(RoundedRectangle(cornerRadius: 8))
            .task(id: url) {
                image = nil
                guard let url, let decoded = try? await Douban.poster(url), !Task.isCancelled else { return }
                image = decoded
                if hovering { lookup.showPoster(decoded) }
            }
            .onHover { inside in
                hovering = inside
                lookup.showPoster(inside ? image : nil)
            }
            .onDisappear { if hovering { lookup.showPoster(nil) } }
    }
}
