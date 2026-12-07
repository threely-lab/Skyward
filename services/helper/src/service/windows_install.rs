use anyhow::{bail, Context, Result};
use std::ffi::OsString;
use std::fs::{self, File, OpenOptions};
use std::os::windows::ffi::{OsStrExt, OsStringExt};
use std::os::windows::fs::{MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use windows_sys::Win32::Foundation::LocalFree;
use windows_sys::Win32::Security::Authorization::ConvertStringSecurityDescriptorToSecurityDescriptorW;
use windows_sys::Win32::Security::{
    SetFileSecurityW, DACL_SECURITY_INFORMATION, OWNER_SECURITY_INFORMATION,
    PROTECTED_DACL_SECURITY_INFORMATION, SECURITY_ATTRIBUTES,
};
use windows_sys::Win32::Storage::FileSystem::{
    CreateDirectoryW, FILE_ATTRIBUTE_REPARSE_POINT, FILE_SHARE_READ,
};
use windows_sys::Win32::System::Com::CoTaskMemFree;
use windows_sys::Win32::UI::Shell::{FOLDERID_ProgramFiles, SHGetKnownFolderPath};

use super::super::hub::{open_verified_core, EXPECTED_CORE_SHA256};

#[cfg(target_arch = "x86_64")]
const WINTUN_SHA256: &str = "e5da8447dc2c320edc0fc52fa01885c103de8c118481f683643cacc3220dafce";
#[cfg(target_arch = "aarch64")]
const WINTUN_SHA256: &str = "f7ba89005544be9d85231a9e0d5f23b2d15b3311667e2dad0debd344918a3f80";
#[cfg(target_arch = "x86")]
const WINTUN_SHA256: &str = "d694fa46ab4cfebcb2632d094c7aa97278eef2f8052438621766d863ae98a931";

fn wide(path: &Path) -> Vec<u16> {
    path.as_os_str().encode_wide().chain(Some(0)).collect()
}

fn reject_reparse(path: &Path) -> Result<()> {
    let metadata =
        fs::symlink_metadata(path).with_context(|| format!("inspect {}", path.display()))?;
    if metadata.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
        bail!("refusing a reparse point at {}", path.display());
    }
    Ok(())
}

fn secure_directory(path: &Path) -> Result<()> {
    let sddl: Vec<u16> = "O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;GRGX;;;BU)\0"
        .encode_utf16()
        .collect();
    let mut descriptor = std::ptr::null_mut();
    unsafe {
        if ConvertStringSecurityDescriptorToSecurityDescriptorW(
            sddl.as_ptr(),
            1,
            &mut descriptor,
            std::ptr::null_mut(),
        ) == 0
        {
            return Err(std::io::Error::last_os_error())
                .context("create helper security descriptor");
        }
    }
    let result = (|| {
        let name = wide(path);
        let attributes = SECURITY_ATTRIBUTES {
            nLength: std::mem::size_of::<SECURITY_ATTRIBUTES>() as u32,
            lpSecurityDescriptor: descriptor,
            bInheritHandle: 0,
        };
        let created = unsafe { CreateDirectoryW(name.as_ptr(), &attributes) };
        if created == 0 && std::io::Error::last_os_error().raw_os_error() != Some(183) {
            return Err(std::io::Error::last_os_error())
                .context("create protected helper directory");
        }
        reject_reparse(path)?;
        let applied = unsafe {
            SetFileSecurityW(
                name.as_ptr(),
                OWNER_SECURITY_INFORMATION
                    | DACL_SECURITY_INFORMATION
                    | PROTECTED_DACL_SECURITY_INFORMATION,
                descriptor,
            )
        };
        if applied == 0 {
            return Err(std::io::Error::last_os_error())
                .context("protect helper directory permissions");
        }
        Ok(())
    })();
    unsafe {
        LocalFree(descriptor as _);
    }
    result
}

pub(super) fn protected_executable() -> Result<PathBuf> {
    let mut folder = std::ptr::null_mut();
    let status = unsafe { SHGetKnownFolderPath(&FOLDERID_ProgramFiles, 0, 0, &mut folder) };
    if status < 0 {
        bail!("resolve Program Files: HRESULT {status:#x}");
    }
    let directory = unsafe {
        let mut len = 0;
        while *folder.add(len) != 0 {
            len += 1;
        }
        let path = PathBuf::from(OsString::from_wide(std::slice::from_raw_parts(folder, len)));
        CoTaskMemFree(folder as _);
        path.join("SkywardHelper")
    };
    reject_reparse(
        directory
            .parent()
            .context("helper install directory has no parent")?,
    )?;
    secure_directory(&directory)?;
    let source = std::env::current_exe().context("resolve helper executable path")?;
    let destination = directory.join("SkywardHelperService.exe");
    if source == destination {
        reject_reparse(&destination)?;
        return Ok(destination);
    }
    let core_name = env!("CORE_NAME");
    let core = open_verified_core(&source.with_file_name(core_name), EXPECTED_CORE_SHA256)
        .context("verify bundled Core before privileged installation")?;
    install_file(core, &directory.join(core_name))?;
    let driver_path = source.with_file_name("wintun.dll");
    if driver_path.try_exists().context("inspect bundled Wintun")? {
        let mut driver = OpenOptions::new()
            .read(true)
            .share_mode(FILE_SHARE_READ)
            .open(&driver_path)
            .context("open bundled Wintun")?;
        use sha2::{Digest, Sha256};
        let mut hasher = Sha256::new();
        std::io::copy(&mut driver, &mut hasher).context("hash bundled Wintun")?;
        if format!("{:x}", hasher.finalize()) != WINTUN_SHA256 {
            bail!("bundled Wintun SHA256 mismatch");
        }
        use std::io::{Seek, SeekFrom};
        driver.seek(SeekFrom::Start(0))?;
        install_file(driver, &directory.join("wintun.dll"))?;
    }
    install_file(
        File::open(&source).context("open helper executable")?,
        &destination,
    )?;
    Ok(destination)
}

fn install_file(mut input: File, destination: &Path) -> Result<()> {
    use std::io::{Seek, SeekFrom};
    input.seek(SeekFrom::Start(0))?;
    let staging = destination.with_extension(format!("{}.tmp", std::process::id()));
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&staging)
        .context("stage protected helper executable")?;
    let result = (|| {
        std::io::copy(&mut input, &mut output).context("copy protected helper executable")?;
        output
            .sync_all()
            .context("flush protected helper executable")?;
        drop(output);
        match fs::symlink_metadata(&destination) {
            Ok(_) => {
                reject_reparse(&destination)?;
                fs::remove_file(&destination).context("replace protected helper executable")?;
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => return Err(error).context("inspect installed helper"),
        }
        fs::rename(&staging, &destination).context("install protected helper executable")?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&staging);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn protected_files_are_replaced_from_the_beginning_of_the_verified_handle() {
        use std::io::{Seek, SeekFrom, Write};
        let path = std::env::temp_dir().join(format!("skyward-helper-copy-{}", std::process::id()));
        secure_directory(&path).unwrap();
        let source = path.join("source.exe");
        let destination = path.join("installed.exe");
        fs::write(&destination, b"old").unwrap();
        let mut file = File::create(&source).unwrap();
        file.write_all(b"verified executable").unwrap();
        drop(file);
        let mut file = File::open(&source).unwrap();
        file.seek(SeekFrom::End(0)).unwrap();
        install_file(file, &destination).unwrap();
        assert_eq!(fs::read(&destination).unwrap(), b"verified executable");
        assert_eq!(fs::read_dir(&path).unwrap().count(), 2);
        fs::remove_dir_all(&path).unwrap();
    }

    #[test]
    fn protected_directory_does_not_inherit_user_write_access() {
        let path = std::env::temp_dir().join(format!("skyward-helper-acl-{}", std::process::id()));
        secure_directory(&path).unwrap();
        let output = std::process::Command::new("icacls")
            .arg(&path)
            .output()
            .unwrap();
        assert!(output.status.success());
        let acl = String::from_utf8_lossy(&output.stdout);
        assert!(!acl.contains("(I)"), "{acl}");
        assert!(acl.contains("(OI)(CI)(RX)"), "{acl}");
        fs::remove_dir(&path).unwrap();
    }
}
