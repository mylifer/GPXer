//! Otomatik etiket kuralları: `tag_rules.json` dosyasında tutulur ve
//! eşitlenir. Kuralların kayıtlara uygulanması arayüzdedir.

use crate::run_blocking;
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use tauri::{AppHandle, Manager};

#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq)]
#[serde(rename_all = "camelCase", default)]
pub struct TagRule {
    pub id: String,
    pub tag: String,
    /// Başlangıç / bitiş adlandırılmış yerin kimliği (boş: koşul yok).
    pub from: String,
    pub to: String,
    /// Haftanın günleri (1 Pazartesi … 7 Pazar); boş: her gün.
    pub days: Vec<u8>,
    pub min_km: f64,
    pub max_km: f64,
    pub activity: String,
    pub text: String,
    /// Listedeki sırası (oluşturulma zamanı, ms).
    pub created: i64,
    /// Son düzenleme (ms): iki cihazda da değişen kuralda yenisi geçerlidir.
    pub updated: i64,
}

impl TagRule {
    /// Kimliği ve zamanları dışında aynı mı.
    fn same_rule(&self, o: &TagRule) -> bool {
        let bare = |r: &TagRule| TagRule {
            id: String::new(),
            created: 0,
            updated: 0,
            ..r.clone()
        };
        bare(self) == bare(o)
    }
}

/// İki cihazda ayrı ayrı yazılmış aynı kuralın tek kopyası kalır: kimliği
/// küçük olan, böylece her cihaz aynısını seçer.
pub(crate) fn drop_duplicates(rules: &mut std::collections::BTreeMap<String, TagRule>) {
    let mut kept: Vec<TagRule> = Vec::new();
    // Eşleme kimliğe göre sıralı gezilir.
    rules.retain(|_, r| {
        if !r.tag.trim().is_empty() && kept.iter().any(|k| k.same_rule(r)) {
            return false;
        }
        kept.push(r.clone());
        true
    });
}

pub struct TagRuleStore {
    path: PathBuf,
    list: Mutex<Vec<TagRule>>,
    locked: Option<String>,
    /// Bu açılışta dosyadan okunamadı ya da dosya yoktu.
    pub(crate) fresh: bool,
}

impl TagRuleStore {
    pub fn open(root: &Path) -> Self {
        let path = root.join("tag_rules.json");
        let loaded = crate::store::load_json(&path, "Etiket kuralları dosyası");
        TagRuleStore {
            path,
            list: Mutex::new(loaded.value),
            locked: loaded.locked,
            fresh: loaded.fresh,
        }
    }

    /// Dosya okunamadığı için değişiklik kaydedilemiyorsa nedeni.
    pub(crate) fn problem(&self) -> Option<&str> {
        self.locked.as_deref()
    }

    pub fn all(&self) -> Vec<TagRule> {
        self.list.lock().unwrap().clone()
    }

    /// Listeyi kilit altında değiştirip yazar (eşitleme ile düzenleme
    /// birbirinin sonucunu ezmesin); yazılamazsa eski hali kalır.
    pub(crate) fn edit(&self, f: impl FnOnce(&mut Vec<TagRule>)) -> std::io::Result<Vec<TagRule>> {
        if let Some(why) = &self.locked {
            return Err(std::io::Error::other(why.clone()));
        }
        let mut list = self.list.lock().unwrap();
        let mut next = list.clone();
        f(&mut next);
        next.sort_by(|a, b| (a.created, &a.id).cmp(&(b.created, &b.id)));
        let bytes = serde_json::to_vec_pretty(&next).map_err(std::io::Error::other)?;
        crate::store::write_atomic(&self.path, &bytes)?;
        list.clone_from(&next);
        Ok(next)
    }

    /// Kuralları ekler ya da değiştirir (`upsert`) ve siler (`remove`).
    /// Bütün liste değil yalnızca değişiklik gelir: arayüzün henüz görmediği,
    /// eşitlemeyle yeni gelmiş kurallar silinmez.
    fn update(
        &self,
        upsert: Vec<TagRule>,
        remove: &[String],
        now: i64,
    ) -> std::io::Result<Vec<TagRule>> {
        self.edit(|list| {
            list.retain(|r| !remove.contains(&r.id));
            for mut r in upsert {
                match list.iter_mut().find(|x| x.id == r.id) {
                    Some(old) => {
                        r.updated = now.max(old.updated + 1);
                        *old = r;
                    }
                    None => {
                        r.updated = now;
                        list.push(r);
                    }
                }
            }
        })
    }
}

#[tauri::command]
pub(crate) fn get_tag_rules(store: tauri::State<'_, TagRuleStore>) -> Vec<TagRule> {
    store.all()
}

#[tauri::command]
pub(crate) async fn update_tag_rules(
    app: AppHandle,
    upsert: Vec<TagRule>,
    remove: Vec<String>,
) -> Result<Vec<TagRule>, String> {
    run_blocking(move || {
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_millis() as i64);
        app.state::<TagRuleStore>()
            .update(upsert, &remove, now)
            .map_err(|e| format!("Etiket kuralları kaydedilemedi: {e}"))
    })
    .await?
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn updates_only_what_changed_and_persists() {
        let root = std::env::temp_dir().join(format!("gpxer-rules-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        let rule = |id: &str, tag: &str, created: i64| TagRule {
            id: id.into(),
            tag: tag.into(),
            days: vec![1, 5],
            min_km: 0.5,
            created,
            ..Default::default()
        };
        let s = TagRuleStore::open(&root);
        assert!(s.fresh);
        s.update(vec![rule("b", "iş", 1), rule("a", "tatil", 2)], &[], 100)
            .unwrap();
        // Arayüz "a"yı bilmeden "b"yi değiştirir: "a" durur, sıra korunur.
        let l = s.update(vec![rule("b", "işe gidiş", 1)], &[], 50).unwrap();
        let seen: Vec<_> = l.iter().map(|r| (r.tag.as_str(), r.updated)).collect();
        assert_eq!(seen, [("işe gidiş", 101), ("tatil", 100)]);
        s.update(vec![], &["a".into()], 200).unwrap();
        let again = TagRuleStore::open(&root);
        assert!(!again.fresh);
        assert_eq!(again.all(), s.all());
        assert_eq!(again.all().len(), 1);
        let _ = std::fs::remove_dir_all(&root);
    }
}
