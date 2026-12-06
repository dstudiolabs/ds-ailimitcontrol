// Лимиты подписок Claude и ChatGPT (Codex): сколько недельного (и пятичасового) лимита осталось.
// (код взят из модулей UsageModule/GPTUsage Помощника DStudio и переписан для любого человека — без ai-account,
// диспетчера и запасных аккаунтов владельца)
//
// Откуда цифры — из входа самого человека на ЭТОМ Mac, наших серверов и ключей нет:
//  · Claude — вход Claude Code: Связка ключей, запись «Claude Code-credentials» (читаем через /usr/bin/security —
//    тем же путём, каким её записал Claude Code), запасной вариант — ~/.claude/.credentials.json.
//    Запрос GET https://api.anthropic.com/api/oauth/usage — то же показывает /usage в Claude Code.
//  · ChatGPT — вход Codex CLI: ~/.codex/auth.json (или $CODEX_HOME), запрос GET https://chatgpt.com/backend-api/wham/usage —
//    то же показывает /status в Codex.
// ТОЛЬКО ЧТЕНИЕ. Токены не обновляем (обновление меняет refresh-токен и могло бы разлогинить Claude Code / Codex),
// никуда не копируем и не пишем на диск. Протух — честно говорим «откройте Claude Code / Codex, он обновит вход сам».
import AppKit
import SwiftUI

enum Service: String, CaseIterable { case claude, codex
    var title: String { self == .claude ? "Claude" : "ChatGPT" }
    var letter: String { self == .claude ? "C" : "G" }
}

enum LimitError: Error, Equatable {
    case noLogin, apiKeyOnly, expired, network, busy, bad(String)
}

struct LimitWindow: Equatable {
    var used: Double          // 0…100
    var resets: Date?
    var left: Double { max(0, 100 - used) }
}

struct ServiceUsage: Equatable {
    var plan = ""
    var week: LimitWindow?
    var five: LimitWindow?
    var scoped: [String: LimitWindow] = [:]   // отдельные недельные лимиты моделей (Opus, Sonnet…)
    var limitReached = false
}

/// Состояние одного сервиса: последние цифры (могут быть немного старыми) + текущая ошибка
struct ServiceState: Equatable {
    var usage: ServiceUsage?
    var error: LimitError?
    var loading = false
    var updated: Date?
    /// главное число — сколько недели осталось
    var weekLeft: Double? {
        guard let u = usage else { return nil }
        if u.limitReached { return 0 }
        return u.week?.left
    }
}

// MARK: вход (только чтение)

struct ClaudeLogin { let token: String; let plan: String }

let CLAUDE_KEYCHAIN = "Claude Code-credentials"
var claudeCredsFile: String { (ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude") + "/.credentials.json" }
var codexAuthFile: String { (ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex") + "/auth.json" }

/// Есть ли вход Claude Code — без чтения самого секрета (атрибуты записи Связки ключей или файл)
func claudeLoginPresent() -> Bool {
    run("/usr/bin/security", ["find-generic-password", "-s", CLAUDE_KEYCHAIN], stderr: false, timeout: 10).0 == 0
        || FileManager.default.fileExists(atPath: claudeCredsFile)
}

/// Разобрать запись входа Claude Code (JSON из Связки ключей или .credentials.json)
func parseClaudeCreds(_ raw: String, now: Date = Date()) -> Result<ClaudeLogin, LimitError> {
    guard let data = raw.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
          let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let o = j["claudeAiOauth"] as? [String: Any], let t = o["accessToken"] as? String, !t.isEmpty else { return .failure(.noLogin) }
    if let exp = (o["expiresAt"] as? Double) ?? (o["expiresAt"] as? Int).map(Double.init), exp / 1000 < now.timeIntervalSince1970 { return .failure(.expired) }
    return .success(ClaudeLogin(token: t, plan: planName(o["subscriptionType"] as? String ?? "")))
}

func readClaudeLogin() -> Result<ClaudeLogin, LimitError> {
    let (code, out) = run("/usr/bin/security", ["find-generic-password", "-s", CLAUDE_KEYCHAIN, "-w"], stderr: false, timeout: 10)
    if code == 0, case .success(let l) = parseClaudeCreds(out) { return .success(l) }
    if code == 0, case .failure(.expired) = parseClaudeCreds(out) { return .failure(.expired) }
    if let f = try? String(contentsOfFile: claudeCredsFile, encoding: .utf8) { return parseClaudeCreds(f) }
    return .failure(.noLogin)
}

struct CodexLogin { let token: String; let account: String? }

func codexLoginPresent() -> Bool { FileManager.default.fileExists(atPath: codexAuthFile) }

/// Разобрать ~/.codex/auth.json: вход через ChatGPT (tokens) или только API-ключ (у ключа нет лимита подписки)
func parseCodexAuth(_ data: Data) -> Result<CodexLogin, LimitError> {
    guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .failure(.noLogin) }
    if let t = j["tokens"] as? [String: Any], let token = t["access_token"] as? String, !token.isEmpty {
        return .success(CodexLogin(token: token, account: t["account_id"] as? String))
    }
    if let k = j["OPENAI_API_KEY"] as? String, !k.isEmpty { return .failure(.apiKeyOnly) }
    return .failure(.noLogin)
}

func readCodexLogin() -> Result<CodexLogin, LimitError> {
    guard let d = FileManager.default.contents(atPath: codexAuthFile) else { return .failure(.noLogin) }
    return parseCodexAuth(d)
}

/// «prolite» → «Pro Lite», «max» → «Max»
func planName(_ raw: String) -> String {
    let k = raw.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
    let known = ["prolite": "Pro Lite", "plus": "Plus", "pro": "Pro", "max": "Max", "team": "Team", "business": "Business",
                 "enterprise": "Enterprise", "edu": "Edu", "free": "Free", "go": "Go"]
    return known[k] ?? raw.replacingOccurrences(of: "_", with: " ").capitalized
}

// MARK: запросы

func isoDate(_ s: Any?) -> Date? {
    guard let s = s as? String else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

func httpError(_ code: Int) -> LimitError {
    switch code {
    case 401, 403: return .expired
    case 429: return .busy
    default: return .bad("HTTP \(code)")
    }
}

/// Ответ /api/oauth/usage → цифры
func parseClaudeUsage(_ data: Data, plan: String) -> Result<ServiceUsage, LimitError> {
    guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .failure(.bad("JSON")) }
    var u = ServiceUsage(plan: plan)
    func win(_ o: Any?) -> LimitWindow? {
        guard let w = o as? [String: Any], let p = (w["utilization"] as? Double) ?? (w["utilization"] as? Int).map(Double.init) else { return nil }
        return LimitWindow(used: p, resets: isoDate(w["resets_at"]))
    }
    u.week = win(j["seven_day"])
    u.five = win(j["five_hour"])
    for (k, name) in [("seven_day_opus", "Opus"), ("seven_day_sonnet", "Sonnet")] { if let w = win(j[k]), w.used > 0 { u.scoped[name] = w } }
    for l in (j["limits"] as? [[String: Any]]) ?? [] {
        let kind = l["kind"] as? String
        let p = (l["percent"] as? Double) ?? (l["percent"] as? Int).map(Double.init) ?? 0
        if kind == "weekly_scoped", p > 0 {
            let name = ((l["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String ?? "Model"
            u.scoped[name] = LimitWindow(used: p, resets: isoDate(l["resets_at"]))
        }
        if kind == "weekly_all", u.week == nil { u.week = LimitWindow(used: p, resets: isoDate(l["resets_at"])) }
    }
    return u.week == nil && u.five == nil ? .failure(.bad("no data")) : .success(u)
}

/// Ответ /backend-api/wham/usage → цифры. Окно — по длине, не по названию: у части тарифов единственное окно — недельное.
func parseCodexUsage(_ data: Data) -> Result<ServiceUsage, LimitError> {
    guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .failure(.bad("JSON")) }
    var u = ServiceUsage(plan: planName(j["plan_type"] as? String ?? ""))
    let rl = j["rate_limit"] as? [String: Any] ?? [:]
    u.limitReached = rl["limit_reached"] as? Bool ?? false
    for k in ["primary_window", "secondary_window"] {
        guard let w = rl[k] as? [String: Any] else { continue }
        let at = ((w["reset_at"] as? Double) ?? (w["reset_at"] as? Int).map(Double.init)).map { Date(timeIntervalSince1970: $0) }
        guard let used = (w["used_percent"] as? Double) ?? (w["used_percent"] as? Int).map(Double.init) else { continue }
        let secs = (w["limit_window_seconds"] as? Double) ?? (w["limit_window_seconds"] as? Int).map(Double.init) ?? (k == "primary_window" ? 18000 : 604800)
        if secs >= 86400 { u.week = LimitWindow(used: used, resets: at) } else { u.five = LimitWindow(used: used, resets: at) }
    }
    return u.week == nil && u.five == nil ? .failure(.bad("no data")) : .success(u)
}

/// Синхронный GET (вызывать не на главном потоке)
func httpGet(_ url: String, headers: [String: String]) -> Result<Data, LimitError> {
    var req = URLRequest(url: URL(string: url)!, timeoutInterval: 15)
    for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
    var result: Result<Data, LimitError> = .failure(.network)
    let sem = DispatchSemaphore(value: 0)
    let cfg = URLSessionConfiguration.ephemeral          // без кэша и cookies на диске
    URLSession(configuration: cfg).dataTask(with: req) { data, resp, _ in
        defer { sem.signal() }
        guard let http = resp as? HTTPURLResponse else { return }
        result = http.statusCode == 200 ? .success(data ?? Data()) : .failure(httpError(http.statusCode))
    }.resume()
    _ = sem.wait(timeout: .now() + 20)
    return result
}

func fetchClaude() -> Result<ServiceUsage, LimitError> {
    switch readClaudeLogin() {
    case .failure(let e): return .failure(e)
    case .success(let l):
        return httpGet("https://api.anthropic.com/api/oauth/usage",
                       headers: ["Authorization": "Bearer \(l.token)", "anthropic-beta": "oauth-2025-04-20", "Accept": "application/json"])
            .flatMap { parseClaudeUsage($0, plan: l.plan) }
    }
}

func fetchCodex() -> Result<ServiceUsage, LimitError> {
    switch readCodexLogin() {
    case .failure(let e): return .failure(e)
    case .success(let l):
        var h = ["Authorization": "Bearer \(l.token)", "User-Agent": "codex_cli_rs", "Accept": "application/json"]
        if let a = l.account { h["ChatGPT-Account-Id"] = a }
        return httpGet("https://chatgpt.com/backend-api/wham/usage", headers: h).flatMap(parseCodexUsage)
    }
}

// MARK: модель программы

enum BarShow: String { case left, used }

@MainActor
final class LimitsModel: ObservableObject {
    @Published var claude = ServiceState()
    @Published var codex = ServiceState()
    @Published var demo: String?
    var onChange: () -> Void = {}
    private var timer: Timer?
    private var backoffUntil: [Service: Date] = [:]
    var d: UserDefaults { Kit.shared.defaults }

    // настройки
    var barShow: BarShow {
        get { BarShow(rawValue: d.string(forKey: "limits.bar") ?? "") ?? .left }
        set { d.set(newValue.rawValue, forKey: "limits.bar"); changed() }
    }
    func showInBar(_ s: Service) -> Bool { d.object(forKey: "limits.bar.\(s.rawValue)") as? Bool ?? true }
    func setShowInBar(_ s: Service, _ v: Bool) { d.set(v, forKey: "limits.bar.\(s.rawValue)"); changed() }
    var warn: Bool {
        get { d.object(forKey: "limits.warn") as? Bool ?? true }
        set { d.set(newValue, forKey: "limits.warn"); changed() }
    }

    func state(_ s: Service) -> ServiceState { s == .claude ? claude : codex }
    private func setState(_ s: Service, _ v: ServiceState) { if s == .claude { claude = v } else { codex = v } }
    private func changed() { objectWillChange.send(); onChange() }

    var lastUpdated: Date? { [claude.updated, codex.updated].compactMap { $0 }.max() }
    var loading: Bool { claude.loading || codex.loading }

    func start() {
        // в режиме проверки сами не ходим ни в Связку ключей за токеном, ни в сеть: только по команде (хук refresh)
        guard !Kit.shared.isTest else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    /// Открыли панель — обновить, если цифры старше минуты
    func panelOpened() {
        guard demo == nil, !Kit.shared.isTest else { return }
        if let t = lastUpdated, Date().timeIntervalSince(t) < 60 { return }
        refresh()
    }

    func refresh(force: Bool = false) {
        guard demo == nil else { return }
        for s in Service.allCases {
            var st = state(s)
            guard !st.loading else { continue }
            if !force, let b = backoffUntil[s], b > Date() { continue }   // попросили спрашивать реже — ждём
            st.loading = true; setState(s, st)
            DispatchQueue.global(qos: .utility).async {
                let r = s == .claude ? fetchClaude() : fetchCodex()
                DispatchQueue.main.async { MainActor.assumeIsolated { self.apply(s, r) } }
            }
        }
        changed()
    }

    func apply(_ s: Service, _ r: Result<ServiceUsage, LimitError>, at now: Date = Date()) {
        var st = state(s)
        st.loading = false
        switch r {
        case .success(let u): st.usage = u; st.error = nil; st.updated = now; backoffUntil[s] = nil; warnIfNeeded(s, u)
        case .failure(let e):
            st.error = e
            if e == .busy { backoffUntil[s] = now.addingTimeInterval(600) }
            // вход пропал совсем — старые цифры не показываем; сеть/занято/устарел — оставляем последние
            if e == .noLogin || e == .apiKeyOnly { st.usage = nil }
        }
        setState(s, st)
        changed()
    }

    /// Уведомление при переходе 75 и 90 % недели — один раз на порог за неделю (ключ — время сброса)
    @discardableResult
    func warnIfNeeded(_ s: Service, _ u: ServiceUsage) -> [Int] {
        guard warn, let w = u.week else { return [] }
        let used = u.limitReached ? 100 : w.used
        let period = w.resets.map { String(Int($0.timeIntervalSince1970 / 3600)) } ?? "?"
        var fired: [Int] = []
        for p in [75, 90] where used >= Double(p) {
            let key = "limits.warned.\(s.rawValue).\(p)"
            if d.string(forKey: key) != period {
                d.set(period, forKey: key)
                fired.append(p)
            }
        }
        if let p = fired.max() {
            notify(L("note.title", s.title), L("note.text", "\(Int(used.rounded()))", "\(Int(w.left.rounded()))", resetText(w.resets)))
            _ = p
        }
        return fired
    }

    // MARK: строка меню

    /// «C 79%  G 45%» — остаток (или израсходовано) недели; цвет — только когда пора обратить внимание
    func barTitle() -> NSAttributedString? {
        let out = NSMutableAttributedString()
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .bold)
        let small = NSFont.systemFont(ofSize: 10.5, weight: .heavy)
        for s in Service.allCases where showInBar(s) {
            let st = state(s)
            guard let left = st.weekLeft else { continue }
            if out.length > 0 { out.append(NSAttributedString(string: "  ", attributes: [.font: font])) }
            let v = barShow == .left ? left : 100 - left
            let c = levelNS(left)
            out.append(NSAttributedString(string: s.letter + "\u{2009}", attributes: [.font: small, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.7), .baselineOffset: 0.5]))
            out.append(NSAttributedString(string: "\(Int(v.rounded()))%", attributes: [.font: font, .foregroundColor: c ?? NSColor.labelColor]))
        }
        return out.length > 0 ? out : nil
    }

    func renderBar(_ item: NSStatusItem) {
        guard let b = item.button else { return }
        if let t = barTitle() {
            b.image = nil; b.attributedTitle = t
        } else {
            b.attributedTitle = NSAttributedString(string: "")
            b.image = LogoArt.menuIcon(symbol: "gauge.with.dots.needle.33percent")
        }
        b.toolTip = tooltip
    }

    var tooltip: String {
        let lines = Service.allCases.compactMap { s -> String? in
            guard let w = state(s).usage?.week else { return nil }
            return L("tip.line", s.title, "\(Int(state(s).weekLeft?.rounded() ?? 0))", resetText(w.resets))
        }
        return lines.isEmpty ? L("tip.none") : lines.joined(separator: "\n")
    }

    // MARK: демонстрация для снимков (без сети, без чтения входа)

    func setDemo(_ s: String) {
        if s == "off" { demo = nil; claude = ServiceState(); codex = ServiceState(); changed(); return }
        demo = s
        let now = Date()
        let cal = Calendar.current
        let weekReset = cal.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 5), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3 * 86400)
        let five = now.addingTimeInterval(2 * 3600 + 40 * 60)
        let normalC = ServiceUsage(plan: "Max", week: LimitWindow(used: 21, resets: weekReset), five: LimitWindow(used: 38, resets: five), scoped: ["Opus": LimitWindow(used: 9, resets: weekReset)])
        let normalG = ServiceUsage(plan: "Plus", week: LimitWindow(used: 55, resets: weekReset.addingTimeInterval(-86400 * 2 + 3600 * 5)), five: LimitWindow(used: 12, resets: now.addingTimeInterval(3600 * 4 + 600)))
        switch s {
        case "low":
            claude = ServiceState(usage: ServiceUsage(plan: "Pro", week: LimitWindow(used: 92, resets: weekReset), five: LimitWindow(used: 100, resets: five)), updated: now)
            codex = ServiceState(usage: ServiceUsage(plan: "Plus", week: LimitWindow(used: 100, resets: weekReset.addingTimeInterval(-86400)), limitReached: true), updated: now)
        case "nologin":
            claude = ServiceState(error: .noLogin); codex = ServiceState(error: .noLogin)
        case "mixed":
            claude = ServiceState(usage: normalC, updated: now); codex = ServiceState(error: .apiKeyOnly)
        case "stale":
            claude = ServiceState(usage: normalC, error: .expired, updated: now.addingTimeInterval(-3600 * 3))
            codex = ServiceState(usage: normalG, error: .network, updated: now.addingTimeInterval(-900))
        case "loading":
            claude = ServiceState(loading: true); codex = ServiceState(loading: true)
        default:
            claude = ServiceState(usage: normalC, updated: now); codex = ServiceState(usage: normalG, updated: now)
        }
        changed()
    }

    func stateDump() -> [String: Any] {
        func one(_ st: ServiceState) -> [String: Any] {
            ["weekLeft": st.weekLeft ?? -1, "five": st.usage?.five?.used ?? -1, "plan": st.usage?.plan ?? "", "error": st.error.map { "\($0)" } ?? "",
             "loading": st.loading, "updated": st.updated?.timeIntervalSince1970 ?? 0]
        }
        return ["claude": one(claude), "codex": one(codex), "barShow": barShow.rawValue, "warn": warn, "demo": demo ?? "",
                "barText": barTitle()?.string ?? ""]
    }
}

// MARK: тексты

/// цвет уровня по остатку: ≤10 % — красный, ≤25 % — оранжевый, иначе нет (обычный текст)
func levelNS(_ left: Double) -> NSColor? { left <= 10 ? .systemRed : left <= 25 ? .systemOrange : nil }
func level(_ left: Double) -> Color { left <= 10 ? DS.red : left <= 25 ? DS.orange : DS.green }

/// «чт, 11 дек., 09:00» на языке программы
func resetText(_ d: Date?) -> String {
    guard let d else { return "—" }
    let f = DateFormatter(); f.locale = currentLanguage.locale; f.setLocalizedDateFormatFromTemplate("EEE d MMM HH:mm")
    return f.string(from: d)
}

/// «через 2 ч 40 мин» / «через 3 д 14 ч»
func inText(_ d: Date?, now: Date = Date()) -> String {
    guard let d else { return "—" }
    let m = max(0, Int(d.timeIntervalSince(now) / 60))
    if m < 60 { return L("in.m", "\(m)") }
    if m < 1440 { return L("in.hm", "\(m / 60)", "\(m % 60)") }
    return L("in.dh", "\(m / 1440)", "\(m % 1440 / 60)")
}

func errorText(_ e: LimitError, _ s: Service) -> String {
    switch e {
    case .noLogin: return L(s == .claude ? "err.nologin.claude" : "err.nologin.codex")
    case .apiKeyOnly: return L("err.apikey")
    case .expired: return L(s == .claude ? "err.expired.claude" : "err.expired.codex")
    case .network: return L("err.network")
    case .busy: return L("err.busy")
    case .bad(let x): return L("err.bad", x)
    }
}
