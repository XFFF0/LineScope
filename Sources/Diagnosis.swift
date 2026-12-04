import SwiftUI

extension OpticInfo {
    var linkDuration: String? {
        guard let s = linkSeconds else { return nil }
        let d = s / 86400
        let h = (s % 86400) / 3600
        let m = (s % 3600) / 60
        if d > 0 { return "\(d) يوم و\(h) ساعة" }
        if h > 0 { return "\(h) ساعة و\(m) دقيقة" }
        return "\(m) دقيقة"
    }

    var dateCodeText: String? {
        guard let c = value(["datecode"]) else { return nil }
        guard c.count == 6, Int(c) != nil else { return c }
        let a = Array(c)
        return "20\(a[0])\(a[1])/\(a[2])\(a[3])/\(a[4])\(a[5])"
    }

    var wavelengthText: String? {
        guard let t = value(["txwavelength"]), let r = value(["rxwavelength"]) else { return nil }
        return "Tx \(t) nm • Rx \(r) nm"
    }
}

struct Diagnosis {
    let title: String
    let detail: String
    let icon: String
    let color: Color

    static func make(_ i: OpticInfo, down: Double?, latency: Double?) -> Diagnosis {
        if i.los {
            return Diagnosis(title: "انقطاع إشارة الفايبر",
                             detail: "الراوتر مسجّل فقدان إشارة (LOS). المشكلة بالكيبل أو الكونكتر أو من جهة الشركة. ارسل طلب صيانة.",
                             icon: "xmark.octagon.fill", color: .red)
        }
        switch i.health {
        case .bad:
            return Diagnosis(title: "المشكلة بالفايبر",
                             detail: "إشارة الاستلام ضعيفة. غالباً كيبل منحني أو كونكتر وسخ أو تالف أو مشكلة بالشبكة الخارجية.",
                             icon: "xmark.octagon.fill", color: .red)
        case .strong:
            return Diagnosis(title: "الإشارة قوية زايد",
                             detail: "ممكن تسبب أخطاء. الفني يحتاج يركّب attenuator.",
                             icon: "bolt.circle.fill", color: .yellow)
        case .unknown:
            return Diagnosis(title: "ما كدرت أحدد الحالة",
                             detail: "افتح صفحة التشخيص وارسل لي الناتج حتى أضبط القراءة.",
                             icon: "questionmark.circle.fill", color: .gray)
        case .good, .average:
            break
        }
        if let s = i.linkSeconds, s > 0, s < 3600 {
            return Diagnosis(title: "الخط غير مستقر",
                             detail: "الخط رجع يتصل قبل أقل من ساعة. إذا يتكرر، المشكلة بالفايبر أو بالكهرباء. تابع السجل.",
                             icon: "exclamationmark.triangle.fill", color: .orange)
        }
        if let d = down {
            if d < 5 {
                return Diagnosis(title: "الفايبر سليم بس السرعة واطية",
                                 detail: "الإشارة جيدة، فالسبب غالباً الواي فاي أو الراوتر أو ازدحام الشبكة أو الباقة. جرّب فحص السرعة بكيبل LAN.",
                                 icon: "tortoise.fill", color: .orange)
            }
            if let l = latency, l > 100 {
                return Diagnosis(title: "الفايبر سليم بس التأخير عالي",
                                 detail: "ممكن ازدحام أو واي فاي ضعيف. جرّب تقرّب من الراوتر أو تفصل الأجهزة الثقيلة.",
                                 icon: "timer", color: .orange)
            }
            return Diagnosis(title: "كل شي سليم",
                             detail: "الفايبر والسرعة والتأخير طبيعيين.",
                             icon: "checkmark.seal.fill", color: .green)
        }
        return Diagnosis(title: i.health == .average ? "الخط شغال بس قريب من الحد" : "الفايبر سليم",
                         detail: "اذا عندك بطء، سوّي فحص السرعة من تبويب السرعة حتى أحدد المشكلة بدقة.",
                         icon: i.health == .average ? "exclamationmark.circle.fill" : "checkmark.seal.fill",
                         color: i.health.color)
    }
}

struct ReportView: View {
    let info: OpticInfo
    let diag: Diagnosis
    let down: Double?
    let up: Double?
    let latency: Double?
    let date: Date
    let deviceName: String

    func rows() -> [(String, String)] {
        var r: [(String, String)] = []
        r.append(("الحالة", info.health.title))
        r.append(("إشارة الاستلام (Rx)", info.rx.map { String(format: "%.2f dBm", $0) } ?? "-"))
        r.append(("إشارة الارسال (Tx)", info.tx.map { String(format: "%.2f dBm", $0) } ?? "-"))
        r.append(("فقدان الإشارة (LOS)", info.los ? "نعم" : "لا"))
        if let t = info.linkDuration { r.append(("مدة اتصال الخط", t)) }
        if let w = info.wavelengthText { r.append(("الطول الموجي", w)) }
        if let t = info.value(["temperature"]) { r.append(("الحرارة", "\(t) °C")) }
        if let v = info.value(["voltage"]) { r.append(("الفولتية", "\(v) mV")) }
        if let b = info.value(["bias"]) { r.append(("تيار الليزر", "\(b) mA")) }
        if let v = info.value(["vendorname"]) { r.append(("الشركة", v)) }
        if let v = info.value(["vendorsn"]) { r.append(("السيريال", v)) }
        if let d = down { r.append(("سرعة التحميل", String(format: "%.1f Mbps", d))) }
        if let u = up { r.append(("سرعة الرفع", String(format: "%.1f Mbps", u))) }
        if let l = latency { r.append(("التأخير", String(format: "%.0f ms", l))) }
        return r
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("تقرير فحص خط الفايبر").font(.system(size: 26, weight: .bold))
            Text(date.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 13)).foregroundColor(.gray)
            if !deviceName.isEmpty {
                Text("الراوتر: \(deviceName)").font(.system(size: 13)).foregroundColor(.gray)
            }
            Divider()
            Text(diag.title).font(.system(size: 20, weight: .semibold))
            Text(diag.detail).font(.system(size: 14))
            Divider()
            ForEach(Array(rows().enumerated()), id: \.offset) { item in
                HStack {
                    Text(item.element.0).foregroundColor(.gray)
                    Spacer()
                    Text(item.element.1).fontWeight(.semibold)
                }
                .font(.system(size: 14))
            }
        }
        .padding(32)
        .frame(width: 595, alignment: .leading)
        .background(Color.white)
        .foregroundColor(.black)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

@MainActor
func makeReportPDF(info: OpticInfo, diag: Diagnosis, down: Double?, up: Double?, latency: Double?, deviceName: String) -> URL? {
    let view = ReportView(info: info, diag: diag, down: down, up: up, latency: latency, date: Date(), deviceName: deviceName)
    let renderer = ImageRenderer(content: view)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("LineScope-Report.pdf")
    var ok = false
    renderer.render { size, render in
        var box = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        ctx.beginPDFPage(nil)
        render(ctx)
        ctx.endPDFPage()
        ctx.closePDF()
        ok = true
    }
    return ok ? url : nil
}
