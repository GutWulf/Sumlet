import Foundation

struct Quote {
    let date: String
    let table: String
    init(date: String, table: String) {
        self.date = date
        self.table = table
    }

    static func ruble(_ data: Data?) -> Quote? {
        guard let data, data.count < 4096,
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String:Any]], rows.count == 1,
              let row = rows.first, row["base"] as? String == "EUR", row["quote"] as? String == "RUB",
              let date = row["date"] as? String,
              (try? Date.ISO8601FormatStyle().year().month().day().parse(date)) != nil,
              let rate = row["rate"] as? Double, rate.isFinite, rate > 0 else { return nil }
        return Quote(date: date, table: "RUB=\(rate)")
    }

    init?(_ data: Data?) {
        guard let data, data.count < 65536 else { return nil }
        let parser = XMLParser(data: data)
        let reader = RateReader()
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), reader.values.count >= 20, reader.values["USD"] != nil,
              reader.values["GBP"] != nil, let date = reader.date,
              (try? Date.ISO8601FormatStyle().year().month().day().parse(date)) != nil else { return nil }
        self.date = date
        table = reader.values.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    }
}
private final class RateReader: NSObject, XMLParserDelegate {
    var date: String?
    var values: [String:Double] = [:]
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributesDict: [String:String]) {
        guard elementName == "Cube" else { return }
        if let day = attributesDict["time"] { date = day }
        if let code = attributesDict["currency"], code.count == 3, let text = attributesDict["rate"],
           let rate = Double(text), rate > 0, rate.isFinite {
            values[code] = rate
        }
    }
}

// Each source keeps its own last known good quote, timestamp and retry delay.
private final class Feed {
    let source: URL
    let cache: URL
    let parse: (Data?) -> Quote?
    private(set) var quote: Quote
    private(set) var failed = false
    private var attempted = Date.distantPast

    init(_ url: String, _ resource: String, _ ext: String, _ filename: String, _ parse: @escaping (Data?) -> Quote?) {
        self.parse = parse
        source = URL(string: url)!
        cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier!).appendingPathComponent(filename)
        let path = Bundle.main.url(forResource: resource, withExtension: ext)!
        quote = parse(try? Data(contentsOf: path))!
        if let cached = parse(try? Data(contentsOf: cache)), cached.date >= quote.date {
            quote = cached
            attempted = (try? cache.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
    }

    func due(_ now: Date) -> Bool {
        now.timeIntervalSince(attempted) > (failed ? 300 : 3600)
    }

    func receive(_ data: Data?) {
        attempted = Date()
        guard let data, let next = parse(data), next.date >= quote.date else {
            failed = true
            return
        }
        quote = next
        failed = false
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cache, options: .atomic)
    }
}

final class Rates {
    private let ecb = Feed("https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml",
                           "ecb", "xml", "daily.xml", Quote.init)
    private let rub = Feed("https://api.frankfurter.dev/v2/rates?base=EUR&quotes=RUB",
                           "rub", "json", "rub.json", Quote.ruble)
    private var pending = 0
    var busy: Bool { pending != 0 }
    var offline: Bool { ecb.failed || rub.failed }
    var dates: String { "ECB  " + ecb.quote.date + "    RUB  " + rub.quote.date }
    private(set) lazy var quote = combined()
    var changed: (() -> Void)?

    private func combined() -> Quote {
        Quote(date: ecb.quote.date, table: ecb.quote.table + " " + rub.quote.table)
    }

    func update(force: Bool = false) {
        guard !busy else {return}
        let now = Date()
        guard force || ecb.due(now) || rub.due(now) else {return}
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 15
        config.urlCache = nil
        let session = URLSession(configuration: config)
        for feed in [ecb, rub] where force || feed.due(now) {
            pending += 1
            session.dataTask(with: feed.source) { [weak self] data, response, _ in
                DispatchQueue.main.async {
                    guard let self else {return}
                    feed.receive((response as? HTTPURLResponse)?.statusCode == 200 ? data : nil)
                    self.pending -= 1
                    if !self.busy {
                        self.quote = self.combined()
                        self.changed?()
                    }
                }
            }.resume()
        }
        session.finishTasksAndInvalidate()
    }
    #if QA
    func simulateFailure() { rub.receive(nil); changed?() }
    #endif
}

func calculate(_ text: String, quote: Quote, at now: Date = Date()) -> [String] {
    let local = Calendar(identifier: .gregorian).dateComponents(in: .current, from: now)
    let date = String(format: "%04d-%02d-%02d", local.year!, local.month!, local.day!)
    let seconds = (local.hour! * 60 + local.minute!) * 60 + local.second!
    let result = sumlet_eval(text, quote.table, date, UInt32(seconds))
    defer { sumlet_free(result) }
    return String(cString: result).components(separatedBy: "\n")
}
