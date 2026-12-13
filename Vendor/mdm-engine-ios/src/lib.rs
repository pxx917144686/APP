//! Mister Download Manager download engine. See notes/ENGINE.md.

pub mod agent;
pub mod browserlike;
pub mod coding;
pub mod cookies;
pub mod disk;
pub mod dns;
pub mod download;
pub mod fault;
pub mod folder;
pub mod ftp;
pub mod hosts;
pub mod hub;
// Public for the fuzz targets (fuzz/): `links` and `declared_videos` without a network.
pub mod html;
pub mod limiter;
pub mod mirrors;
pub mod naming;
pub mod net;
pub mod pac;
pub mod planner;
pub mod ram;
pub mod remotezip;
pub mod repair;
pub mod server;
pub mod sites;
#[doc(hidden)]
pub mod slowdisk;
mod sparse;
pub mod state;
pub mod tls;
pub mod unlock;
pub mod verify;
pub mod wanted;

pub use dns::{Dns, DnsChoice, DnsError};
pub use download::{
    Destination, Download, Error, Event, FileHook, FreshCheck, FreshExpect, FreshMismatch,
    KeptAnswer, NetKind, Options, Outcome, ProbeInfo, Proxy, Request, Snapshot,
    check_fresh_address, fetch, fetch_while, fresh_link_on_page, hop_client, http_client,
    page_links, page_videos, probe, probe_kept, supported,
};
pub use html::{DeclaredVideo, DeclaredVideos};
pub use mirrors::{MirrorProblem, MirrorState, MirrorView};
pub use net::{NetError, Route};
pub use server::Server;
pub use sites::Refusal;
pub use tls::{AllowedCert, CertDetails, CertInfo, CertProblem, CertRefusal};
pub use unlock::{ServiceFault, Unlocked, Unlocker};
