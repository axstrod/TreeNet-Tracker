//! Lets an iPhone app set the phone's own simulated location, with no computer attached.
//!
//! A loopback VPN app makes the phone reachable from itself at `10.7.0.1`. Through that address this library
//! opens the same developer connection a computer would, using a pairing file the computer made once, and asks
//! Apple's location simulation service to hold a spot. The spot lasts as long as the connection does.

mod ffi;
mod session;

pub use session::{Failure, Request, Session, check_pairing};
