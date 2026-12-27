//! Plays the controlling side's voice into a virtual audio device, so that apps on this
//! computer can pick it as their microphone. Off unless the owner turns it on in Settings.

pub const DEVICE_PREFIX: &str = "BlackHole";

#[cfg(target_os = "macos")]
pub fn output_device() -> Option<cpal::Device> {
    use cpal::traits::{DeviceTrait, HostTrait};
    cpal::default_host()
        .output_devices()
        .ok()?
        .find(|d| d.name().map_or(false, |n| n.starts_with(DEVICE_PREFIX)))
}

#[cfg(target_os = "macos")]
pub fn is_ready() -> bool {
    use base::config::keys::OPTION_ALLOW_REMOTE_MIC;
    if hbb_common::config::Config::get_option(OPTION_ALLOW_REMOTE_MIC) != "Y" {
        return false;
    }
    let found = output_device().is_some();
    if !found {
        hbb_common::log::warn!("Remote microphone is allowed, but no {DEVICE_PREFIX} device");
    }
    found
}

#[cfg(not(target_os = "macos"))]
pub fn is_ready() -> bool {
    false
}
