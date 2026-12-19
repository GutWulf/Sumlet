use super::{calendar, Rates, Result};
use Kind::*;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Kind {
    Scalar,
    Percent,
    Money,
    Length,
    Mass,
    Volume,
    Data,
    Temperature,
    Duration,
    Months,
    Date,
    Time,
}
#[derive(Clone, Copy, Debug)]
pub struct Value<'a> {
    pub n: f64,
    pub kind: Kind,
    pub label: &'a str,
    pub scale: f64,
}
impl<'a> Value<'a> {
    pub fn new(n: f64, kind: Kind) -> Self {
        Self {
            n,
            kind,
            label: "",
            scale: 1.,
        }
    }
    pub fn num(n: f64) -> Self {
        Self::new(n, Scalar)
    }
    pub fn with(self, n: f64) -> Self {
        Self { n, ..self }
    }
    pub fn check(self) -> Result<Self> {
        if self.n.is_finite() {
            Ok(self)
        } else {
            Err("Out of range")
        }
    }
    fn base(self) -> f64 {
        match self.label {
            "°F" => (self.n - 32.) / 1.8,
            "K" => self.n - 273.15,
            _ => self.n * self.scale,
        }
    }
    pub fn to(self, target: Self) -> Result<Self> {
        if self.kind == Scalar {
            return Ok(target.with(self.n));
        }
        if self.kind != target.kind {
            return Err("Incompatible units");
        }
        let b = self.base();
        let n = match target.label {
            "°F" => b * 1.8 + 32.,
            "K" => b + 273.15,
            _ => b / target.scale,
        };
        target.with(n).check()
    }
    pub fn op(self, op: &str, r: Self) -> Result<Self> {
        let (a, b) = (self.n, r.n);
        let sign = if op == "-" { -1. } else { 1. };
        let result = match op {
            "+" | "-"
                if r.kind == Percent
                    && self.kind != Percent
                    && !matches!(self.kind, Date | Time) =>
            {
                self.with(a * (1. + sign * b / 100.))
            }
            "+" | "-" if self.kind == Date && r.kind == Months => {
                self.with(calendar::shift(a, sign * r.base())?)
            }
            "+" | "-" if self.kind == Date && r.kind == Duration => {
                self.with(a + sign * r.base() / 86400.)
            }
            "+" | "-" if self.kind == Time && r.kind == Duration => self.with(a + sign * r.base()),
            "-" if self.kind == Date && r.kind == Date => unit(a - b, Duration, "days", 86400.),
            "-" if self.kind == Time && r.kind == Time => {
                unit((a - b) / 3600., Duration, "h", 3600.)
            }
            "+" | "-" if matches!(self.kind, Date | Time) || matches!(r.kind, Date | Time) => {
                return Err("Use a duration")
            }
            "+" | "-" if self.kind == Scalar && r.kind != Scalar => r.with(a + sign * b),
            "+" | "-" => {
                let sum = a + sign * r.to(self)?.n;
                self.with(if sum.abs() <= a.abs() * f64::EPSILON {
                    0.
                } else {
                    sum
                })
            }
            _ if matches!(self.kind, Date | Time) || matches!(r.kind, Date | Time) => {
                return Err("Invalid date math")
            }
            "*" if self.kind == Percent => r.with(a * b / 100.),
            "*" if r.kind == Percent => self.with(a * b / 100.),
            "*" if self.kind == Scalar => r.with(a * b),
            "*" if r.kind == Scalar => self.with(a * b),
            "/" | "mod" if b == 0. => return Err("Divide by zero"),
            "/" if r.kind == Scalar => self.with(a / b),
            "/" if self.kind == r.kind => Self::num(a / r.to(self)?.n),
            "/" if r.kind == Percent => self.with(a * 100. / b),
            "mod" if r.kind == Scalar => self.with(a % b),
            "^" if self.kind == Scalar && r.kind == Scalar => Self::num(a.powf(b)),
            _ => return Err("Incompatible units"),
        };
        result.check()
    }
    pub fn display(self, ru: bool) -> Result<String> {
        self.check()?;
        Ok(match self.kind {
            Date => calendar::show(self.n, ru)?,
            Time => calendar::clock(self.n),
            Percent => format!("{}\u{a0}%", pretty(self.n, None)),
            Money => {
                let digits = match self.label {
                    "JPY" | "KRW" | "ISK" => 0,
                    _ => 2,
                };
                let n = pretty(self.n, Some(digits));
                let symbol = match self.label {
                    "USD" => "$",
                    "EUR" => "€",
                    "GBP" => "£",
                    "JPY" => "¥",
                    "RUB" => "₽",
                    code => code,
                };
                format!("{n}\u{a0}{symbol}")
            }
            Scalar => pretty(self.n, None),
            _ => format!(
                "{} {}",
                pretty(self.n, None),
                if ru {
                    crate::russian::label(self.label, self.n)
                } else {
                    self.label
                }
            ),
        })
    }
}
fn pretty(x: f64, digits: Option<usize>) -> String {
    let x = if x == 0. { 0. } else { x };
    if x.abs() >= 1e15 || (digits.is_none() && x != 0. && x.abs() < 1e-9) {
        return format!("{x:.7e}").replace('.', ",");
    }
    let raw = if let Some(d) = digits {
        let scale = 10f64.powi(d as i32);
        let amount = ((x + x * f64::EPSILON) * scale).round() / scale;
        format!("{amount:.d$}")
    } else {
        // Keep at most 15 significant digits so binary rounding noise doesn't
        // turn a large amount like 1234567.89 into 1234567.8899999999.
        let places = if x.abs() < 1e5 {
            10
        } else {
            14usize.saturating_sub(x.abs().log10().floor() as usize)
        };
        let mut s = format!("{x:.places$}");
        if places > 0 {
            s.truncate(s.trim_end_matches('0').trim_end_matches('.').len());
        }
        s
    };
    let (a, b) = raw.split_once('.').unwrap_or((&raw, ""));
    let mut result = String::with_capacity(raw.len() + 2 * (a.len() / 3));
    for (i, c) in a.chars().enumerate() {
        if i > 0 && (a.len() - i) % 3 == 0 && &a[..i] != "-" {
            result.push('\u{a0}');
        }
        result.push(c);
    }
    if !b.is_empty() {
        result.push(',');
        result.push_str(b);
    }
    result
}
fn unit<'a>(n: f64, kind: Kind, label: &'a str, scale: f64) -> Value<'a> {
    Value {
        n,
        kind,
        label,
        scale,
    }
}
pub fn lookup<'a>(s: &str, rates: &'a Rates) -> Option<Value<'a>> {
    let (k, l, f) = match s {
        "mm" | "millimeter" | "millimeters" => (Length, "mm", 0.001),
        "cm" | "centimeters" | "centimeter" => (Length, "cm", 0.01),
        "m" | "meters" | "meter" | "metre" | "metres" => (Length, "m", 1.),
        "km" | "kilometers" | "kilometer" | "kilometres" => (Length, "km", 1000.),
        "inch" | "inches" | "in" => (Length, "in", 0.0254),
        "feet" | "foot" | "ft" => (Length, "ft", 0.3048),
        "yd" | "yards" | "yard" => (Length, "yd", 0.9144),
        "mi" | "mile" | "miles" => (Length, "mi", 1609.344),
        "g" | "grams" | "gram" => (Mass, "g", 1.),
        "kg" | "kilos" | "kilogram" | "kilograms" => (Mass, "kg", 1000.),
        "oz" | "ounces" | "ounce" => (Mass, "oz", 28.349523125),
        "lb" | "lbs" | "pound" | "pounds" => (Mass, "lb", 453.59237),
        "l" | "liter" | "liters" | "litres" => (Volume, "L", 1.),
        "ml" => (Volume, "mL", 0.001),
        "gal" | "gallons" | "gallon" => (Volume, "gal", 3.785411784),
        "c" | "celsius" => (Temperature, "°C", 1.),
        "f" | "fahrenheit" => (Temperature, "°F", 1.),
        "kelvin" => (Temperature, "K", 1.),
        "bytes" | "byte" => (Data, "bytes", 1.),
        "kb" => (Data, "KB", 1e3),
        "mb" => (Data, "MB", 1e6),
        "gb" => (Data, "GB", 1e9),
        "tb" => (Data, "TB", 1e12),
        "kib" => (Data, "KiB", 1024.),
        "mib" => (Data, "MiB", 1048576.),
        "gib" => (Data, "GiB", 1073741824.),
        "s" | "sec" | "secs" | "seconds" | "second" => (Duration, "s", 1.),
        "min" | "mins" | "minutes" | "minute" => (Duration, "min", 60.),
        "h" | "hrs" | "hr" | "hours" | "hour" => (Duration, "h", 3600.),
        "d" | "days" | "day" => (Duration, "days", 86400.),
        "w" | "wk" | "week" | "weeks" => (Duration, "weeks", 604800.),
        "month" | "months" | "mo" => (Months, "months", 1.),
        "year" | "years" | "yr" | "yrs" => (Months, "years", 12.),
        _ => {
            let code = match s {
                "$" | "dollars" | "dollar" | "bucks" => "USD",
                "€" | "euros" | "euro" => "EUR",
                "£" | "sterling" => "GBP",
                "¥" | "yen" => "JPY",
                "₹" | "rupees" => "INR",
                "₽" | "rub" | "ruble" | "rubles" | "rouble" | "roubles" | "руб" => "RUB",
                _ if s.len() == 3 => &s.to_ascii_uppercase(),
                _ => return None,
            };
            let (name, rate) = rates.get_key_value(code)?;
            return Some(unit(1., Money, name, 1. / rate));
        }
    };
    Some(unit(1., k, l, f))
}
