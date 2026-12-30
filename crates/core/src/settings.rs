//! Settings that travel with the vault, in `settings.json`.
use serde::Serialize;
use serde_json::Value;

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Settings {
    /// 'system' | 'light' | 'dark'.
    pub theme_mode: String,
    pub theme_style: String,
    pub accent_index: i64,
    /// 'ring' | 'fill' | 'tint'.
    pub glyph_style: String,
    /// Editor font scale, 1.0 = 100 %.
    pub editor_scale: f64,
    pub live_preview: bool,
    pub readable_width: bool,
    pub line_numbers: bool,
    /// A note opens for reading rather than writing.
    pub open_for_reading: bool,
    /// 'columns' | 'classic' | 'horizontal'.
    pub layout: String,
    /// 'system' | 'en' | 'ru' | 'uk'.
    pub language: String,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            theme_mode: "system".into(),
            theme_style: "liteblue".into(),
            accent_index: 0,
            glyph_style: "ring".into(),
            editor_scale: 1.0,
            live_preview: true,
            readable_width: true,
            line_numbers: true,
            open_for_reading: true,
            layout: "columns".into(),
            language: "system".into(),
        }
    }
}

impl Settings {
    /// As in 2.x, one value of the wrong type makes the whole file defaults.
    pub fn from_json(json: &Value) -> Self {
        Self::read(json).unwrap_or_default()
    }

    fn read(json: &Value) -> Option<Self> {
        /// The value of `key`, the default when it is not there, `None` when
        /// it is something else.
        fn get<T>(json: &Value, key: &str, default: T, read: impl Fn(&Value) -> Option<T>) -> Option<T> {
            match json.get(key) {
                None | Some(Value::Null) => Some(default),
                Some(value) => read(value),
            }
        }
        let d = Self::default();
        let text = |v: &Value| v.as_str().map(str::to_string);
        let one_of = |key: &str, allowed: &[&str], default: String| {
            let value = json.get(key).and_then(Value::as_str);
            value.filter(|v| allowed.contains(v)).map_or(default, str::to_string)
        };
        let mode = get(json, "themeMode", d.theme_mode, text)?;
        let style = get(json, "themeStyle", d.theme_style, text)?;
        // Early builds kept a single preset name in themeMode.
        let (theme_mode, theme_style) = match mode.as_str() {
            "petrol" | "neon" => ("dark".into(), "petrol".into()),
            "paper" => ("light".into(), "petrol".into()),
            "amber" => ("light".into(), "honey".into()),
            "mist" => ("light".into(), "sky".into()),
            _ => (mode, style),
        };
        Some(Self {
            theme_mode,
            theme_style,
            accent_index: get(json, "accentIndex", d.accent_index, Value::as_i64)?,
            glyph_style: get(json, "glyphStyle", d.glyph_style, text)?,
            editor_scale: get(json, "editorScale", d.editor_scale, Value::as_f64)?,
            live_preview: get(json, "livePreview", d.live_preview, Value::as_bool)?,
            readable_width: get(json, "readableWidth", d.readable_width, Value::as_bool)?,
            line_numbers: get(json, "lineNumbers", d.line_numbers, Value::as_bool)?,
            open_for_reading: get(json, "openForReading", d.open_for_reading, Value::as_bool)?,
            layout: one_of("layout", &["classic", "horizontal"], d.layout),
            language: one_of("language", &["en", "ru", "uk"], d.language),
        })
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    #[test]
    fn old_preset_names_are_understood() {
        let s = Settings::from_json(&json!({"themeMode": "amber", "accentIndex": 2}));
        assert_eq!((s.theme_mode.as_str(), s.theme_style.as_str(), s.accent_index), ("light", "honey", 2));
    }

    #[test]
    fn written_settings_read_back_the_same() {
        let s = Settings {
            theme_style: "sage".into(),
            editor_scale: 1.2,
            language: "uk".into(),
            line_numbers: false,
            ..Settings::default()
        };
        assert_eq!(Settings::from_json(&serde_json::to_value(&s).unwrap()), s);
    }

    #[test]
    fn a_value_of_the_wrong_type_gives_defaults() {
        assert_eq!(Settings::from_json(&json!({"accentIndex": "x", "themeStyle": "sage"})), Settings::default());
        assert_eq!(Settings::from_json(&json!([1])), Settings::default());
    }
}
