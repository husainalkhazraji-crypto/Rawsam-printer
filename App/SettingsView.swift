import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var cloud: CloudLibrary

    var body: some View {
        Form {
            SuggestionSection()

            if let social = cloud.config?.social, !SocialRow(social: social).isEmpty {
                Section("تواصل معنا") {
                    SocialRow(social: social)
                }
            }

            Section {
                LabeledContent("الإصدار", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                if let url = URL(string: "https://rawsam.husain-alkhazraji.workers.dev/privacy") {
                    Link("سياسة الخصوصية", destination: url)
                }
            } footer: {
                Text("Designed by Rawsam Tattoo")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }

            if let products = cloud.config?.settingsBanners, !products.isEmpty {
                Section {
                    ProductsStrip(items: products, seconds: cloud.config?.bannerSeconds ?? 3,
                                  link: Links.url(cloud.config?.productsLink))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
            }
        }
        .navigationTitle("الإعدادات")
    }
}

struct SuggestionSection: View {
    @State private var text = ""
    @State private var contact = ""
    @State private var sending = false
    @State private var result: String?
    @AppStorage("lastMessageDay") private var lastDay = ""
    private let limit = 300

    private var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    var body: some View {
        Section {
            if lastDay == today {
                Label("وصلتنا رسالتك، شكراً لك! يمكنك إرسال رسالة أخرى غداً.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.ok)
            } else {
                TextField("رقمك أو حسابك للرد عليك (اختياري)", text: $contact)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("اكتب اقتراحك هنا…", text: $text, axis: .vertical)
                    .lineLimit(3...6)
                    .onChange(of: text) { _, new in if new.count > limit { text = String(new.prefix(limit)) } }
                HStack {
                    Text("متبقٍ \(limit - text.count) حرف")
                        .font(.caption)
                        .foregroundStyle(text.count >= limit ? Color.brand : .secondary)
                    Spacer()
                    Button {
                        send()
                    } label: {
                        if sending { ProgressView() } else { Label("إرسال", systemImage: "paperplane.fill") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let result { Text(result).font(.caption).foregroundStyle(Color.brand) }
        } header: {
            Text("اقترح تعديل أو إضافة")
        }
    }

    private func send() {
        sending = true
        result = nil
        Task {
            do {
                try await Server.sendMessage(text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                             contact: contact.trimmingCharacters(in: .whitespacesAndNewlines))
                lastDay = today
                text = ""
                contact = ""
            } catch {
                result = error.localizedDescription
            }
            sending = false
        }
    }
}
