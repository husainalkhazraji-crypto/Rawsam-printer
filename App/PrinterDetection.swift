import Foundation

/// التعرّف التلقائي على نوع الطابعة.
/// 1) من اسمها بالبلوتوث، 2) من جوابها على سؤال الموديل، 3) وإذا مجهولة: MHT (١).
/// كل طابعة جديدة تتجرب، نضيف اسمها هنا حتى تنعرف تلقائياً عند الكل.
enum PrinterDetection {
    struct Known {
        let pattern: String     // جزء من الاسم (حروف كبيرة)
        let mode: PrintMode
        let label: String
    }

    static let known: [Known] = [
        Known(pattern: "MHT-P19", mode: .mhtLegacy, label: "Hercules MHT-P19"),
        Known(pattern: "P19", mode: .mhtLegacy, label: "MHT-P19"),
        Known(pattern: "HERCULES", mode: .mhtLegacy, label: "Hercules"),
        Known(pattern: "MHT", mode: .mhtLegacy, label: "عائلة MHT"),
    ]

    static let fallback: PrintMode = .mhtLegacy

    static func match(_ text: String?) -> Known? {
        guard let upper = text?.uppercased(), !upper.isEmpty else { return nil }
        return known.first { upper.contains($0.pattern) }
    }

    enum Source: String {
        case name = "من اسم الطابعة"
        case reply = "من جواب الطابعة"
        case fallback = "تخمين (طابعة غير معروفة)"
    }
}
