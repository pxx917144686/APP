
pub mod archive;
pub mod gdrive;
mod gofile;
mod lulustream;
mod mediafire;
mod rapidgator;
mod samefile;
pub(crate) mod wetransfer;

use url::Url;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Refusal {
    Drive { message: String },
    SignIn,
    NoAccess,
    Folder,
    NeedsBrowser { site: String },
    Expired { site: String },
    NotTaken { site: String },
    Service {
        service: String,
        fault: crate::unlock::ServiceFault,
    },
}

impl std::fmt::Display for Refusal {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Refusal::Drive { message } => {
                write!(f, "Google Drive won't give this file now: {message}")
            }
            Refusal::SignIn => write!(
                f,
                "this Google Drive file needs you to sign in: sign in to Google in your browser, \
                 then download it from there"
            ),
            Refusal::NoAccess => write!(
                f,
                "your Google account has no access to this file, or its owner turned off \
                 downloading"
            ),
            Refusal::Folder => write!(f, "this is a Google Drive folder, not a file"),
            Refusal::NeedsBrowser { site } => write!(
                f,
                "this {site} link is a web page, not the file: open it in your browser and download from there"
            ),
            Refusal::Expired { site } => write!(
                f,
                "this {site} link has expired or was deleted: ask whoever sent it for a new one"
            ),
            Refusal::NotTaken { site } => write!(
                f,
                "{site} didn't give the file this time: try again in a moment"
            ),
            Refusal::Service { service, fault } => write!(f, "{service}: {fault}"),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum PageSays {
    Next(Url),
    Form { action: Url, body: String },
    Refused(Refusal),
    Nothing,
}

pub(crate) fn name_in_address(url: &Url) -> Option<String> {
    mediafire::name_in_address(url)
}

pub(crate) fn info_api(url: &Url) -> Option<Url> {
    mediafire::info_api(url)
}

pub(crate) fn read_info(answer: &[u8]) -> Option<Result<(String, Option<u64>), ()>> {
    mediafire::read_info(answer)
}

pub(crate) fn not_a_file(url: &Url) -> Option<Refusal> {
    gdrive::not_a_file(url)
        .or_else(|| gofile::not_a_file(url))
        .or_else(|| wetransfer::not_a_file(url))
}

pub(crate) fn rewrite(url: &Url) -> Option<Url> {
    gdrive::rewrite(url).or_else(|| lulustream::rewrite(url))
}

pub(crate) fn form_refused(at: &Url) -> Option<Refusal> {
    lulustream::form_refused(at)
}

pub(crate) fn read_page(at: &Url, page: &[u8]) -> PageSays {
    if gdrive::is_drive_host(at) {
        gdrive::read_page(at, &String::from_utf8_lossy(page))
    } else if mediafire::is_site(at) {
        mediafire::read_page(at, &String::from_utf8_lossy(page))
    } else if rapidgator::is_site(at) {
        rapidgator::read_page(at, &String::from_utf8_lossy(page))
    } else if lulustream::is_site(at) {
        lulustream::read_page(at, &String::from_utf8_lossy(page))
    } else {
        PageSays::Nothing
    }
}

pub(crate) fn origin(url: &Url, pages: &[Url]) -> Option<Url> {
    mediafire::origin(url)
        .or_else(|| rapidgator::origin(url, pages))
        .or_else(|| lulustream::origin(url, pages))
}

pub(crate) fn same_file_link(page: &str, at: &Url, old: &Url) -> Option<Url> {
    samefile::same_file_link(page, at, old)
}

pub(crate) fn same_file_link_where(
    page: &str,
    at: &Url,
    old: &Url,
    accept: impl Fn(&Url) -> bool,
) -> Option<Url> {
    samefile::same_file_link_where(page, at, old, accept)
}

pub(crate) fn expiring(url: &Url) -> bool {
    rapidgator::expiring(url)
}

pub(crate) fn refused(asked: &Url, at: &Url, status: u16) -> Option<Refusal> {
    gdrive::refused(asked, at, status)
}

pub(crate) fn same_party(a: &Url, b: &Url) -> bool {
    gdrive::same_party(a, b)
        || archive::same_party(a, b)
        || rapidgator::same_party(a, b)
        || lulustream::same_party(a, b)
}

pub(crate) fn user_agent(url: &Url) -> Option<&'static str> {
    gdrive::user_agent(url)
}

pub(crate) fn second_look(at: &Url) -> Option<Url> {
    gdrive::second_look(at)
}

pub(crate) fn expects_file(at: &Url) -> bool {
    gdrive::expects_file(at)
        || mediafire::expects_file(at)
        || rapidgator::expects_file(at)
        || lulustream::expects_file(at)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_gofile_page_is_refused_before_asking() {
        let url = Url::parse("https://gofile.io/d/AbC123").unwrap();
        assert_eq!(
            not_a_file(&url),
            Some(Refusal::NeedsBrowser {
                site: "gofile".to_owned()
            })
        );
    }
}
