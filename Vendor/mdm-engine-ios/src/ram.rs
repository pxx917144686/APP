//! The computer's free memory, as its system counts it for a program that wants more: what a
//! download may keep in memory for a disk that is behind (`download::hold_ceiling`, #2449) is a
//! share of it, so a computer short of memory isn't asked for hundreds of MB more.
//!
//! - Windows: the physical memory available now (`GlobalMemoryStatusEx`'s `ullAvailPhys`,
//!   Task Manager's "Available").
//! - Linux and Android: `MemAvailable` in `/proc/meminfo` (free memory plus the caches the
//!   kernel can drop at once).
//! - macOS: the share of memory the system counts as free (`kern.memorystatus_level`, a
//!   percentage, the figure behind Activity Monitor's memory pressure) of all of it
//!   (`hw.memsize`).
//!
//! `None` where the system can't say (another Unix, a failed call): the caller keeps its own
//! limit then.

/// The bytes of memory free for a program now, if the system says.
pub fn available() -> Option<u64> {
    imp::available().filter(|&n| n > 0)
}

#[cfg(windows)]
#[allow(unsafe_code)] // One call; the engine's other unsafe code is in `crate::sparse` and `crate::disk`.
mod imp {
    use windows_sys::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};

    pub fn available() -> Option<u64> {
        // SAFETY: MEMORYSTATUSEX is plain data, all zeros a valid value; `dwLength` is set to its
        // size before the call as the documentation asks, and the struct outlives the call.
        let mut st: MEMORYSTATUSEX = unsafe { std::mem::zeroed() };
        st.dwLength = size_of::<MEMORYSTATUSEX>() as u32;
        // SAFETY: `st` is a valid, writable MEMORYSTATUSEX with its length set.
        let ok = unsafe { GlobalMemoryStatusEx(&mut st) };
        (ok != 0).then_some(st.ullAvailPhys)
    }
}

#[cfg(any(target_os = "linux", target_os = "android"))]
mod imp {
    pub fn available() -> Option<u64> {
        let text = std::fs::read_to_string("/proc/meminfo").ok()?;
        super::mem_available(&text)
    }
}

#[cfg(target_os = "macos")]
#[allow(unsafe_code)] // Two sysctl reads; the engine's other unsafe code is in `crate::sparse` and `crate::disk`.
mod imp {
    use std::ffi::{CStr, c_char, c_int, c_void};

    unsafe extern "C" {
        fn sysctlbyname(
            name: *const c_char,
            oldp: *mut c_void,
            oldlenp: *mut usize,
            newp: *mut c_void,
            newlen: usize,
        ) -> c_int;
    }

    /// One sysctl value of type `T` (an integer of its exact size), by name.
    fn read<T: Default + Copy>(name: &CStr) -> Option<T> {
        let mut value = T::default();
        let mut len = size_of::<T>();
        // SAFETY: `name` is NUL-terminated and outlives the call; `value` is writable and `len`
        // says its size, which the call checks (it fails rather than write past it); nothing is
        // set (null new value, length 0).
        let ok = unsafe {
            sysctlbyname(
                name.as_ptr(),
                (&raw mut value).cast(),
                &mut len,
                std::ptr::null_mut(),
                0,
            )
        };
        (ok == 0 && len == size_of::<T>()).then_some(value)
    }

    pub fn available() -> Option<u64> {
        let total: u64 = read(c"hw.memsize")?;
        let level: c_int = read(c"kern.memorystatus_level")?;
        let level = u64::try_from(level).ok().filter(|l| *l <= 100)?;
        Some(total / 100 * level)
    }
}

// Other systems (the BSDs): no figure; the caller keeps its own limit.
#[cfg(not(any(
    windows,
    target_os = "linux",
    target_os = "android",
    target_os = "macos"
)))]
mod imp {
    pub fn available() -> Option<u64> {
        None
    }
}

/// `MemAvailable` (kB) in `/proc/meminfo`'s text, as bytes.
#[cfg_attr(not(any(target_os = "linux", target_os = "android")), allow(dead_code))]
fn mem_available(meminfo: &str) -> Option<u64> {
    let line = meminfo
        .lines()
        .find_map(|l| l.strip_prefix("MemAvailable:"))?;
    let kb: u64 = line.trim().strip_suffix("kB")?.trim().parse().ok()?;
    kb.checked_mul(1024)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_mem_available_from_meminfo() {
        let text = "MemTotal:       16303916 kB\nMemFree:         1211784 kB\nMemAvailable:    9876543 kB\nBuffers:          123 kB\n";
        assert_eq!(mem_available(text), Some(9_876_543 * 1024));
        assert_eq!(mem_available("MemTotal: 1 kB\n"), None);
        assert_eq!(mem_available("MemAvailable: lots\n"), None);
    }

    /// Windows, Linux and macOS say; what they say is some memory, and less than 16 TiB.
    #[test]
    #[cfg(any(windows, target_os = "linux", target_os = "macos"))]
    fn the_system_says_how_much_memory_is_free() {
        let free = available().expect("the system's free memory");
        assert!((1 << 20..16 << 40).contains(&free), "{free}");
    }
}
