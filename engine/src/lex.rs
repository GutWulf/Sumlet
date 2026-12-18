use super::Result;

pub fn tokens(line: &str) -> Result<Vec<String>> {
    // Most input has no special spelling. Avoid allocating a fresh copy for
    // every possible substitution when a line doesn't contain that spelling.
    let mut s = line.to_lowercase();
    if !s.is_ascii() {
        for (from, to) in [
            ('\u{00a0}', " "),
            ('\u{202f}', " "),
            ('\u{2009}', " "),
            ('−', "-"),
            ('–', "-"),
            ('—', "-"),
            ('×', "*"),
            ('·', "*"),
            ('÷', "/"),
            ('²', "^2"),
            ('π', " pi "),
        ] {
            if s.contains(from) {
                s = s.replace(from, to);
            }
        }
    }
    if s.contains("**") {
        s = s.replace("**", "^");
    }
    if s.as_bytes()
        .windows(3)
        .any(|w| w.iter().all(u8::is_ascii_alphabetic))
    {
        for (from, to) in [
            ("multiplied by", "*"),
            ("divided by", "/"),
            ("percent of", "% of"),
            ("per cent", "%"),
            ("percent", "%"),
            ("how much is ", ""),
            ("what is ", ""),
            ("what's ", ""),
            ("convert ", ""),
            ("british pounds", "gbp"),
            ("us dollars", "usd"),
            ("off of ", "off "),
            ("with a ", "with "),
            ("discount", "off"),
            ("per year ", ""),
            ("how many days ", "days "),
            ("to the power of", "^"),
        ] {
            if s.contains(from) {
                s = s.replace(from, to);
            }
        }
    }
    let mut rest = s.trim().trim_end_matches('?');
    let mut out = Vec::new();
    while !rest.is_empty() {
        if out.len() >= 512 {
            return Err("Line too long");
        }
        let c = rest.chars().next().unwrap();
        let mut end = c.len_utf8();
        let mut number = false;
        let mut spaced = false;
        if c.is_alphabetic() || c == '_' {
            end = rest
                .find(|ch: char| !ch.is_alphabetic() && ch != '_')
                .unwrap_or(rest.len());
        } else if c.is_ascii_digit() || c == '.' {
            let b = rest.as_bytes();
            if b.len() >= 10
                && b[4] == b'-'
                && b[7] == b'-'
                && b[..10]
                    .iter()
                    .enumerate()
                    .all(|(i, ch)| i == 4 || i == 7 || ch.is_ascii_digit())
            {
                end = 10;
            } else {
                // Consume only whole three-digit groups before the decimal point.
                // Keep a following percentage separate, even when it is 100%.
                if c.is_ascii_digit() {
                    while b.get(end).is_some_and(u8::is_ascii_digit) {
                        end += 1;
                    }
                    if end <= 3 {
                        while b.get(end) == Some(&b' ') {
                            let Some(group) = b.get(end + 1..end + 4) else {
                                break;
                            };
                            if !group.iter().all(u8::is_ascii_digit)
                                || b.get(end + 4)
                                    .is_some_and(|c| c.is_ascii_digit() || matches!(c, b'%' | b':'))
                            {
                                break;
                            }
                            spaced = true;
                            end += 4;
                        }
                    }
                }
                let mut clock = false;
                while end < b.len() {
                    match b[end] {
                        b'0'..=b'9' | b'.' => {}
                        b':' | b',' if b.get(end + 1).is_some_and(u8::is_ascii_digit) => {
                            clock |= b[end] == b':';
                        }
                        _ => break,
                    }
                    end += 1;
                }
                if !clock && b.get(end) == Some(&b'e') {
                    let start = end + 1 + usize::from(matches!(b.get(end + 1), Some(b'+' | b'-')));
                    if b.get(start).is_some_and(u8::is_ascii_digit) {
                        end = start + 1;
                        while b.get(end).is_some_and(u8::is_ascii_digit) {
                            end += 1;
                        }
                    }
                }
                number = !clock;
            }
        }
        let word = &rest[..end];
        rest = rest[end..].trim_start();
        if word == "," {
            continue;
        }
        let mut word = if spaced {
            word.replace(' ', "")
        } else {
            word.to_owned()
        };
        if number && word.contains(',') {
            // A lone comma before three digits is a thousands separator.
            // If both separators occur, the last one marks the decimal part.
            let comma = word.rfind(',').unwrap();
            let dot = word.rfind('.');
            let grouped = !spaced
                && dot.is_none()
                && !word.starts_with("0,")
                && word.split(',').skip(1).all(|p| p.len() == 3);
            word = if grouped || dot.is_some_and(|i| i > comma) {
                let whole = word.split('.').next().unwrap();
                if whole.split(',').skip(1).any(|s| s.len() != 3) {
                    return Err("Check separators");
                }
                word.replace(',', "")
            } else {
                if word[..comma].split('.').skip(1).any(|s| s.len() != 3) {
                    return Err("Check separators");
                }
                word.replace('.', "").replace(',', ".")
            };
        }
        out.push(word);
    }
    Ok(out)
}
