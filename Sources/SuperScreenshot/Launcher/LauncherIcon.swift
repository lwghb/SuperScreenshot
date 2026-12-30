import SwiftUI

enum LauncherBrand: String, CaseIterable {
    case baidu = "Baidu.png", google = "Google.png", douban = "Douban.ico", deepSeek = "DeepSeek.png"

    @MainActor private static let images = Dictionary(uniqueKeysWithValues: allCases.map { brand in
        var url = Bundle.main.url(forResource: brand.rawValue, withExtension: nil)
        #if DEBUG
        if url == nil {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in path.deletingLastPathComponent() }
            url = root.appendingPathComponent("AppBundle/Assets").appendingPathComponent(brand.rawValue)
        }
        #endif
        return (brand, url.flatMap { NSImage(contentsOf: $0) })
    })

    @MainActor var artwork: NSImage? { Self.images[self] ?? nil }
}

struct LauncherIcon: View {
    let brand: LauncherBrand
    let size: CGFloat

    var body: some View {
        Group {
            if let image = brand.artwork {
                Image(nsImage: image).renderingMode(.original).resizable().scaledToFit()
            } else {
                Image(systemName: "globe")
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}
