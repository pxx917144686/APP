use reqwest::header::{HeaderValue, InvalidHeaderValue};

pub fn header_value(text: &str) -> Result<HeaderValue, InvalidHeaderValue> {
    HeaderValue::from_bytes(text.as_bytes())
}
