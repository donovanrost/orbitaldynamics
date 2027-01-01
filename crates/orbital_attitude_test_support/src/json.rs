// Only the frozen corpus dialect: unescaped ASCII strings, arrays, maps
// and bare scalars. Parse numbers directly to f64, preserving negative zero.
use alloc::{collections::BTreeMap, string::String, vec, vec::Vec};
use core::ops::Index;

pub enum Json {
    Object(BTreeMap<String, Json>),
    Array(Vec<Json>),
    Scalar(String),
}

impl Index<&str> for Json {
    type Output = Self;
    fn index(&self, key: &str) -> &Self {
        self.get(key).unwrap_or_else(|| panic!("missing {key}"))
    }
}
impl Json {
    pub fn get(&self, key: &str) -> Option<&Self> {
        let Self::Object(o) = self else {
            panic!("expected object")
        };
        o.get(key)
    }
    pub fn array(&self) -> &[Self] {
        let Self::Array(a) = self else {
            panic!("expected array")
        };
        a
    }
    pub fn number(&self) -> f64 {
        let Self::Scalar(s) = self else {
            panic!("expected number")
        };
        s.parse().unwrap()
    }
    pub fn numbers(&self) -> Vec<f64> {
        self.array().iter().map(Self::number).collect()
    }
    pub fn vector<const N: usize>(&self) -> [f64; N] {
        self.numbers().try_into().unwrap()
    }
    pub fn parse(mut s: &str) -> Self {
        let v = value(&mut s);
        assert!(s.trim().is_empty());
        v
    }
}
fn take(s: &mut &str, c: char) -> bool {
    *s = s.trim_start();
    if let Some(rest) = s.strip_prefix(c) {
        *s = rest;
        true
    } else {
        false
    }
}
fn string(s: &mut &str) -> String {
    assert!(take(s, '"'));
    let (text, rest) = s.split_once('"').unwrap();
    assert!(text.is_ascii() && !text.contains('\\'));
    *s = rest;
    text.into()
}
fn value(s: &mut &str) -> Json {
    if take(s, '{') {
        let mut map = BTreeMap::new();
        while !take(s, '}') {
            if !map.is_empty() {
                assert!(take(s, ','))
            }
            let key = string(s);
            assert!(take(s, ':'));
            assert!(map.insert(key, value(s)).is_none());
        }
        Json::Object(map)
    } else if take(s, '[') {
        let mut items = vec![];
        while !take(s, ']') {
            if !items.is_empty() {
                assert!(take(s, ','))
            }
            items.push(value(s));
        }
        Json::Array(items)
    } else if s.starts_with('"') {
        Json::Scalar(string(s))
    } else {
        let end = s.find([',', ']', '}']).unwrap();
        let (text, rest) = s.split_at(end);
        *s = rest;
        Json::Scalar(text.trim().into())
    }
}
