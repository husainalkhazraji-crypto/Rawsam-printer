import UIKit
import CoreText

/// خطوط الكتابة بالمحرر (كلها برخصة OFL المجانية).
struct TextFont: Identifiable, Hashable {
    let id: String
    let title: String
    let file: String?        // nil = خط النظام
    let arabic: Bool
    var weight: CGFloat? = nil   // للخطوط المتغيرة

    static let all: [TextFont] = [
        TextFont(id: "naskh", title: "نسخ", file: "NotoNaskhArabic", arabic: true, weight: 700),
        TextFont(id: "amiri", title: "أميري", file: "Amiri", arabic: true),
        TextFont(id: "ruqaa", title: "رقعة", file: "ArefRuqaa", arabic: true),
        TextFont(id: "kufi", title: "كوفي", file: "ReemKufi", arabic: true, weight: 700),
        TextFont(id: "system", title: "Classic", file: nil, arabic: false),
        TextFont(id: "script", title: "Script", file: "GreatVibes", arabic: false),
        TextFont(id: "gothic", title: "Gothic", file: "UnifrakturMaguntia", arabic: false),
        TextFont(id: "brush", title: "Brush", file: "Pacifico", arabic: false),
    ]
    static let standard = "naskh"

    static func find(_ id: String) -> TextFont { all.first { $0.id == id } ?? all[0] }

    private static var registered: [String: String] = [:]
    private static let lock = NSLock()

    /// يسجل ملف الخط أول مرة ويرجع اسمه.
    private static func postScriptName(_ file: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let name = registered[file] { return name }
        guard let url = Bundle.main.url(forResource: file, withExtension: "ttf")
                ?? Bundle.main.url(forResource: file, withExtension: "ttf", subdirectory: "Fonts"),
              let provider = CGDataProvider(url: url as CFURL),
              let cg = CGFont(provider),
              let name = cg.postScriptName as String? else { return nil }
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterGraphicsFont(cg, &error)   // إذا مسجل من قبل يرجع خطأ ونكمل عادي
        registered[file] = name
        return name
    }

    func uiFont(size: CGFloat) -> UIFont {
        guard let file, let name = Self.postScriptName(file) else {
            return .systemFont(ofSize: size, weight: .bold)
        }
        var attributes: [UIFontDescriptor.AttributeName: Any] = [.name: name]
        if let weight {
            // محور الوزن 'wght'
            attributes[UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)] = [0x77676874: weight]
        }
        return UIFont(descriptor: UIFontDescriptor(fontAttributes: attributes), size: size)
    }
}
