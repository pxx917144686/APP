#![allow(unsafe_code)]

use std::fs::File;

pub const MIN_SIZE: u64 = 5 << 20;

pub fn set(file: &File, sparse: bool) -> bool {
    imp::set(file, sparse)
}

#[cfg(windows)]
mod imp {
    use std::os::windows::io::AsRawHandle;

    use windows_sys::Win32::System::IO::DeviceIoControl;
    use windows_sys::Win32::System::Ioctl::{FILE_SET_SPARSE_BUFFER, FSCTL_SET_SPARSE};

    pub fn set(file: &std::fs::File, sparse: bool) -> bool {
        let input = FILE_SET_SPARSE_BUFFER {
            SetSparse: u8::from(sparse),
        };
        let mut returned = 0u32;
        let ok = unsafe {
            DeviceIoControl(
                file.as_raw_handle(),
                FSCTL_SET_SPARSE,
                (&raw const input).cast(),
                size_of::<FILE_SET_SPARSE_BUFFER>() as u32,
                std::ptr::null_mut(),
                0,
                &mut returned,
                std::ptr::null_mut(),
            )
        };
        ok != 0
    }
}

#[cfg(target_os = "linux")]
mod imp {
    use rustix::fs::{XattrFlags, fgetxattr, fsetxattr};

    const NTFS_ATTRIB: &str = "system.ntfs_attrib";
    const FILE_ATTRIBUTE_SPARSE_FILE: u32 = 0x200;

    pub fn set(file: &std::fs::File, sparse: bool) -> bool {
        if !sparse {
            return false;
        }
        let mut buf = [0u8; 4];
        let Ok(4) = fgetxattr(file, NTFS_ATTRIB, &mut buf) else {
            return false;
        };
        let attrib = u32::from_ne_bytes(buf);
        if attrib & FILE_ATTRIBUTE_SPARSE_FILE != 0 {
            return true;
        }
        let new = (attrib | FILE_ATTRIBUTE_SPARSE_FILE).to_ne_bytes();
        fsetxattr(file, NTFS_ATTRIB, &new, XattrFlags::empty()).is_ok()
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
mod imp {
    pub fn set(_: &std::fs::File, _: bool) -> bool {
        false
    }
}

#[cfg(all(test, windows))]
mod tests {
    use std::io::{Seek, SeekFrom, Write};
    use std::os::windows::fs::MetadataExt;

    use super::*;

    const FILE_ATTRIBUTE_SPARSE_FILE: u32 = 0x200;

    fn is_sparse(f: &File) -> bool {
        f.metadata().unwrap().file_attributes() & FILE_ATTRIBUTE_SPARSE_FILE != 0
    }

    fn on_drive(path: &std::path::Path) -> u64 {
        use std::os::windows::ffi::OsStrExt;
        use windows_sys::Win32::Storage::FileSystem::GetCompressedFileSizeW;
        let wide: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
        let mut high = 0u32;
        let low = unsafe { GetCompressedFileSizeW(wide.as_ptr(), &mut high) };
        if low == u32::MAX {
            let e = std::io::Error::last_os_error();
            assert_eq!(e.raw_os_error(), Some(0), "GetCompressedFileSizeW: {e}");
        }
        (u64::from(high) << 32) | u64::from(low)
    }

    #[test]
    fn a_sparse_part_file_is_written_far_in_without_a_fill() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("p.bin");
        let mut f = File::options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(true)
            .open(&path)
            .unwrap();
        assert!(set(&f, true), "NTFS temp folder");
        assert!(is_sparse(&f));
        f.set_len(4 << 30).unwrap();
        f.seek(SeekFrom::Start(2 << 30)).unwrap();
        f.write_all(&[7u8; 1 << 20]).unwrap();
        f.sync_data().unwrap();
        let used = on_drive(&path);
        assert!(
            ((1 << 20)..(64 << 20)).contains(&used),
            "{used} bytes on the drive"
        );
        f.set_len(0).unwrap();
        assert!(set(&f, false));
        assert!(!is_sparse(&f));
    }
}

#[cfg(all(test, target_os = "linux"))]
mod linux_tests {
    use std::os::unix::fs::{FileExt, MetadataExt};

    use super::*;

    fn part_file(dir: &std::path::Path) -> File {
        File::options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(true)
            .open(dir.join("p.bin"))
            .unwrap()
    }

    #[test]
    fn other_file_systems_are_left_as_they_are() {
        let dir = tempfile::tempdir().unwrap();
        let f = part_file(dir.path());
        assert!(!set(&f, true));
        assert!(!set(&f, false));
    }

    #[test]
    #[ignore = "needs an NTFS folder (ntfs3) in MDM_TEST_NTFS_DIR"]
    fn an_ntfs3_part_file_is_written_far_in_without_a_fill() {
        let root = std::env::var_os("MDM_TEST_NTFS_DIR").expect("MDM_TEST_NTFS_DIR");
        let dir = tempfile::tempdir_in(root).unwrap();
        let f = part_file(dir.path());
        assert!(set(&f, true), "ntfs3 takes the sparse attribute");
        assert!(set(&f, true), "and says so again");
        f.set_len(4 << 30).unwrap();
        f.write_all_at(&[7u8; 1 << 20], 2 << 30).unwrap();
        f.sync_data().unwrap();
        let used = f.metadata().unwrap().blocks() * 512;
        assert!(
            ((1 << 20)..(64 << 20)).contains(&used),
            "{used} bytes on the drive"
        );
    }
}
