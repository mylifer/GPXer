//! XML dosyalarının metni: her kodlamadan UTF-8'e.
//!
//! Eski aygıt ve programlar ISO-8859-1/-9 (Türkçe) ya da UTF-16 yazar.
//! Ayrıştırıcı ve yerinde düzenleme UTF-8 ile çalışır; metin burada çevrilir
//! ve XML bildirimi de buna uydurulur.

use std::borrow::Cow;

/// XML bildirimindeki `encoding` değerinin bayt aralığı.
fn declared(head: &[u8]) -> Option<(usize, usize)> {
    let head = &head[..head.len().min(256)];
    if !head.starts_with(b"<?xml") {
        return None;
    }
    let end = head.windows(2).position(|w| w == b"?>")?;
    let at = head[..end].windows(8).position(|w| w == b"encoding")? + 8;
    let quote = at
        + head[at..end]
            .iter()
            .position(|c| *c == b'"' || *c == b'\'')?;
    let len = head[quote + 1..end]
        .iter()
        .position(|c| *c == head[quote])?;
    Some((quote + 1, quote + 1 + len))
}

/// Dosyanın UTF-8 metni (BOM'suz). Geçerli UTF-8 ise olduğu gibi; değilse
/// bildirilen kodlamadan, bildirilmemişse Windows-1254'ten çevrilir.
pub fn decode(bytes: &[u8]) -> Cow<'_, str> {
    let text = match encoding_rs::Encoding::for_bom(bytes) {
        Some((enc, n)) => enc.decode_without_bom_handling(&bytes[n..]).0,
        None => match std::str::from_utf8(bytes) {
            Ok(s) => Cow::Borrowed(s),
            Err(_) => {
                let enc = match declared(bytes) {
                    Some((a, b)) => encoding_rs::Encoding::for_label(&bytes[a..b]),
                    None => None,
                };
                enc.unwrap_or(encoding_rs::WINDOWS_1254)
                    .decode_without_bom_handling(bytes)
                    .0
            }
        },
    };
    match declared(text.as_bytes()) {
        Some((a, b)) if !text[a..b].eq_ignore_ascii_case("utf-8") => {
            Cow::Owned(format!("{}UTF-8{}", &text[..a], &text[b..]))
        }
        _ => text,
    }
}

/// Dosyayı okuyup [`decode`] ile çevirir.
pub fn read(path: &std::path::Path) -> std::io::Result<String> {
    Ok(decode(&std::fs::read(path)?).into_owned())
}
