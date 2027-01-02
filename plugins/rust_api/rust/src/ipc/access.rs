use interprocess::local_socket::tokio::{prelude::*, Stream};
use interprocess::local_socket::ListenerOptions;
use std::io;

/// Linux carries an `fchmod` on the unbound socket over to the file `bind`
/// creates; other Unixes reject it and get `restrict_socket` after `bind`.
pub fn owner_only(options: ListenerOptions<'_>) -> io::Result<ListenerOptions<'_>> {
    #[cfg(target_os = "linux")]
    {
        use interprocess::os::unix::local_socket::ListenerOptionsExt as _;

        Ok(options.mode(0o600))
    }
    #[cfg(windows)]
    {
        use interprocess::os::windows::local_socket::ListenerOptionsExt as _;
        use interprocess::os::windows::security_descriptor::SecurityDescriptor;
        use widestring::U16CString;

        // Protected DACL: owner, SYSTEM and Administrators only (the latter
        // two so an elevated helper-launched core can still connect).
        let sddl = U16CString::from_str("D:P(A;;GA;;;OW)(A;;GA;;;SY)(A;;GA;;;BA)")
            .map_err(io::Error::other)?;
        Ok(options.security_descriptor(SecurityDescriptor::deserialize(&sddl)?))
    }
    #[cfg(all(not(target_os = "linux"), not(windows)))]
    {
        Ok(options)
    }
}

pub fn restrict_socket(path: &str) -> io::Result<()> {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;

        std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))?;
    }
    #[cfg(windows)]
    {
        let _ = path;
    }
    Ok(())
}

/// Reports the admitted peer's process ID where the platform knows it.
pub fn admit(stream: &Stream) -> io::Result<Option<u32>> {
    let credentials = stream.peer_creds()?;
    #[cfg(unix)]
    {
        let peer_uid = credentials
            .euid()
            .ok_or_else(|| denied("peer user ID is unavailable".into()))?;
        // SAFETY: geteuid() takes no arguments and cannot fail.
        let own_uid = unsafe { libc::geteuid() };
        if !is_permitted_uid(peer_uid, own_uid) {
            return Err(denied(format!(
                "peer uid {peer_uid} is neither {own_uid} nor root"
            )));
        }
    }
    #[allow(clippy::useless_conversion)]
    Ok(credentials.pid().and_then(|pid| u32::try_from(pid).ok()))
}

#[cfg(unix)]
fn denied(reason: String) -> io::Error {
    io::Error::new(io::ErrorKind::PermissionDenied, reason)
}

#[cfg(unix)]
fn is_permitted_uid(peer_uid: libc::uid_t, own_uid: libc::uid_t) -> bool {
    peer_uid == own_uid || peer_uid == 0
}

#[cfg(all(test, unix))]
mod tests {
    use super::is_permitted_uid;

    #[test]
    fn admits_the_socket_owner() {
        assert!(is_permitted_uid(501, 501));
    }

    #[test]
    fn admits_root_because_the_core_runs_privileged_for_tun() {
        assert!(is_permitted_uid(0, 501));
    }

    #[test]
    fn rejects_every_other_user() {
        assert!(!is_permitted_uid(502, 501));
        assert!(!is_permitted_uid(501, 0));
    }
}
