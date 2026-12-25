//! The part of ShadowMaster3000 that runs on the phone: it reads a prepared
//! city pack and answers "is this pavement in shade at this minute?" and
//! "how do I walk from A to B with less sun?".

pub mod geo;
pub mod navigate;
pub mod pack;
pub mod route;
pub mod shade;
pub mod sun;
