// «Лимиты ИИ» — программа строки меню на DStudioKit: сколько недельного лимита подписки Claude и ChatGPT (Codex) осталось.
// В строке меню «C 79%  G 45%», в панели — неделя и 5 часов, когда сброс, тариф; предупреждения на 75 и 90 %.
// Цифры — из входа самого человека в Claude Code / Codex на этом Mac (только чтение, см. Limits.swift).
import AppKit
import SwiftUI

let SYMBOL = "gauge.with.dots.needle.33percent"
let TAGLINE = "app.tagline"
let FEED = "https://dstudio.com.ua/soft/ds-ailimitcontrol/latest.json"

@main
final class AppDelegate: NSObject, NSApplicationDelegate, KitMenuBarOwner {
    var menuBar: MenuBarController?
    var model: LimitsModel!

    static func main() {
        let app = NSApplication.shared
        let name = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? L("app.name")
        if MainActor.assumeIsolated({ kitHandleCLI(symbol: SYMBOL, name: name, tagline: TAGLINE) }) { return }
        let d = AppDelegate()
        app.delegate = d
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        var cfg = KitConfig(tagline: TAGLINE, symbol: SYMBOL, updateFeed: FEED)
        cfg.features = [("menubar.rectangle", "feat.bar"),
                        ("bell.badge", "feat.warn"),
                        ("lock.shield", "feat.readonly")]
        model = LimitsModel()
        cfg.generalPane = { [model] in AnyView(LimitsSettings(m: model!)) }
        cfg.onboardingFinish = { [model] in AnyView(OnboardingLogins(m: model!)) }
        cfg.stateDump = { [model] in model!.stateDump() }
        cfg.aboutNote = "about.unofficial"     // неофициальная, не связана с Anthropic/OpenAI
        Kit.start(cfg)
        menuBar = MenuBarController(icon: LogoArt.menuIcon(symbol: SYMBOL), tooltip: self.model.tooltip) { [model] in LimitsPanel(m: model!) }
        model.onChange = { [weak self] in guard let self, let mb = self.menuBar else { return }; self.model.renderBar(mb.item) }
        NotificationCenter.default.addObserver(forName: .kitLanguageChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.onChange() }
        }
        model.start()
        model.onChange()
        let h = Kit.shared.hooks
        h.on("demo") { [model] a in model!.setDemo(a.first ?? "normal") }
        h.on("refresh") { [model] _ in model!.refresh(force: true) }          // настоящий запрос (только по команде в режиме проверки)
        h.on("barshow") { [model] a in if let v = BarShow(rawValue: a.first ?? "") { model!.barShow = v } }
        h.on("selftest") { [model] a in SelfTest.run(model!, out: a.first ?? NSTemporaryDirectory() + "ailimits-selftest.json") }
    }
}

// MARK: панель

struct LimitsPanel: View {
    @ObservedObject var m: LimitsModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ServiceCard(m: m, s: .claude)
            ServiceCard(m: m, s: .codex)
            HStack(spacing: 8) {
                Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold)).foregroundStyle(DS.faint)
                Text(m.lastUpdated.map { L("p.updated", timeText($0)) } ?? L("p.never")).font(DS.caption).foregroundStyle(DS.faint).lineLimit(1)
                Spacer(minLength: 4)
                if m.loading { ProgressView().controlSize(.mini) }
                else { LinkText(title: L("p.refresh")) { m.refresh(force: true) } }
            }
            .padding(.horizontal, 2)
        }
        .onAppear { m.panelOpened() }
    }
    func timeText(_ d: Date) -> String { let f = DateFormatter(); f.locale = currentLanguage.locale; f.setLocalizedDateFormatFromTemplate("HHmm"); return f.string(from: d) }
}

struct ServiceCard: View {
    @ObservedObject var m: LimitsModel
    let s: Service
    var st: ServiceState { m.state(s) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Letter(s: s)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(s.title).font(.system(size: 14, weight: .bold))
                        if let p = st.usage?.plan, !p.isEmpty {
                            Text(p).font(.system(size: 10, weight: .bold)).foregroundStyle(DS.dim)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(DS.text.opacity(0.07)))
                        }
                    }
                    Text(L(s == .claude ? "p.via.claude" : "p.via.codex")).font(DS.caption).foregroundStyle(DS.faint).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let left = st.weekLeft {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(Int(left.rounded()))%").font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundStyle(left <= 25 ? level(left) : DS.text)
                        Text(L("p.left.week")).font(DS.caption).foregroundStyle(DS.dim).lineLimit(1)
                    }
                } else if st.loading {
                    ProgressView().controlSize(.small)
                }
            }
            if let u = st.usage {
                if let w = u.week {
                    VStack(alignment: .leading, spacing: 5) {
                        bar(st.weekLeft ?? w.left)
                        Text(u.limitReached ? L("p.reached", resetText(w.resets)) : L("p.week.reset", resetText(w.resets)))
                            .font(DS.small).foregroundStyle(u.limitReached ? DS.red : DS.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let f = u.five {
                    line("clock", L("p.five", "\(Int(f.left.rounded()))", inText(f.resets)), f.left)
                }
                ForEach(u.scoped.keys.sorted(), id: \.self) { k in
                    line("cpu", L("p.scoped", k, "\(Int(u.scoped[k]!.left.rounded()))"), u.scoped[k]!.left)
                }
            }
            if let e = st.error {
                if st.usage == nil && (e == .noLogin || e == .apiKeyOnly) { LoginHelp(m: m, s: s, e: e) }
                else { Notice(text: errorText(e, s), symbol: "exclamationmark.triangle.fill", color: DS.orange) }
            } else if st.usage == nil && !st.loading {
                Text(L("p.waiting")).font(DS.small).foregroundStyle(DS.dim)
            }
        }
        .card(padding: 12)
    }

    func bar(_ left: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(DS.text.opacity(0.08))
                Capsule().fill(left <= 25 ? level(left) : DS.accent).frame(width: max(left > 0 ? 6 : 0, g.size.width * left / 100))
            }
        }
        .frame(height: 7)
    }

    func line(_ symbol: String, _ text: String, _ left: Double) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(left <= 25 ? level(left) : DS.faint).frame(width: 14)
            Text(text).font(DS.small).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// Буква сервиса — как в строке меню («C» и «G»)
struct Letter: View {
    let s: Service
    var size: CGFloat = 30
    var body: some View {
        Text(s.letter).font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
            .foregroundStyle(s == .claude ? Color(red: 0.85, green: 0.47, blue: 0.34) : Color(red: 0.06, green: 0.64, blue: 0.5))
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28).fill(DS.text.opacity(0.07)))
    }
}

/// «Не найден вход» — что сделать по шагам
struct LoginHelp: View {
    @ObservedObject var m: LimitsModel
    let s: Service
    let e: LimitError
    var steps: [String] {
        if e == .apiKeyOnly { return [L("help.codex.apikey"), L("help.codex.2"), L("help.check")] }
        return s == .claude ? [L("help.claude.1"), L("help.claude.2"), L("help.check")] : [L("help.codex.1"), L("help.codex.2"), L("help.check")]
    }
    var checkButton: some View { SecondaryButton(title: L("p.check"), symbol: "arrow.clockwise") { m.refresh(force: true) } }
    var howto: some View {
        LinkText(title: L("p.howto"), symbol: "safari") {
            if !Kit.shared.isTest { NSWorkspace.shared.open(URL(string: s == .claude ? "https://docs.claude.com/en/docs/claude-code/setup" : "https://github.com/openai/codex")!) }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle.badge.questionmark").foregroundStyle(DS.orange)
                Text(errorText(e, s)).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { i, t in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(i + 1)").font(.system(size: 10, weight: .bold)).foregroundStyle(DS.onAccent)
                        .frame(width: 17, height: 17).background(Circle().fill(DS.accent))
                    Text(LocalizedStringKey(t)).font(DS.small).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { checkButton; howto.fixedSize() }
                VStack(alignment: .leading, spacing: 8) { checkButton; howto }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: DS.rSmall).fill(DS.orange.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: DS.rSmall).strokeBorder(DS.orange.opacity(0.22), lineWidth: 1))
    }
}

// MARK: мастер — последний шаг: нашёлся ли вход

struct OnboardingLogins: View {
    @ObservedObject var m: LimitsModel
    @State private var claude: Bool?
    @State private var codex: Bool?
    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                row(.claude, claude); Rectangle().fill(DS.line).frame(height: 1); row(.codex, codex)
            }
            .background(RoundedRectangle(cornerRadius: DS.r).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: DS.r).strokeBorder(DS.line, lineWidth: 1))
            .frame(maxWidth: 460)
            Text(L("finish.hint")).font(.system(size: 13)).foregroundStyle(DS.dim).multilineTextAlignment(.center).frame(maxWidth: 460)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { detect() }
    }
    func detect() {
        if let d = m.demo { claude = d != "nologin"; codex = d == "normal" || d == "low" || d == "stale"; return }
        if Kit.shared.isTest { claude = false; codex = false; return }
        DispatchQueue.global().async {
            let a = claudeLoginPresent(), b = codexLoginPresent()
            DispatchQueue.main.async { claude = a; codex = b }
        }
    }
    func row(_ s: Service, _ found: Bool?) -> some View {
        HStack(spacing: 10) {
            Letter(s: s, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(L(s == .claude ? "onb.claude" : "onb.codex")).font(.system(size: 13, weight: .semibold))
                Text(L(found == false ? (s == .claude ? "onb.claude.no" : "onb.codex.no") : "onb.found.detail")).font(DS.caption).foregroundStyle(DS.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if let f = found {
                StatusPill(text: L(f ? "onb.found" : "onb.notfound"), symbol: f ? "checkmark.circle.fill" : "questionmark.circle", kind: f ? .ok : .warn)
            } else { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

// MARK: «Основное»

struct LimitsSettings: View {
    @ObservedObject var m: LimitsModel
    var body: some View {
        VStack(alignment: .leading, spacing: DS.s6) {
            SettingsGroup(L("set.bar")) {
                SettingsRow("percent", L("set.bar.show"), detail: L("set.bar.show.detail")) {
                    ChoiceButtons(options: [(BarShow.left, L("set.bar.left"), ""), (BarShow.used, L("set.bar.used"), "")],
                                  selection: Binding(get: { m.barShow }, set: { m.barShow = $0 }))
                }
                SettingsRow("c.square", L("set.bar.claude"), detail: L("set.bar.claude.detail")) {
                    KitToggle(isOn: Binding(get: { m.showInBar(.claude) }, set: { m.setShowInBar(.claude, $0) }))
                }
                SettingsRow("g.square", L("set.bar.codex"), detail: L("set.bar.codex.detail"), divider: false) {
                    KitToggle(isOn: Binding(get: { m.showInBar(.codex) }, set: { m.setShowInBar(.codex, $0) }))
                }
            }
            SettingsGroup(L("set.warn")) {
                SettingsRow("bell.badge", L("set.warn.row"), detail: L("set.warn.detail"), divider: false) {
                    KitToggle(isOn: Binding(get: { m.warn }, set: { m.warn = $0 }))
                }
            }
            SettingsGroup(L("set.privacy"), footer: L("set.privacy.footer")) {
                SettingsRow("key", L("set.privacy.claude"), detail: L("set.privacy.claude.detail")) { EmptyView() }
                SettingsRow("key", L("set.privacy.codex"), detail: L("set.privacy.codex.detail"), divider: false) { EmptyView() }
            }
        }
    }
}

// MARK: самопроверка — на образцах ответов, без сети; настоящий вход только проверяется на наличие (без секрета)

@MainActor
enum SelfTest {
    static func run(_ m: LimitsModel, out: String) {
        var r: [String: Any] = [:]
        var ok = true
        func check(_ n: String, _ v: Bool, _ note: String = "") { r[n] = v ? "ok" : "FAIL \(note)"; if !v { ok = false } }
        // вход: разбор записей (образцы, не настоящие)
        let future = (Date().timeIntervalSince1970 + 3600) * 1000, past = (Date().timeIntervalSince1970 - 60) * 1000
        if case .success(let l) = parseClaudeCreds("{\"claudeAiOauth\":{\"accessToken\":\"x\",\"expiresAt\":\(future),\"subscriptionType\":\"max\"}}") {
            check("claude_creds", l.token == "x" && l.plan == "Max", l.plan)
        } else { check("claude_creds", false) }
        check("claude_creds_expired", parseClaudeCreds("{\"claudeAiOauth\":{\"accessToken\":\"x\",\"expiresAt\":\(past)}}").failure == .expired)
        check("claude_creds_empty", parseClaudeCreds("").failure == .noLogin && parseClaudeCreds("{\"other\":1}").failure == .noLogin)
        check("codex_auth_chatgpt", (try? parseCodexAuth(Data("{\"tokens\":{\"access_token\":\"t\",\"account_id\":\"a\"}}".utf8)).get())?.account == "a")
        check("codex_auth_apikey", parseCodexAuth(Data("{\"OPENAI_API_KEY\":\"sk-x\",\"tokens\":null}".utf8)).failure == .apiKeyOnly)
        check("codex_auth_broken", parseCodexAuth(Data("не json".utf8)).failure == .noLogin)   // i18n-ignore: образец
        // ответы серверов (образцы той же формы)
        let cj = """
        {"five_hour":{"utilization":38.0,"resets_at":"2026-12-06T15:00:00.000+00:00"},"seven_day":{"utilization":21.0,"resets_at":"2026-12-11T09:00:00+00:00"},
         "seven_day_opus":{"utilization":9,"resets_at":null},"limits":[{"kind":"weekly_scoped","percent":4,"scope":{"model":{"display_name":"Sonnet"}}}]}
        """
        if case .success(let u) = parseClaudeUsage(Data(cj.utf8), plan: "Max") {
            check("claude_usage", u.week?.used == 21 && u.five?.used == 38 && u.week?.resets != nil && u.scoped["Opus"]?.used == 9 && u.scoped["Sonnet"]?.used == 4, "\(u)")
        } else { check("claude_usage", false) }
        check("claude_usage_empty", parseClaudeUsage(Data("{}".utf8), plan: "").failure != nil)
        let gj = """
        {"plan_type":"plus","rate_limit":{"limit_reached":false,"primary_window":{"used_percent":12,"limit_window_seconds":18000,"reset_at":1765000000},
         "secondary_window":{"used_percent":55.5,"limit_window_seconds":604800,"reset_at":1765400000}}}
        """
        if case .success(let u) = parseCodexUsage(Data(gj.utf8)) {
            check("codex_usage", u.plan == "Plus" && u.five?.used == 12 && u.week?.used == 55.5, "\(u)")
        } else { check("codex_usage", false) }
        let gw = "{\"plan_type\":\"pro\",\"rate_limit\":{\"primary_window\":{\"used_percent\":70,\"limit_window_seconds\":604800}}}"
        check("codex_week_only", (try? parseCodexUsage(Data(gw.utf8)).get())?.week?.used == 70 && (try? parseCodexUsage(Data(gw.utf8)).get())?.five == nil)
        check("plan_names", planName("prolite") == "Pro Lite" && planName("max") == "Max" && planName("pro_lite") == "Pro Lite")
        check("http_codes", httpError(401) == .expired && httpError(403) == .expired && httpError(429) == .busy && httpError(500) == .bad("HTTP 500"))
        // состояние и строка меню — на временных данных, настройки потом вернуть
        let saved = (m.claude, m.codex, m.demo, m.barShow, m.warn)
        let keys = ["claude", "codex"].flatMap { s in [75, 90].map { "limits.warned.\(s).\($0)" } }
        let savedKeys = keys.map { m.d.object(forKey: $0) }
        defer {
            m.claude = saved.0; m.codex = saved.1; m.demo = saved.2; m.barShow = saved.3; m.warn = saved.4
            for (k, v) in zip(keys, savedKeys) { if let v { m.d.set(v, forKey: k) } else { m.d.removeObject(forKey: k) } }
        }
        m.demo = "selftest"
        let reset = Date().addingTimeInterval(86400)
        m.apply(.claude, .success(ServiceUsage(plan: "Max", week: LimitWindow(used: 21, resets: reset))))
        m.apply(.codex, .success(ServiceUsage(plan: "Plus", week: LimitWindow(used: 55, resets: reset))))
        m.barShow = .left
        check("bar_left", m.barTitle()?.string == "C\u{2009}79%  G\u{2009}45%", m.barTitle()?.string ?? "nil")
        m.barShow = .used
        check("bar_used", m.barTitle()?.string == "C\u{2009}21%  G\u{2009}55%", m.barTitle()?.string ?? "nil")
        m.setShowInBar(.codex, false)
        check("bar_hide_one", m.barTitle()?.string == "C\u{2009}21%")
        m.setShowInBar(.codex, true)
        // ошибка сети — старые цифры остаются; вход пропал — цифры убираются
        m.apply(.claude, .failure(.network))
        check("stale_kept", m.claude.weekLeft == 79 && m.claude.error == .network)
        m.apply(.codex, .failure(.noLogin))
        check("nologin_clears", m.codex.usage == nil && m.barTitle()?.string == "C\u{2009}21%")
        m.apply(.claude, .failure(.noLogin))
        check("no_bar_without_data", m.barTitle() == nil)
        // предупреждения 75/90 — по разу за неделю
        for k in keys { m.d.removeObject(forKey: k) }
        m.warn = true
        let u80 = ServiceUsage(week: LimitWindow(used: 80, resets: reset))
        check("warn_75", m.warnIfNeeded(.claude, u80) == [75])
        check("warn_once", m.warnIfNeeded(.claude, u80) == [])
        check("warn_90", m.warnIfNeeded(.claude, ServiceUsage(week: LimitWindow(used: 93, resets: reset))) == [90])
        check("warn_new_week", m.warnIfNeeded(.claude, ServiceUsage(week: LimitWindow(used: 76, resets: reset.addingTimeInterval(7 * 86400)))) == [75])
        m.warn = false
        check("warn_off", m.warnIfNeeded(.codex, u80) == [])
        // уровни и тексты
        check("levels", levelNS(50) == nil && levelNS(20) == .systemOrange && levelNS(5) == .systemRed)
        check("in_text", inText(Date().addingTimeInterval(2 * 3600 + 10 * 60 + 30)).contains("2") && !inText(nil).isEmpty)
        // настоящий вход на этом Mac — только есть/нет (секрет не читается, сеть не трогается)
        r["real_claude_login"] = claudeLoginPresent() ? "found" : "absent"
        r["real_codex_login"] = codexLoginPresent() ? "found" : "absent"
        r["ALL"] = ok ? "ok" : "FAIL"
        if let data = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: URL(fileURLWithPath: out)) }
    }
}

extension Result {
    var failure: Failure? { if case .failure(let e) = self { return e }; return nil }
}
