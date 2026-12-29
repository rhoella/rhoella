//! The rhoella Rust core, bound for Ruby with magnus on rb-sys
//! (rhoella#31/#32). One engine implementation; byte-identity by
//! construction. Built with `cargo build --release` in this directory
//! (dev path); gem packaging via rake-compiler is the release slice.

use std::collections::HashMap;

use magnus::{function, prelude::*, Error, RModule, RString, Ruby};
use serde_json::{Map, Value};

extern "C" {
    fn rb_ext_ractor_safe(flag: bool);
}

fn core_error(ruby: &Ruby, error: rhoella::FluentError) -> Error {
    Error::new(
        ruby.exception_runtime_error(),
        format!("{}: {}", error.kind(), error),
    )
}

fn json_error(ruby: &Ruby, error: serde_json::Error) -> Error {
    Error::new(
        ruby.exception_runtime_error(),
        format!("ParseError: {error}"),
    )
}

fn object(pairs: Vec<(String, String)>) -> String {
    let mut map = Map::new();
    for (key, value) in pairs {
        map.insert(key, Value::String(value));
    }
    Value::Object(map).to_string()
}

// --- build provenance (rhoella/rhoella#395) -------------------------------

mod build_info {
    include!(concat!(env!("OUT_DIR"), "/build_info.rs"));
}

/// The toolchain and crate versions the extension was compiled with.
fn build_info_inner() -> String {
    let mut map = Map::new();
    map.insert("rustc".into(), Value::String(build_info::RUSTC.to_string()));
    map.insert(
        "rustc_commit".into(),
        Value::String(build_info::RUSTC_COMMIT.to_string()),
    );
    map.insert(
        "rustc_date".into(),
        Value::String(build_info::RUSTC_DATE.to_string()),
    );
    map.insert("target".into(), Value::String(build_info::TARGET.to_string()));
    map.insert(
        "profile".into(),
        Value::String(build_info::PROFILE.to_string()),
    );
    map.insert("core".into(), Value::String(build_info::CORE.to_string()));
    map.insert("magnus".into(), Value::String(build_info::MAGNUS.to_string()));
    map.insert(
        "magnus_vendored".into(),
        Value::Bool(build_info::MAGNUS_VENDORED),
    );
    Value::Object(map).to_string()
}

// --- CLDR -----------------------------------------------------------------

fn release_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::release().map_err(|e| core_error(&ruby, e))
}

fn locales_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::locales()
        .map(|locales| Value::Array(locales.into_iter().map(Value::String).collect()).to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn verify_inner() -> Result<bool, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::verify().map_err(|e| core_error(&ruby, e))
}

fn plural_rules_inner(locale: String, plural_type: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    match rhoella::cldr_data::plural_rules(&locale, &plural_type) {
        Ok(Some(pairs)) => Ok(Some(object(pairs))),
        Ok(None) => Ok(None),
        Err(e) => Err(core_error(&ruby, e)),
    }
}

fn plural_category_inner(
    number: String,
    locale: String,
    plural_type: String,
) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::plural_category(&number, &locale, &plural_type).map_err(|e| core_error(&ruby, e))
}

fn plural_range_inner(start: String, stop: String, locale: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::plural_range(&start, &stop, &locale).map_err(|e| core_error(&ruby, e))
}

fn week_data_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::week_data(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn measurement_data_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::measurement_data(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn locale_layout_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::locale_layout(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn context_transforms_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::context_transforms(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn context_transform_inner(
    locale: String,
    usage: String,
    context: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::context_transform(&locale, &usage, &context).map_err(|e| core_error(&ruby, e))
}

fn character_labels_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::character_labels(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn character_label_inner(locale: String, key: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::character_label(&locale, &key).map_err(|e| core_error(&ruby, e))
}

fn character_label_pattern_inner(locale: String, key: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::character_label_pattern(&locale, &key).map_err(|e| core_error(&ruby, e))
}

fn typographic_names_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::typographic_names(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn typographic_name_inner(locale: String, code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::typographic_name(&locale, &code).map_err(|e| core_error(&ruby, e))
}

fn exemplar_characters_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::exemplar_characters(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn compact_decimal_formats_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::compact_decimal_formats(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn compact_decimal_pattern_inner(
    locale: String,
    magnitude: String,
    count: String,
    style: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::compact_decimal_pattern(&locale, &magnitude, &count, &style)
        .map_err(|e| core_error(&ruby, e))
}

fn currency_spacing_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::currency_spacing(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn number_symbols_for_inner(locale: String, numbering_system: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::number_symbols_for(&locale, &numbering_system)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn rg_scope_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::rg_scope()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn currency_fraction_inner(code: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::currency_fraction(&code)
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn calendar_preference_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::calendar_preference(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn time_data_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::time_data(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn day_period_rules_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::day_period_rules(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn day_period_inner(time: String, locale: String, rule_type: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::day_period(&time, &locale, &rule_type)
        .map_err(|e| core_error(&ruby, e))
}

fn unit_preferences_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::unit_preferences(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn unit_preference_inner(
    category: String,
    locale: String,
    usage: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::unit_preference(&category, &locale, &usage)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn parent_locale_inner(locale: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::parent_locale(&locale).map_err(|e| core_error(&ruby, e))
}

fn collation_parent_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::collation_parent(&locale).map_err(|e| core_error(&ruby, e))
}

fn maximize_locale_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::maximize_locale(&locale).map_err(|e| core_error(&ruby, e))
}

fn minimize_locale_inner(locale: String, favor: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::minimize_locale(&locale, &favor).map_err(|e| core_error(&ruby, e))
}

fn canonical_locale_inner(locale: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::canonical_locale(&locale).map_err(|e| core_error(&ruby, e))
}

fn numbering_system_inner(code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::numbering_system(&code)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn numbering_systems_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::numbering_systems()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn default_numbering_system_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::default_numbering_system(&locale).map_err(|e| core_error(&ruby, e))
}

fn other_numbering_systems_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::other_numbering_systems(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn territory_containment_inner(code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::territory_containment(&code)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn territory_contains_inner(code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::territory_contains(&code)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn territory_containers_inner(code: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::territory_containers(&code)
        .map(|value| serde_json::to_string(&value).expect("territory containers serialize"))
        .map_err(|e| core_error(&ruby, e))
}

fn windows_zone_inner(windows_id: String, territory: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::windows_zone(&windows_id, &territory)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn windows_zones_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::windows_zones()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn windows_zone_name_inner(iana_id: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::windows_zone_name(&iana_id).map_err(|e| core_error(&ruby, e))
}

fn subdivision_contains_inner(code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::subdivision_contains(&code)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn subdivision_container_inner(code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::subdivision_container(&code).map_err(|e| core_error(&ruby, e))
}

fn subdivision_containment_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::subdivision_containment()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn character_fallback_inner(code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::character_fallback(&code)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn character_fallbacks_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::character_fallbacks()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn language_matching_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::language_matching()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn language_match_distance_inner(desired: String, supported: String) -> Result<i64, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::language_match_distance(&desired, &supported)
        .map_err(|e| core_error(&ruby, e))
}

fn grammatical_data_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::grammatical_data()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn grammatical_features_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::grammatical_features(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn grammatical_derivations_inner(locale: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::grammatical_derivations(&locale)
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn person_list_gender_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::person_list_gender(&locale).map_err(|e| core_error(&ruby, e))
}

fn emoji_annotation_inner(emoji: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::emoji_annotation(&emoji, &locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn emoji_annotations_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::emoji_annotations(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn bcp47_keywords_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::bcp47_keywords()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn bcp47_keyword_inner(key: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::bcp47_keyword(&key)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn subdivision_alias_inner(code: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::subdivision_alias(&code)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn zone_alias_inner(zone_id: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::zone_alias(&zone_id)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn person_names_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::person_names(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn person_name_order_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::person_name_order(&locale).map_err(|e| core_error(&ruby, e))
}

fn person_name_pattern_inner(
    locale: String,
    order: Option<String>,
    length: Option<String>,
    usage: Option<String>,
    formality: Option<String>,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::person_name_pattern(
        &locale,
        order.as_deref(),
        length.as_deref(),
        usage.as_deref(),
        formality.as_deref(),
    )
    .map_err(|e| core_error(&ruby, e))
}

fn locale_keywords_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::locale_keywords(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn segmentations_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::segmentations(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn sentence_suppressions_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::sentence_suppressions(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn unit_gender_inner(unit: String, locale: String, form: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::unit_gender(&unit, &locale, &form).map_err(|e| core_error(&ruby, e))
}

fn unit_grammatical_pattern_inner(
    unit: String,
    count: String,
    locale: String,
    form: String,
    grammatical_case: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::unit_grammatical_pattern(&unit, &count, &locale, &form, &grammatical_case)
        .map_err(|e| core_error(&ruby, e))
}

fn emoji_derived_annotation_inner(emoji: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::emoji_derived_annotation(&emoji, &locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn emoji_derived_annotations_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::emoji_derived_annotations(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn calendar_symbols_inner(locale: String, calendar: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::calendar_symbols_in(&locale, &calendar)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn list_patterns_inner() -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::list_patterns()
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn list_inner(items: String, locale: String, conj: String, style: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    let items: Vec<String> = serde_json::from_str(&items).map_err(|e| json_error(&ruby, e))?;
    let refs: Vec<&str> = items.iter().map(String::as_str).collect();
    rhoella::cldr_data::list(&refs, &locale, &conj, &style).map_err(|e| core_error(&ruby, e))
}

fn number_symbols_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::number_symbols(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn number_format_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::number_format(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn number_patterns_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::number_patterns(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn rbnf_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::rbnf(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn code_pattern_inner(kind: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::code_pattern(&kind, &locale).map_err(|e| core_error(&ruby, e))
}

fn locale_display_pattern_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::locale_display_pattern(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn subdivision_names_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::subdivision_names(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn subdivision_name_inner(code: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::subdivision_name(&code, &locale).map_err(|e| core_error(&ruby, e))
}

fn unit_sequence_inner(items: String, locale: String, form: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    let items: Vec<String> = serde_json::from_str(&items).map_err(|e| json_error(&ruby, e))?;
    let refs: Vec<&str> = items.iter().map(String::as_str).collect();
    rhoella::cldr_data::unit_sequence(&refs, &locale, &form).map_err(|e| core_error(&ruby, e))
}

fn duration_pattern_inner(kind: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::duration_pattern(&kind, &locale).map_err(|e| core_error(&ruby, e))
}

fn coordinate_unit_name_inner(locale: String, form: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::coordinate_unit_name(&locale, &form).map_err(|e| core_error(&ruby, e))
}

fn coordinate_unit_pattern_inner(
    direction: String,
    locale: String,
    form: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::coordinate_unit_pattern(&direction, &locale, &form)
        .map_err(|e| core_error(&ruby, e))
}

fn display_name_inner(code: String, locale: String, kind: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::display_name(&code, &locale, &kind).map_err(|e| core_error(&ruby, e))
}

fn unit_name_inner(unit: String, locale: String, form: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::unit_name(&unit, &locale, &form).map_err(|e| core_error(&ruby, e))
}

fn unit_pattern_inner(unit: String, count: String, locale: String, form: String)
    -> Result<Option<String>, Error>
{
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::unit_pattern(&unit, &count, &locale, &form).map_err(|e| core_error(&ruby, e))
}

fn unit_compound_pattern_inner(
    compound: String,
    count: Option<String>,
    locale: String,
    form: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::unit_compound_pattern(&compound, count.as_deref(), &locale, &form)
        .map_err(|e| core_error(&ruby, e))
}

fn date_pattern_inner(locale: String, kind: String, format: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::date_pattern(&locale, &kind, &format).map_err(|e| core_error(&ruby, e))
}

fn date_interval_patterns_inner(locale: String, skeleton: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::date_interval_patterns(&locale, &skeleton)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn date_interval_pattern_inner(
    locale: String,
    skeleton: String,
    greatest_difference: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::date_interval_pattern(&locale, &skeleton, &greatest_difference)
        .map_err(|e| core_error(&ruby, e))
}

fn interval_format_fallback_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::interval_format_fallback(&locale).map_err(|e| core_error(&ruby, e))
}

fn delimiters_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::delimiters(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn date_skeleton_inner(locale: String, skeleton: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::date_skeleton(&locale, &skeleton).map_err(|e| core_error(&ruby, e))
}

fn date_field_name_inner(field: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::date_field_name(&field, &locale).map_err(|e| core_error(&ruby, e))
}

fn relative_date_inner(field: String, offset: i32, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::relative_date(&field, offset, &locale).map_err(|e| core_error(&ruby, e))
}

fn relative_time_pattern_inner(
    field: String,
    count: String,
    locale: String,
    direction: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::relative_time_pattern(&field, &count, &locale, &direction)
        .map_err(|e| core_error(&ruby, e))
}

fn time_zone_name_inner(
    zone: String,
    locale: String,
    width: String,
    kind: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::time_zone_name(&zone, &locale, &width, &kind)
        .map_err(|e| core_error(&ruby, e))
}

fn time_zone_exemplar_city_inner(zone: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::time_zone_exemplar_city(&zone, &locale).map_err(|e| core_error(&ruby, e))
}

fn metazone_name_inner(
    metazone: String,
    locale: String,
    width: String,
    kind: String,
) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::metazone_name(&metazone, &locale, &width, &kind)
        .map_err(|e| core_error(&ruby, e))
}

fn time_zone_formats_inner(locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::time_zone_formats(&locale)
        .map(|value| value.map(|v| v.to_string()))
        .map_err(|e| core_error(&ruby, e))
}

fn time_zone_metazone_inner(zone: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::time_zone_metazone(&zone).map_err(|e| core_error(&ruby, e))
}

fn currency_name_inner(code: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::currency_name(&code, &locale).map_err(|e| core_error(&ruby, e))
}

fn currency_symbol_inner(code: String, locale: String, form: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::currency_symbol(&code, &locale, &form).map_err(|e| core_error(&ruby, e))
}

fn currency_pattern_inner(code: String, count: String, locale: String) -> Result<Option<String>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::currency_pattern(&code, &count, &locale).map_err(|e| core_error(&ruby, e))
}

fn spellout_decimal_inner(number: String, locale: String, ruleset: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::spellout_decimal(&number, &locale, &ruleset).map_err(|e| core_error(&ruby, e))
}

fn ordinal_decimal_inner(number: String, locale: String, ruleset: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::ordinal_decimal(&number, &locale, &ruleset).map_err(|e| core_error(&ruby, e))
}

fn spellout_inner(number: i64, locale: String, ruleset: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::spellout(number as i128, &locale, &ruleset).map_err(|e| core_error(&ruby, e))
}

fn ordinal_inner(number: i64, locale: String, ruleset: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::ordinal(number as i128, &locale, &ruleset).map_err(|e| core_error(&ruby, e))
}

fn rbnf_rulesets_inner(locale: String) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::rbnf_rulesets(&locale)
        .map(|value| value.to_string())
        .map_err(|e| core_error(&ruby, e))
}

fn set_data_dir_inner(path: Option<String>) {
    rhoella::cldr_data::set_data_dir(path.map(std::path::PathBuf::from));
}

fn load_data_dir_inner(path: String) -> Result<bool, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    rhoella::cldr_data::load_cldr_data(&path)
        .map(|_| true)
        .map_err(|e| core_error(&ruby, e))
}

// --- Collation ------------------------------------------------------------

fn collation_options_from(options: Option<String>) -> Result<rhoella::CollationOptions, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    match options {
        None => Ok(rhoella::CollationOptions::default()),
        Some(json) => rhoella::CollationOptions::from_json_str(&json)
            .map_err(|message| Error::new(ruby.exception_arg_error(), message)),
    }
}

fn collation_sort_key_inner(
    input: String,
    locale: Option<String>,
    options: Option<String>,
) -> Result<RString, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    let opts = collation_options_from(options)?;
    rhoella::cldr_data::collation_sort_key_with(&input, locale.as_deref(), &opts)
        .map(|bytes| ruby.str_from_slice(&bytes))
        .map_err(|e| core_error(&ruby, e))
}

fn collation_compare_inner(
    a: String,
    b: String,
    locale: Option<String>,
    options: Option<String>,
) -> Result<i8, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    let opts = collation_options_from(options)?;
    use std::cmp::Ordering;
    rhoella::cldr_data::collation_compare_with(&a, &b, locale.as_deref(), &opts)
        .map(|order| match order {
            Ordering::Less => -1,
            Ordering::Equal => 0,
            Ordering::Greater => 1,
        })
        .map_err(|e| core_error(&ruby, e))
}

fn collation_search_inner(
    haystack: String,
    needle: String,
    locale: Option<String>,
    options: Option<String>,
) -> Result<Option<Vec<i64>>, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    let opts = collation_options_from(options)?;
    rhoella::cldr_data::collation_search(&haystack, &needle, locale.as_deref(), &opts)
        .map(|found| found.map(|(start, end)| vec![start as i64, end as i64]))
        .map_err(|e| core_error(&ruby, e))
}

// --- Fluent ---------------------------------------------------------------

/// Formats a raw pattern against a variable bag and an id → pattern
/// message map, through the Rust core's raw-pattern entry point.
fn format_with_options_inner(
    pattern: String,
    vars_json: String,
    messages_json: String,
    locale: String,
    use_isolating: bool,
) -> Result<String, Error> {
    let ruby = Ruby::get().expect("ruby initialized");
    let vars: HashMap<String, String> =
        serde_json::from_str(&vars_json).map_err(|e| json_error(&ruby, e))?;
    let raw: HashMap<String, String> =
        serde_json::from_str(&messages_json).map_err(|e| json_error(&ruby, e))?;

    let mut resource = String::new();
    for (id, value) in &raw {
        resource.push_str(id);
        resource.push_str(" = ");
        let indented = value
            .lines()
            .enumerate()
            .map(|(index, line)| {
                if index == 0 {
                    line.to_string()
                } else {
                    format!("    {line}")
                }
            })
            .collect::<Vec<_>>()
            .join("\n");
        resource.push_str(&indented);
        resource.push('\n');
    }

    let parsed = rhoella::parse(&resource).map_err(|e| core_error(&ruby, e))?;
    let messages: HashMap<String, rhoella::Message> = parsed
        .into_iter()
        .map(|message| (message.id.clone(), message))
        .collect();

    rhoella::format_with_options(&pattern, &vars, &messages, &locale, use_isolating)
        .map_err(|e| core_error(&ruby, e))
}

fn format_inner(pattern: String, vars_json: String, messages_json: String) -> Result<String, Error> {
    format_with_options_inner(pattern, vars_json, messages_json, "en-US".to_string(), false)
}

fn format_with_locale_inner(
    pattern: String,
    vars_json: String,
    messages_json: String,
    locale: String,
) -> Result<String, Error> {
    format_with_options_inner(pattern, vars_json, messages_json, locale, false)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // Ruby rejects calls into an extension from a non-main Ractor unless the
    // extension declares itself Ractor-safe. The core's data dir is seeded
    // once in the main Ractor and only read afterwards; the call paths take
    // no shared mutable Ruby state.
    unsafe { rb_ext_ractor_safe(true) };
    let module = ruby.define_module("RhoellaNative")?;
    module.define_module_function("build_info", function!(build_info_inner, 0))?;

    let cldr: RModule = module.define_module("Cldr")?;
    cldr.define_module_function("release", function!(release_inner, 0))?;
    cldr.define_module_function("locales", function!(locales_inner, 0))?;
    cldr.define_module_function("verify", function!(verify_inner, 0))?;
    cldr.define_module_function("plural_rules", function!(plural_rules_inner, 2))?;
    cldr.define_module_function("plural_category", function!(plural_category_inner, 3))?;
    cldr.define_module_function("plural_range", function!(plural_range_inner, 3))?;
    cldr.define_module_function("week_data", function!(week_data_inner, 1))?;
    cldr.define_module_function("measurement_data", function!(measurement_data_inner, 1))?;
    cldr.define_module_function("locale_layout", function!(locale_layout_inner, 1))?;
    cldr.define_module_function("context_transforms", function!(context_transforms_inner, 1))?;
    cldr.define_module_function("context_transform", function!(context_transform_inner, 3))?;
    cldr.define_module_function("character_labels", function!(character_labels_inner, 1))?;
    cldr.define_module_function("character_label", function!(character_label_inner, 2))?;
    cldr.define_module_function("character_label_pattern", function!(character_label_pattern_inner, 2))?;
    cldr.define_module_function("typographic_names", function!(typographic_names_inner, 1))?;
    cldr.define_module_function("typographic_name", function!(typographic_name_inner, 2))?;
    cldr.define_module_function("exemplar_characters", function!(exemplar_characters_inner, 1))?;
    cldr.define_module_function("compact_decimal_formats", function!(compact_decimal_formats_inner, 1))?;
    cldr.define_module_function("compact_decimal_pattern", function!(compact_decimal_pattern_inner, 4))?;
    cldr.define_module_function("currency_spacing", function!(currency_spacing_inner, 1))?;
    cldr.define_module_function("number_symbols_for", function!(number_symbols_for_inner, 2))?;
    cldr.define_module_function("rg_scope", function!(rg_scope_inner, 0))?;
    cldr.define_module_function("currency_fraction", function!(currency_fraction_inner, 1))?;
    cldr.define_module_function("calendar_preference", function!(calendar_preference_inner, 1))?;
    cldr.define_module_function("time_data", function!(time_data_inner, 1))?;
    cldr.define_module_function("day_period_rules", function!(day_period_rules_inner, 1))?;
    cldr.define_module_function("day_period", function!(day_period_inner, 3))?;
    cldr.define_module_function("unit_preferences", function!(unit_preferences_inner, 1))?;
    cldr.define_module_function("unit_preference", function!(unit_preference_inner, 3))?;
    cldr.define_module_function("parent_locale", function!(parent_locale_inner, 1))?;
    cldr.define_module_function("collation_parent", function!(collation_parent_inner, 1))?;
    cldr.define_module_function("maximize_locale", function!(maximize_locale_inner, 1))?;
    cldr.define_module_function("minimize_locale", function!(minimize_locale_inner, 2))?;
    cldr.define_module_function("canonical_locale", function!(canonical_locale_inner, 1))?;
    cldr.define_module_function("numbering_system", function!(numbering_system_inner, 1))?;
    cldr.define_module_function("numbering_systems", function!(numbering_systems_inner, 0))?;
    cldr.define_module_function("default_numbering_system", function!(default_numbering_system_inner, 1))?;
    cldr.define_module_function("other_numbering_systems", function!(other_numbering_systems_inner, 1))?;
    cldr.define_module_function("territory_containment", function!(territory_containment_inner, 1))?;
    cldr.define_module_function("territory_contains", function!(territory_contains_inner, 1))?;
    cldr.define_module_function("territory_containers", function!(territory_containers_inner, 1))?;
    cldr.define_module_function("windows_zone", function!(windows_zone_inner, 2))?;
    cldr.define_module_function("windows_zones", function!(windows_zones_inner, 0))?;
    cldr.define_module_function("windows_zone_name", function!(windows_zone_name_inner, 1))?;
    cldr.define_module_function("subdivision_contains", function!(subdivision_contains_inner, 1))?;
    cldr.define_module_function("subdivision_container", function!(subdivision_container_inner, 1))?;
    cldr.define_module_function("subdivision_containment", function!(subdivision_containment_inner, 0))?;
    cldr.define_module_function("character_fallback", function!(character_fallback_inner, 1))?;
    cldr.define_module_function("character_fallbacks", function!(character_fallbacks_inner, 0))?;
    cldr.define_module_function("language_matching", function!(language_matching_inner, 0))?;
    cldr.define_module_function("language_match_distance", function!(language_match_distance_inner, 2))?;
    cldr.define_module_function("grammatical_data", function!(grammatical_data_inner, 0))?;
    cldr.define_module_function("grammatical_features", function!(grammatical_features_inner, 1))?;
    cldr.define_module_function("grammatical_derivations", function!(grammatical_derivations_inner, 1))?;
    cldr.define_module_function("person_list_gender", function!(person_list_gender_inner, 1))?;
    cldr.define_module_function("emoji_annotation", function!(emoji_annotation_inner, 2))?;
    cldr.define_module_function("emoji_annotations", function!(emoji_annotations_inner, 1))?;
    cldr.define_module_function("bcp47_keywords", function!(bcp47_keywords_inner, 0))?;
    cldr.define_module_function("bcp47_keyword", function!(bcp47_keyword_inner, 1))?;
    cldr.define_module_function("subdivision_alias", function!(subdivision_alias_inner, 1))?;
    cldr.define_module_function("zone_alias", function!(zone_alias_inner, 1))?;
    cldr.define_module_function("person_names", function!(person_names_inner, 1))?;
    cldr.define_module_function("person_name_order", function!(person_name_order_inner, 1))?;
    cldr.define_module_function("person_name_pattern", function!(person_name_pattern_inner, 5))?;
    cldr.define_module_function("locale_keywords", function!(locale_keywords_inner, 1))?;
    cldr.define_module_function("segmentations", function!(segmentations_inner, 1))?;
    cldr.define_module_function("sentence_suppressions", function!(sentence_suppressions_inner, 1))?;
    cldr.define_module_function("unit_gender", function!(unit_gender_inner, 3))?;
    cldr.define_module_function("unit_grammatical_pattern", function!(unit_grammatical_pattern_inner, 5))?;
    cldr.define_module_function("emoji_derived_annotation", function!(emoji_derived_annotation_inner, 2))?;
    cldr.define_module_function("emoji_derived_annotations", function!(emoji_derived_annotations_inner, 1))?;
    cldr.define_module_function("calendar_symbols", function!(calendar_symbols_inner, 2))?;
    cldr.define_module_function("list_patterns", function!(list_patterns_inner, 0))?;
    cldr.define_module_function("list", function!(list_inner, 4))?;
    cldr.define_module_function("number_symbols", function!(number_symbols_inner, 1))?;
    cldr.define_module_function("number_format", function!(number_format_inner, 1))?;
    cldr.define_module_function("number_patterns", function!(number_patterns_inner, 1))?;
    cldr.define_module_function("rbnf", function!(rbnf_inner, 1))?;
    cldr.define_module_function("display_name", function!(display_name_inner, 3))?;
    cldr.define_module_function("code_pattern", function!(code_pattern_inner, 2))?;
    cldr.define_module_function("locale_display_pattern", function!(locale_display_pattern_inner, 1))?;
    cldr.define_module_function("subdivision_names", function!(subdivision_names_inner, 1))?;
    cldr.define_module_function("subdivision_name", function!(subdivision_name_inner, 2))?;
    cldr.define_module_function("unit_name", function!(unit_name_inner, 3))?;
    cldr.define_module_function("unit_pattern", function!(unit_pattern_inner, 4))?;
    cldr.define_module_function("unit_compound_pattern", function!(unit_compound_pattern_inner, 4))?;
    cldr.define_module_function("unit_sequence", function!(unit_sequence_inner, 3))?;
    cldr.define_module_function("duration_pattern", function!(duration_pattern_inner, 2))?;
    cldr.define_module_function("coordinate_unit_name", function!(coordinate_unit_name_inner, 2))?;
    cldr.define_module_function("coordinate_unit_pattern", function!(coordinate_unit_pattern_inner, 3))?;
    cldr.define_module_function("date_pattern", function!(date_pattern_inner, 3))?;
    cldr.define_module_function("date_field_name", function!(date_field_name_inner, 2))?;
    cldr.define_module_function("relative_date", function!(relative_date_inner, 3))?;
    cldr.define_module_function("relative_time_pattern", function!(relative_time_pattern_inner, 4))?;
    cldr.define_module_function("time_zone_name", function!(time_zone_name_inner, 4))?;
    cldr.define_module_function("time_zone_exemplar_city", function!(time_zone_exemplar_city_inner, 2))?;
    cldr.define_module_function("metazone_name", function!(metazone_name_inner, 4))?;
    cldr.define_module_function("time_zone_formats", function!(time_zone_formats_inner, 1))?;
    cldr.define_module_function("time_zone_metazone", function!(time_zone_metazone_inner, 1))?;
    cldr.define_module_function("delimiters", function!(delimiters_inner, 1))?;
    cldr.define_module_function("date_interval_patterns", function!(date_interval_patterns_inner, 2))?;
    cldr.define_module_function("date_interval_pattern", function!(date_interval_pattern_inner, 3))?;
    cldr.define_module_function("interval_format_fallback", function!(interval_format_fallback_inner, 1))?;
    cldr.define_module_function("date_skeleton", function!(date_skeleton_inner, 2))?;
    cldr.define_module_function("currency_name", function!(currency_name_inner, 2))?;
    cldr.define_module_function("currency_symbol", function!(currency_symbol_inner, 3))?;
    cldr.define_module_function("currency_pattern", function!(currency_pattern_inner, 3))?;
    cldr.define_module_function("spellout", function!(spellout_inner, 3))?;
    cldr.define_module_function("ordinal", function!(ordinal_inner, 3))?;
    cldr.define_module_function("spellout_decimal", function!(spellout_decimal_inner, 3))?;
    cldr.define_module_function("ordinal_decimal", function!(ordinal_decimal_inner, 3))?;
    cldr.define_module_function("rbnf_rulesets", function!(rbnf_rulesets_inner, 1))?;
    cldr.define_module_function("set_data_dir", function!(set_data_dir_inner, 1))?;
    cldr.define_module_function("load_data_dir", function!(load_data_dir_inner, 1))?;

    let collation: RModule = module.define_module("Collation")?;
    collation.define_module_function("sort_key", function!(collation_sort_key_inner, 3))?;
    collation.define_module_function("compare", function!(collation_compare_inner, 4))?;
    collation.define_module_function("search", function!(collation_search_inner, 4))?;

    let fluent: RModule = module.define_module("Fluent")?;
    fluent.define_module_function("format", function!(format_inner, 3))?;
    fluent.define_module_function("format_with_locale", function!(format_with_locale_inner, 4))?;
    fluent.define_module_function("format_with_options", function!(format_with_options_inner, 5))?;

    Ok(())
}
