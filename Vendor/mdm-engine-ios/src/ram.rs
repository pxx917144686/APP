
pub fn available() -> Option<u64> {
    imp::available().filter(|&n| n > 0)
}

#[cfg(windows)]
#[allow(unsafe_code)]
mod imp {
    use windows_sys::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};

    pub fn available() -> Option<u64> {
        let mut st: MEMORYSTATUSEX = unsafe { std::mem::zeroed() };
        st.dwLength = size_of::<MEMORYSTATUSEX>() as u32;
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
#[allow(unsafe_code)]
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

    fn read<T: Default + Copy>(name: &CStr) -> Option<T> {
        let mut value = T::default();
        let mut len = size_of::<T>();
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

    #[test]
    #[cfg(any(windows, target_os = "linux", target_os = "macos"))]
    fn the_system_says_how_much_memory_is_free() {
        let free = available().expect("the system's free memory");
        assert!((1 << 20..16 << 40).contains(&free), "{free}");
    }
}
