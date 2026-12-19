mod calendar;
mod lex;
mod russian;
mod value;
use std::collections::HashMap;
use std::ffi::{c_char, CStr, CString};
use value::{lookup, Kind::*, Value};

type Result<T> = std::result::Result<T, &'static str>;
type Rates = HashMap<String, f64>;
const NUMBER: &str = "Expected a number";
struct Sheet<'a> {
    rates: &'a Rates,
    today: f64,
    now: f64,
    vars: HashMap<String, Value<'a>>,
    last: Option<Value<'a>>,
    total: Option<Result<Value<'a>>>,
    count: usize,
}
struct Parser<'s, 'a> {
    words: &'s [String],
    i: usize,
    sheet: &'s Sheet<'a>,
}

impl<'s, 'a> Parser<'s, 'a> {
    fn peek(&self) -> &'s str {
        self.words.get(self.i).map(String::as_str).unwrap_or("")
    }
    fn take(&mut self) -> &'s str {
        let s = self.peek();
        self.i += 1;
        s
    }
    fn eat(&mut self, s: &str) -> bool {
        if self.peek() == s {
            self.i += 1;
            true
        } else {
            false
        }
    }
    fn unit(&self, s: &str) -> Option<Value<'a>> {
        lookup(s, self.sheet.rates)
    }
    fn integer(&mut self) -> Result<i32> {
        self.take().parse().map_err(|_| NUMBER)
    }
    fn atom(&mut self, depth: usize) -> Result<Value<'a>> {
        let t = self.take();
        if t.is_empty() {
            return Err("Incomplete");
        }
        if let Some(v) = self.sheet.vars.get(t) {
            return Ok(*v);
        }
        match t {
            "+" | "-" => {
                let x = self.expr(30, depth + 1)?;
                Ok(x.with(if t == "-" { -x.n } else { x.n }))
            }
            "(" => {
                // Give each group the full grammar, bounded by its own closing
                // parenthesis. A rate inside a group cannot claim the outer line.
                let start = self.i;
                let mut nesting = 0;
                loop {
                    match self.take() {
                        "" => return Err("Missing )"),
                        "(" => nesting += 1,
                        ")" if nesting == 0 => break,
                        ")" => nesting -= 1,
                        _ => {}
                    }
                }
                Parser {
                    words: &self.words[start..self.i - 1],
                    i: 0,
                    sheet: self.sheet,
                }
                .parse(depth + 1)
                .map(|(value, _)| value)
            }
            "ans" | "prev" | "previous" => self.sheet.last.ok_or("No previous result"),
            "sum" | "total" | "average" | "avg" => {
                let x = self.sheet.total.ok_or("No values")??;
                Ok(if matches!(t, "avg" | "average") {
                    x.with(x.n / self.sheet.count as f64)
                } else {
                    x
                })
            }
            "pi" => Ok(Value::num(std::f64::consts::PI)),
            "e" => Ok(Value::num(std::f64::consts::E)),
            "sqrt" | "√" | "abs" | "round" | "floor" | "ceil" | "ln" | "log" | "sin" | "cos"
            | "tan" | "exp" => {
                let x = self.expr(40, depth + 1)?;
                let a = x.n;
                if x.kind != Scalar && !matches!(t, "abs" | "round" | "floor" | "ceil") {
                    return Err("Use a number");
                }
                x.with(match t {
                    "abs" => a.abs(),
                    "round" => a.round(),
                    "floor" => a.floor(),
                    "ceil" => a.ceil(),
                    "ln" => a.ln(),
                    "log" => a.log10(),
                    "sin" => a.sin(),
                    "cos" => a.cos(),
                    "tan" => a.tan(),
                    "exp" => a.exp(),
                    _ => a.sqrt(),
                })
                .check()
            }
            "today" | "yesterday" | "tomorrow" => Ok(Value::new(
                self.sheet.today
                    + match t {
                        "yesterday" => -1.,
                        "tomorrow" => 1.,
                        _ => 0.,
                    },
                Date,
            )),
            "now" | "noon" | "midnight" => Ok(Value::new(
                match t {
                    "noon" => 43200.,
                    "midnight" => 0.,
                    _ => self.sheet.now,
                },
                Time,
            )),
            _ if t.contains(':')
                || (t.parse::<u32>().is_ok() && matches!(self.peek(), "am" | "pm")) =>
            {
                let suffix = if matches!(self.peek(), "am" | "pm") {
                    self.take()
                } else {
                    ""
                };
                Ok(Value::new(calendar::time(t, suffix)?, Time))
            }
            _ if t.len() == 10 && t.contains('-') && t.as_bytes()[4] == b'-' => {
                Ok(Value::new(calendar::iso(t)?, Date))
            }
            _ if calendar::month(t).is_some()
                || (t.parse::<i32>().is_ok() && calendar::month(self.peek()).is_some()) =>
            {
                let (m, d) = if let Some(m) = calendar::month(t) {
                    (m, self.integer()?)
                } else {
                    (
                        calendar::month(self.take()).ok_or("Invalid date")?,
                        t.parse().map_err(|_| NUMBER)?,
                    )
                };
                let y = if self.peek().len() == 4 && self.peek().parse::<i32>().is_ok() {
                    self.integer()?
                } else {
                    calendar::parts(self.sheet.today)?.0
                };
                Ok(Value::new(calendar::day(y, m, d)?, Date))
            }
            _ if self.unit(t).is_some_and(|v| v.kind == Money) => {
                let u = self.unit(t).ok_or("Unknown currency")?;
                if matches!(self.peek(), "to" | "in" | "as") {
                    return Ok(u);
                }
                let x = self.expr(50, depth + 1)?;
                if x.kind != Scalar {
                    return Err("Expected amount");
                }
                Ok(u.with(x.n))
            }
            _ => Value::num(t.parse().map_err(|_| "Unknown name")?).check(),
        }
    }
    fn expr(&mut self, min: u8, depth: usize) -> Result<Value<'a>> {
        if depth > 64 {
            return Err("Too deeply nested");
        }
        let mut x = self.atom(depth)?;
        loop {
            let word = self.peek();
            if x.kind == Scalar && self.eat("%") {
                x = Value::new(x.n, Percent);
                continue;
            }
            if matches!(word, "k" | "million" | "thousand" | "billion")
                && matches!(x.kind, Scalar | Money)
            {
                self.take();
                x = x
                    .with(
                        x.n * match word {
                            "million" => 1e6,
                            "billion" => 1e9,
                            _ => 1e3,
                        },
                    )
                    .check()?;
                continue;
            }
            if self.eat("!") {
                if x.kind != Scalar || x.n.fract() != 0. || !(0.0..=170.).contains(&x.n) {
                    return Err("Use 0–170");
                }
                x = Value::num((1..=x.n as u32).fold(1., |a, b| a * b as f64));
                continue;
            }
            if x.kind == Scalar
                && (word != "in"
                    || self.i + 1 == self.words.len()
                    || self
                        .words
                        .get(self.i + 1)
                        .is_some_and(|n| matches!(n.as_str(), "to" | "in" | "+" | "-" | ")")))
            {
                self.eat("°");
                if let Some(u) = self.unit(self.peek()) {
                    self.take();
                    x = u.with(x.n);
                    continue;
                }
            }
            if word == "to" && matches!(x.kind, Time | Date) {
                break;
            }
            if min <= 2 && matches!(word, "to" | "in" | "as" | "into") {
                self.take();
                self.eat("°");
                let target = self.take();
                let target = if x.kind == Money && matches!(target, "pound" | "pounds") {
                    "gbp"
                } else {
                    target
                };
                let u = self.unit(target).ok_or("Unknown unit")?;
                if x.kind == Scalar {
                    return Err("Source unit needed");
                }
                x = x.to(u)?;
                continue;
            }
            if min <= 10
                && matches!(x.kind, Duration | Months | Length)
                && word.parse::<f64>().is_ok()
            {
                let r = self.expr(40, depth + 1)?;
                if r.kind != x.kind {
                    return Err("Check units");
                }
                x = x.op("+", r)?;
                continue;
            }
            let (op, prec) = match word {
                "+" | "plus" | "and" => ("+", 10),
                "-" | "minus" => ("-", 10),
                "*" | "x" | "times" | "of" => ("*", 20),
                "/" | "over" => ("/", 20),
                "mod" => ("mod", 20),
                "^" => ("^", 30),
                "off"
                    if min > 0
                        && self.words.get(self.i + 1).is_none_or(|s| {
                            matches!(s.as_str(), "in" | "to" | ")" | "+" | "-")
                        }) =>
                {
                    break
                }
                "off" => ("off", 15),
                "with" => ("with", 10),
                _ if min <= 10
                    && self.words.get(self.i + 1).is_some_and(|w| w == "%")
                    && word.parse::<f64>().is_ok() =>
                {
                    ("trailing", 10)
                }
                "(" | "pi" if x.kind == Scalar => ("*", 20),
                _ => break,
            };
            if prec < min {
                break;
            }
            if op != "trailing" && !matches!(word, "(" | "pi") {
                self.take();
            }
            if op == "off" && x.kind != Percent {
                return Err("Use % off");
            }
            if op == "off" && self.peek().is_empty() {
                return Err("Add a price");
            }
            let rhs = self.expr(if op == "^" { prec } else { prec + 1 }, depth + 1)?;
            x = if op == "off" {
                rhs.op("-", x)?
            } else if rhs.kind == Percent
                && matches!(op, "with" | "trailing" | "-")
                && self.eat("off")
            {
                x.op("-", rhs)?
            } else if matches!(op, "with" | "trailing" | "+")
                && rhs.kind == Percent
                && (self.eat("tax") || self.eat("tip") || self.eat("vat"))
            {
                x.op("+", rhs)?
            } else {
                x.op(op, rhs)?
            };
        }
        Ok(x)
    }

    fn at_level(&self, matches: impl Fn(&str, &str) -> bool) -> bool {
        let mut nesting = 0;
        for (i, word) in self.words.iter().enumerate().skip(self.i) {
            match word.as_str() {
                "(" => nesting += 1,
                ")" => nesting -= 1,
                w if nesting == 0
                    && matches(w, self.words.get(i + 1).map_or("", String::as_str)) =>
                {
                    return true
                }
                _ => {}
            }
        }
        false
    }

    fn finance(&mut self, mode: &str, depth: usize) -> Result<(Value<'a>, &'static str)> {
        if !self.eat("on") {
            self.eat("of");
        }
        // Stop before a bare rate in "10 000 eur 5% for 3 years".
        let has_at = self.at_level(|word, _| matches!(word, "at" | "@"));
        let p = self.expr(if has_at { 0 } else { 11 }, depth)?;
        if !matches!(p.kind, Money | Scalar) || p.n < 0. {
            return Err("Check principal");
        }
        if has_at && !self.eat("at") && !self.eat("@") {
            return Err("Add at 5%");
        }
        let apr = self.expr(21, depth)?;
        if apr.kind != Percent || apr.n < 0. {
            return Err("Check annual rate");
        }
        self.eat("apr");
        if !self.eat("for") && !self.eat("over") {
            return Err("Add for 10 years");
        }
        let term = self.expr(0, depth)?;
        if term.kind != Months || term.n <= 0. {
            return Err("Use months or years");
        }
        let n = term.n * term.scale;
        if n.fract() != 0. || n > 12000. {
            return Err("Check loan term");
        }
        let i = apr.n / 1200.;
        let monthly = if i == 0. {
            p.n / n
        } else {
            p.n * i / (-(-n * i.ln_1p()).exp_m1())
        };
        let (amount, suffix) = match mode {
            "annual" => (p.n * (n / 12. * (apr.n / 100.).ln_1p()).exp(), ""),
            "compound" | "savings" => (p.n * (n * i.ln_1p()).exp(), ""),
            "interest" => (p.n * i * n, ""),
            "cost" => (monthly * n - p.n, ""),
            _ if self.eat("monthly") => (monthly, " / mo"),
            _ => {
                self.eat("total");
                // Multiply before rounding. Rounding each payment first can
                // introduce a difference of several cents over a long term.
                (if i == 0. { p.n } else { monthly * n }, "")
            }
        };
        Ok((
            if p.kind == Scalar {
                p.with((amount * 100.).round() / 100.)
            } else {
                p.with(amount)
            }
            .check()?,
            suffix,
        ))
    }
    fn parse(&mut self, depth: usize) -> Result<(Value<'a>, &'static str)> {
        if depth > 64 {
            return Err("Too deeply nested");
        }
        let (x, suffix) = match self.peek() {
            "annual" | "credit" | "loan" | "mortgage" | "payment" | "savings" | "compound"
            | "interest" | "cost"
                if !self.sheet.vars.contains_key(self.peek()) =>
            {
                let mode = self.take();
                self.finance(mode, depth)?
            }
            _ if self.at_level(|word, next| {
                matches!(word, "%" | "apr") && matches!(next, "for" | "over")
            }) =>
            {
                self.finance("annual", depth)?
            }
            "in" => {
                self.take();
                let span = self.expr(0, depth)?;
                (Value::new(self.sheet.today, Date).op("+", span)?, "")
            }
            "days"
                if self
                    .words
                    .get(1)
                    .is_some_and(|w| matches!(w.as_str(), "until" | "since")) =>
            {
                self.take();
                let since = self.take() == "since";
                let end = self.expr(0, depth)?;
                let start = Value::new(self.sheet.today, Date);
                (
                    if since {
                        start.op("-", end)?
                    } else {
                        end.op("-", start)?
                    },
                    "",
                )
            }
            _ => {
                let range = self.eat("from");
                let mut x = self.expr(0, depth)?;
                if range && !matches!(self.peek(), "until" | "till" | "to") {
                    return Err("Add end time");
                }
                if self.eat("ago") {
                    x = Value::new(self.sheet.today, Date).op("-", x)?;
                } else if self.eat("from") {
                    let from = self.expr(0, depth)?;
                    x = from.op("+", x)?;
                } else if matches!(self.peek(), "until" | "till" | "to") {
                    self.take();
                    if !matches!(x.kind, Date | Time) {
                        return Err("Check interval");
                    }
                    x = self.expr(0, depth)?.op("-", x)?;
                    if x.kind == Duration && x.n < 0. && x.label == "h" {
                        x.n += 24.;
                    }
                } else if self.eat("is") {
                    if !self.eat("what") || !self.eat("%") || !self.eat("of") {
                        return Err("Use is what % of");
                    }
                    let base = self.expr(0, depth)?;
                    let ratio = x.op("/", base)?;
                    if ratio.kind != Scalar {
                        return Err("Check units");
                    }
                    x = Value::new(ratio.n * 100., Percent);
                }
                (x, "")
            }
        };
        if !self.peek().is_empty() {
            return Err("Check expression");
        }
        Ok((x.check()?, suffix))
    }
}
impl<'a> Sheet<'a> {
    // Try the full grammar first. On annotated lines, keep known operands,
    // units and operators in order. Never invent an operator between amounts.
    fn expression(&self, words: &mut Vec<String>) -> Result<Option<(Value<'a>, &'static str)>> {
        let parse = |tokens: &[String]| {
            Parser {
                words: tokens,
                i: 0,
                sheet: self,
            }
            .parse(0)
        };
        let err = match parse(words) {
            Ok(answer) => return Ok(Some(answer)),
            Err(e) => e,
        };
        let has_number = words
            .iter()
            .any(|w| w.as_bytes().iter().any(u8::is_ascii_digit));
        let has_text = words.iter().any(|w| w.chars().any(char::is_alphabetic));
        if !has_text {
            return Err(err);
        }
        if !has_number && !words.iter().any(|w| self.vars.contains_key(w)) {
            if words.len() == 1
                && matches!(
                    words[0].as_str(),
                    "avg" | "average" | "total" | "sum" | "ans" | "prev" | "previous"
                )
            {
                return Err(err);
            }
            return Ok(None);
        }

        let original_len = words.len();
        let term = words.iter().any(|w| {
            matches!(
                w.as_str(),
                "month" | "months" | "mo" | "years" | "year" | "yr" | "yrs"
            )
        });
        let percent = words.iter().any(|w| w == "%");
        words.retain(|w| {
            let t = w.as_str();
            if t.as_bytes().first().is_some_and(u8::is_ascii_digit)
                || self.vars.contains_key(t)
                || calendar::month(t).is_some()
                || lookup(t, self.rates).is_some()
            {
                return true;
            }
            match t {
                "annual" | "credit" | "loan" | "mortgage" | "payment" | "savings" | "compound"
                | "interest" | "cost" | "at" | "apr" | "for" | "monthly" | "total" => {
                    term && percent
                }
                "off" | "tip" | "tax" | "vat" | "with" | "of" | "is" | "what" => percent,
                "ans" | "previous" | "prev" | "pi" | "e" | "sqrt" | "abs" | "round" | "floor"
                | "ceil" | "ln" | "log" | "sin" | "cos" | "tan" | "exp" | "today" | "yesterday"
                | "tomorrow" | "now" | "noon" | "midnight" | "am" | "pm" | "ago" | "from"
                | "until" | "since" | "till" | "k" | "million" | "thousand" | "billion" | "to"
                | "as" | "into" | "and" | "plus" | "minus" | "times" | "x" | "over" | "mod" => true,
                "." | ":" | ";" | "?" | "'" | "’" | "\"" => false,
                _ => !t.chars().all(|c| c.is_alphabetic() || c == '_'),
            }
        });
        if words.len() == original_len {
            return Err(err);
        }
        if words.is_empty() {
            return Ok(None);
        }
        // An annotation such as "(lunch)" can leave a pair of empty brackets.
        let mut kept = 0;
        for i in 0..words.len() {
            if words[i] == ")" && kept > 0 && words[kept - 1] == "(" {
                kept -= 1;
            } else {
                words.swap(kept, i);
                kept += 1;
            }
        }
        words.truncate(kept);
        parse(words).map(Some)
    }

    fn line(&mut self, line: &str) -> Result<String> {
        let line = line
            .split('#')
            .next()
            .unwrap_or("")
            .split("//")
            .next()
            .unwrap_or("")
            .trim();
        if line.is_empty() {
            self.total = None;
            self.count = 0;
            return Ok(String::new());
        }
        if line.len() > 4096 {
            return Err("Line too long");
        }
        let mut name = None;
        let mut body = line.trim_end_matches('=').trim();
        if let Some((key, value)) = body.split_once('=') {
            let key = key.trim().to_lowercase();
            if key.is_empty() || !key.chars().all(|c| c.is_alphabetic() || c == '_') {
                if !line.bytes().any(|c| c.is_ascii_digit()) {
                    return Ok(String::new());
                }
                return Err("Use a name");
            }
            self.vars.remove(&key);
            name = Some(key);
            body = value.trim();
        } else if let Some((label, value)) = body.split_once(':') {
            if label.chars().all(|c| c.is_alphabetic() || c == ' ') {
                body = value.trim();
            }
        }
        if body.is_empty() {
            return Ok(String::new());
        }
        let mut words = lex::tokens(body)?;
        let ru = !body.is_ascii() && russian::normalize(&mut words, &self.vars);
        let Some((x, suffix)) = self.expression(&mut words)? else {
            // Notes do not replace the previous answer or change a running total.
            return Ok(String::new());
        };
        let display = x.display(ru)?
            + if ru && suffix == " / mo" {
                " / мес"
            } else {
                suffix
            };
        if let Some(name) = name {
            self.vars.insert(name, x);
        }
        self.last = Some(x);
        if !matches!(
            words.first().map(String::as_str),
            Some("sum" | "total" | "avg" | "average")
        ) {
            self.total = Some(match self.total {
                None => Ok(x),
                Some(prev) => prev.and_then(|v| {
                    if v.kind != x.kind || matches!(x.kind, Date | Time | Percent) {
                        Err("Mixed values")
                    } else {
                        v.op("+", x)
                    }
                }),
            });
            self.count += 1;
        }
        Ok(display)
    }
}
pub fn evaluate(input: &str, rates: &str, date: &str, seconds: u32) -> String {
    let mut fx = Rates::new();
    for pair in rates.split_whitespace() {
        if let Some((code, s)) = pair.split_once('=') {
            if let Ok(v) = s.parse::<f64>() {
                if v.is_finite()
                    && v > 0.
                    && code.len() == 3
                    && code.bytes().all(|c| c.is_ascii_uppercase())
                {
                    fx.insert(code.to_owned(), v);
                }
            }
        }
    }
    fx.insert("EUR".into(), 1.);
    let mut sheet = Sheet {
        rates: &fx,
        today: calendar::iso(date).unwrap_or(0.),
        now: seconds as f64,
        vars: HashMap::new(),
        last: None,
        total: None,
        count: 0,
    };
    let mut output = String::with_capacity(input.len());
    for (index, line) in input.split('\n').enumerate() {
        if index != 0 {
            output.push('\n');
        }
        match sheet.line(line) {
            Ok(text) => output.push_str(&text),
            Err(error) => {
                output.push('!');
                output.push_str(error);
            }
        }
    }
    output
}

/// # Safety
/// All arguments must point to live, NUL-terminated UTF-8 strings for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn sumlet_eval(
    input: *const c_char,
    rates: *const c_char,
    date: *const c_char,
    seconds: u32,
) -> *mut c_char {
    let result = evaluate(
        &CStr::from_ptr(input).to_string_lossy(),
        &CStr::from_ptr(rates).to_string_lossy(),
        &CStr::from_ptr(date).to_string_lossy(),
        seconds,
    );
    CString::new(result).unwrap_or_default().into_raw()
}
/// # Safety
/// Pass exactly once each pointer returned by sumlet_eval.
#[no_mangle]
pub unsafe extern "C" fn sumlet_free(ptr: *mut c_char) {
    drop(CString::from_raw(ptr))
}

#[cfg(test)]
mod tests {
    use super::*;
    fn run(s: &str) -> String {
        evaluate(s, "USD=1.25 JPY=150 GBP=0.8", "2024-01-31", 53100)
    }
    #[test]
    fn russian_results() {
        let shown = run("-1234567.89\n€1234.56\n2.5%\n1234.5 kg\n1.25e-10");
        assert_eq!(
            shown,
            "-1 234 567,89\n1 234,56 €\n2,5 %\n1 234,5 kg\n1,2500000e-10"
        );
        assert_eq!(run(&shown), shown);
        assert_eq!(run("1,234 + 5"), "1 239");
    }
    #[test]
    fn basic() {
        assert_eq!(run("2+3*4\n2^3^2\n-2^2\n(5+3)²\n3!\n2(3+4)\n0.1+0.2\nsqrt(81) + 2\n1,200.40 / 2\n3,5 × 2"),"14\n512\n-4\n64\n6\n14\n0,3\n11\n600,2\n7")
    }
    #[test]
    fn discounts() {
        assert_eq!(
            run(
                "20% off $120\n15% of 90\n250 - 10% + 20%\n40 is what percent of 80?\n€50 plus 21%"
            ),
            "96,00 $\n13,5\n270\n50 %\n60,50 €"
        )
    }
    #[test]
    fn banking() {
        assert_eq!(run("mortgage $300k at 6% for 30 years monthly\nloan 1200 at 0% over 12 months monthly\ninterest €2k at 5% for 2 years\nsavings $1000 at 6% for 1 year\ncost $1000 at 6% for 1 year"),"1 798,65 $ / mo\n100 / mo\n200,00 €\n1 061,68 $\n32,80 $")
    }
    #[test]
    fn credit_repayment() {
        let car = "car credit 50 000 EUR at 2,5% for 5 years";
        assert_eq!(run(&format!("{car} monthly")), "887,37 € / mo");
        assert_eq!(run(&format!("{car} total")), "53 242,08 €");
        assert_eq!(run(car), "53 242,08 €");
        assert_eq!(
            run("credit €50k at 2.5% for 60 months MONTHLY"),
            "887,37 € / mo"
        );
        assert_eq!(run("loan €15k at 5% for 48 months"), "16 581,09 €");
        assert_eq!(
            run("mortgage $300k at 6% for 30 years total"),
            "647 514,57 $"
        );
        assert_eq!(run("loan 1200 at 0% over 12 months"), "1 200");
        assert_eq!(
            run("credit $1k at 6% for 1 year total\n10\ntotal"),
            "1 032,80 $\n10\n!Mixed values"
        );
        assert_eq!(run("10\n20\ntotal"), "10\n20\n30");
        assert!(run("loan 1000 at 5% for 5 years monthly total").starts_with('!'));
    }
    #[test]
    fn money() {
        assert_eq!(
            run("convert 50 dollars to euros\n€1 + $5\nUSD in JPY\n100 GBP to USD\n€1.005"),
            "40,00 €\n5,00 €\n120 ¥\n156,25 $\n1,01 €"
        )
    }
    #[test]
    fn units() {
        assert_eq!(run("2 hours 30 min in minutes\n5 km to m\n32°F in °C\n1 GiB to MiB\n5 ft 6 inches to cm\n10 kg / 5 g"),"150 min\n5 000 m\n0 °C\n1 024 MiB\n167,64 cm\n2 000")
    }
    #[test]
    fn dates() {
        assert_eq!(run("today + 1 month\n2024-03-01 - today\ndays until Feb 29, 2024\n2 weeks from today\n3 days ago\nnow + 45 min\n9am until 5:30 pm\n23:45 + 1 hour\n2024-02-29 + 1 year"),"Feb 29, 2024\n30 days\n29 days\nFeb 14, 2024\nJan 28, 2024\n15:30\n8,5 h\n00:45\nFeb 28, 2025")
    }
    #[test]
    fn notebook() {
        assert_eq!(
            run("# Budget\nFood: €12\nrent = €100\nsum\naverage\n\nrent * 2\nans - 10%"),
            "\n12,00 €\n100,00 €\n112,00 €\n56,00 €\n\n200,00 €\n180,00 €"
        )
    }
    #[test]
    fn phrases() {
        assert_eq!(
            run("from 10pm to 1:30am\n9am to 5pm\nhow many days until Feb 5?\n3 hours from now"),
            "3,5 h\n8 h\n5 days\n17:45"
        );
        assert_eq!(run("100 euros with a 10% discount\n$60 15% tip\n€40 25% off\n50 dollars in pounds\n100 plus 20% VAT"),"90,00 €\n69,00 $\n30,00 €\n32,00 £\n120");
        assert_eq!(
            run("cost = 1.234,56 EUR\ncost / 2\n0,125 + 0.125\n$1,234.56"),
            "1 234,56 €\n617,28 €\n0,25\n1 234,56 $"
        );
    }
    #[test]
    fn spaced_amounts() {
        assert_eq!(
            run("1 800.5 - 50\n10 800,5 - 35\n1\u{a0}200\u{202f}000,25 + 0.75\n2\u{2009}000,125"),
            "1 750,5\n10 765,5\n1 200 001\n2 000,125"
        );
        assert!(run("1 23 + 4").starts_with('!'));
    }
    #[test]
    fn shorthand_savings() {
        assert_eq!(run("10 000 eur 5% for 3 years\n€10 000 at 5% for 36 months\nprincipal = 10 000 EUR\nprincipal 5% over 3 years\n100 100% for 1 year"),"11 576,25 €\n11 576,25 €\n10 000,00 €\n11 576,25 €\n200");
        assert_eq!(run("10 000 eur 0% for 3 years\n10 000 eur 5,5% for 1 year\nsavings 10 000 eur 5% for 3 years"),"10 000,00 €\n10 550,00 €\n11 614,72 €");
    }
    #[test]
    fn rubles() {
        assert_eq!(
            evaluate(
                "500 USD - 20% in rub\n₽8 000 in eur\n1 000 rubles to USD",
                "USD=1.25 RUB=100",
                "2026-12-18",
                0
            ),
            "32 000,00 ₽\n80,00 €\n12,50 $"
        );
    }
    #[test]
    fn annotated_lines() {
        let input = "Расходы на месяц\nКредиты 300 000 + 500 000 RUB\nПогашение 25 000 RUB + ещё 20 000 RUB всего\nЭто просто заметка\nsum";
        assert_eq!(
            evaluate(input, "RUB=90", "2026-12-18", 0),
            "\n800 000,00 ₽\n45 000,00 ₽\n\n845 000,00 ₽"
        );
        assert_eq!(run("Coffee 10 euros + lunch 15 euros each\nMy notes and ideas.\nans / 5\nRent: \nTrip budget 25 + 15 tickets"),"25,00 €\n\n5,00 €\n\n40");
        assert_eq!(run("price = 20 dollars each\nMy final price + 10% tax\nshopping list\n10 (lunch) + 5 (coffee)"),"20,00 $\n22,00 $\n\n15");
        assert_eq!(
            run("Remember to call\nРасходы на дом\nNotes and ideas = plans\nA heading:"),
            "\n\n\n"
        );
        assert!(run("Groceries 10 / 0 apples").contains("Divide by zero"));
        assert!(run("Rent 20 coffee 30").starts_with('!'));
    }
    fn ru(s: &str) -> String {
        evaluate(s, "USD=1.25 RUB=100 GBP=0.8", "2024-01-31", 53100)
    }

    #[test]
    fn nested_finance() {
        for amount in [
            "1500000 RUB at 12% for 1 year",
            "1 500 000 руб под 12% на 1 год",
            "вклад 1,5 млн рублей под 12% годовых на 1 год",
        ] {
            assert_eq!(
                ru(&format!("({amount}) - 1 500 000 - 13%\n({amount})")),
                "156 600,00 ₽\n1 680 000,00 ₽"
            );
        }
        assert_eq!(
            ru("((100 руб 10% на 1 год) + (100 RUB at 20% for 1 year)) * 2"),
            "460,00 ₽"
        );
        assert_eq!(
            ru("(кредит 1200 руб под 0% на 1 год ежемесячно) + 10"),
            "110,00 ₽"
        );
        assert_eq!(ru("(100 евро под 10% на 1 год) в рубли"), "11 000,00 ₽");
        assert!(ru("(100 руб под 5% на 1 год").starts_with('!'));
        assert!(ru(&format!("{}1{}", "(".repeat(80), ")".repeat(80))).starts_with('!'));
    }

    #[test]
    fn russian_banking() {
        assert_eq!(ru("Сбережения 10 000 eur 5% for 3 years"), "11 576,25 €");
        assert_eq!(
            ru("кредит 50 000 евро на 5 лет под 2,5% годовых ежемесячно"),
            "887,37 € / мес"
        );
        assert_eq!(ru("вклад 100 руб. под 10% на год"), "110,00 ₽");
        assert_eq!(ru("вклад 100 руб. под 10% на 2 года"), "121,00 ₽");
        assert_eq!(ru("сколько процентов 45 от 180"), "25 %");
        assert_eq!(ru("12 месяцев в годы"), "1 год");
        for name in ["кредит", "ипотека", "испотека", "заём", "платеж"]
        {
            let loan = format!("{name} 50 000 евро под 2,5% на 5 лет");
            for suffix in ["ежемесячно", "в месяц"] {
                assert_eq!(ru(&format!("{loan} {suffix}")), "887,37 € / мес");
            }
            assert_eq!(ru(&loan), "53 242,08 €");
            assert_eq!(ru(&format!("{loan} итого")), ru(&loan));
        }
        assert_eq!(ru("Вклад 10 000 евро 5% на 3 года"), "11 576,25 €");
        assert_eq!(
            ru("вклад 10 000 евро под 5% на 3 года с ежемесячной капитализацией"),
            "11 614,72 €"
        );
        assert_eq!(
            ru("проценты на 10 тыс. руб. под 5% на 2 года"),
            "1 000,00 ₽"
        );
        assert_eq!(
            ru("переплата 1000 долларов под 6% на 12 месяцев"),
            "32,80 $"
        );
        assert_eq!(ru("вклад = 100 руб\nвклад + 5%"), "100,00 ₽\n105,00 ₽");
    }

    #[test]
    fn russian_math() {
        for (input, expected) in [
            ("500 юсд - 20% в руб", "32 000,00 ₽"),
            ("доллар в рублях", "80,00 ₽"),
            ("50 долларов США в евро", "40,00 €"),
            ("10 € плюс 100 руб.", "11,00 €"),
            ("20 процентов от 150", "30"),
            ("45 это сколько процентов от 180?", "25 %"),
            ("200 руб со скидкой 15%", "170,00 ₽"),
            ("скидка 20% от 100 евро", "80,00 €"),
            ("100 руб + 20% НДС", "120,00 ₽"),
            ("корень из 81 плюс 3 в степени 2", "18"),
            ("10 умножить на 3 разделить на 2", "15"),
            ("синус(пи / 2)", "1"),
            (
                "цена = 100\nцена минус 10%\nсумма\nсреднее\nответ + 1",
                "100\n90\n190\n95\n96",
            ),
        ] {
            assert_eq!(ru(input), expected, "{input}");
        }
    }

    #[test]
    fn russian_units_and_dates() {
        for (input, expected) in [
            ("сегодня + 1 месяц", "29 фев 2024"),
            ("31 января 2024 + 1 год", "31 янв 2025"),
            ("сколько дней до 29 февраля 2024", "29 дн"),
            ("через 2 недели", "14 фев 2024"),
            ("вчера + 2 дня", "1 фев 2024"),
            ("сейчас + 45 мин", "15:30"),
            ("с 22:00 до 1:30", "3,5 ч"),
            ("2 часа 45 минут в минутах", "165 мин"),
            ("1 ГиБ в МиБ", "1 024 МиБ"),
            ("5 км в метры", "5 000 м"),
            ("10 кг в граммы", "10 000 г"),
            ("1 л в мл", "1 000 мл"),
            ("32 °F в °C", "0 °C"),
        ] {
            assert_eq!(ru(input), expected, "{input}");
        }
    }

    #[test]
    fn errors() {
        for s in [
            "1/0",
            "1 USD to XYZ",
            "Feb 29 2023",
            "4m to kg",
            "1+",
            "sqrt(-1)",
            "1e9999",
            "9999-12-31 + 1 day",
            "99:99",
            "mortgage 4 at 4% for 0 months",
            &"(".repeat(200),
        ] {
            assert!(run(s).starts_with('!'), "{s}")
        }
    }
}
