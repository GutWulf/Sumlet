// Day 0 is 0001-01-01. Calendar shifts clamp at the end of the destination month.
use super::{Result, NUMBER};
const NAMES: [&str; 12] = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];
pub fn month(s: &str) -> Option<i32> {
    [
        "january",
        "february",
        "march",
        "april",
        "may",
        "june",
        "july",
        "august",
        "september",
        "october",
        "november",
        "december",
    ]
    .iter()
    .position(|m| *m == s || &m[..3] == s)
    .map(|i| i as i32 + 1)
}
fn jan(y: i32) -> i32 {
    let n = y - 1;
    n * 365 + n / 4 - n / 100 + n / 400
}
fn length(y: i32, m: i32) -> i32 {
    match m {
        2 => jan(y + 1) - jan(y) - 337,
        4 | 6 | 9 | 11 => 30,
        _ => 31,
    }
}
pub fn day(y: i32, m: i32, d: i32) -> Result<f64> {
    if !(1..=9999).contains(&y) || !(1..=12).contains(&m) || !(1..=length(y, m)).contains(&d) {
        return Err("Invalid date");
    }
    Ok((jan(y) + (1..m).map(|i| length(y, i)).sum::<i32>() + d - 1) as f64)
}
pub fn iso(s: &str) -> Result<f64> {
    let mut parts = s.split('-').map(|s| s.parse::<i32>().unwrap_or(0));
    let date = day(
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
    )?;
    if parts.next().is_some() {
        return Err("Invalid date");
    }
    Ok(date)
}
pub fn parts(n: f64) -> Result<(i32, i32, i32)> {
    if !(0.0..jan(10000) as f64).contains(&n) {
        return Err("Date out of range");
    }
    let (mut y, mut end) = (1, 10000);
    while y + 1 < end {
        let mid = (y + end) / 2;
        if jan(mid) <= n as i32 {
            y = mid
        } else {
            end = mid
        }
    }
    let mut d = n as i32 - jan(y);
    let mut m = 1;
    while d >= length(y, m) {
        d -= length(y, m);
        m += 1;
    }
    Ok((y, m, d + 1))
}
pub fn shift(n: f64, months: f64) -> Result<f64> {
    if months.fract() != 0.0 || months.abs() > 120000.0 {
        return Err("Use whole months");
    }
    let (y, m, d) = parts(n)?;
    let index = y * 12 + m - 1 + months as i32;
    let (y, m) = (index.div_euclid(12), index.rem_euclid(12) + 1);
    day(y, m, d.min(length(y, m))).map(|v| v + n.fract())
}
pub fn show(n: f64, ru: bool) -> Result<String> {
    let n = (n * 86400.).round() / 86400.;
    let (y, m, d) = parts(n)?;
    let mut s = if ru {
        let months = [
            "янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек",
        ];
        format!("{} {} {}", d, months[(m - 1) as usize], y)
    } else {
        format!("{} {}, {}", NAMES[(m - 1) as usize], d, y)
    };
    if n.fract() != 0. {
        s.push_str(&format!(" {}", clock(n.fract() * 86400.)));
    }
    Ok(s)
}
pub fn clock(t: f64) -> String {
    let t = t.round().rem_euclid(86400.) as i32;
    let mut s = format!("{:02}:{:02}", t / 3600, t / 60 % 60);
    if t % 60 != 0 {
        s.push_str(&format!(":{:02}", t % 60));
    }
    s
}
pub fn time(s: &str, suffix: &str) -> Result<f64> {
    let mut p = s.split(':');
    let mut h = p.next().unwrap_or("").parse::<u32>().map_err(|_| NUMBER)?;
    let m = p.next().unwrap_or("0").parse::<u32>().map_err(|_| NUMBER)?;
    let sec = p.next().unwrap_or("0").parse::<u32>().map_err(|_| NUMBER)?;
    if h >= 24 || m >= 60 || sec >= 60 || p.next().is_some() {
        return Err("Invalid time");
    }
    if !suffix.is_empty() {
        if !(1..=12).contains(&h) {
            return Err("Invalid time");
        }
        h = h % 12 + if suffix == "pm" { 12 } else { 0 };
    }
    Ok((h * 3600 + m * 60 + sec) as f64)
}
