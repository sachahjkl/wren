//! The Darwin GPU process owns only the two socket ends and fixed-size mappings it needs.

use super::{IpcError, CONTROL_BYTES};
use std::ffi::CString;
use std::io;
use std::mem::{size_of, zeroed};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::net::{UnixDatagram, UnixStream};
use std::path::Path;
use std::ptr::{null, null_mut};
use std::sync::Mutex;
use std::time::{Duration, Instant};

// The spawn file actions reserve these slots above the standard streams.
const CONTROL_DESCRIPTOR: RawFd = libc::STDERR_FILENO + 1;
const BELL_DESCRIPTOR: RawFd = CONTROL_DESCRIPTOR + 1;
const SECTION_DESCRIPTOR: RawFd = BELL_DESCRIPTOR + 1;
// Move the sources above the destinations before any file action can overwrite one.
const FIRST_SOURCE_DESCRIPTOR: RawFd = SECTION_DESCRIPTOR + 1;
// Darwin can return all rights in one datagram even if the ancillary buffer is too short.
const MAX_DATAGRAM_DESCRIPTORS: usize = 512; // XNU UIPC_MAX_CMSG_FD.
const DESCRIPTOR_BYTES: usize = size_of::<RawFd>();
const CONTROL_SPACE: usize = unsafe { libc::CMSG_SPACE((MAX_DATAGRAM_DESCRIPTORS * DESCRIPTOR_BYTES) as u32) } as usize;
const SECTION_MARKER: u8 = b'S'; // Each descriptor datagram must carry the section tag.
const SECTION_TOKEN: SectionToken = 0; // Rights travel in FIFO order, not as descriptor numbers.

fn descriptor_result(descriptor: RawFd) -> io::Result<OwnedFd> {
    if descriptor < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(unsafe { OwnedFd::from_raw_fd(descriptor) })
}

fn check_zero(result: libc::c_int) -> io::Result<()> {
    if result == 0 {
        Ok(())
    } else {
        Err(io::Error::last_os_error())
    }
}

fn spawn_result(result: libc::c_int) -> io::Result<()> {
    if result == 0 {
        Ok(())
    } else {
        Err(io::Error::from_raw_os_error(result))
    }
}

fn close_on_exec(descriptor: RawFd) -> io::Result<()> {
    check_zero(unsafe { libc::fcntl(descriptor, libc::F_SETFD, libc::FD_CLOEXEC) })
}

pub fn on_main_thread() -> bool {
    unsafe { libc::pthread_main_np() != 0 }
}

// ---- shared memory ----

pub struct Section {
    descriptor: OwnedFd,
    base: *mut u8,
    bytes: u64,
}

unsafe impl Send for Section {}
unsafe impl Sync for Section {}

fn map(descriptor: RawFd, bytes: u64) -> io::Result<*mut u8> {
    let length = usize::try_from(bytes).map_err(io::Error::other)?;
    let address = unsafe {
        libc::mmap(
            null_mut(),
            length,
            libc::PROT_READ | libc::PROT_WRITE,
            libc::MAP_SHARED,
            descriptor,
            0,
        )
    };
    if address == libc::MAP_FAILED {
        return Err(io::Error::last_os_error());
    }
    Ok(address.cast())
}

fn map_received(descriptor: OwnedFd, bytes: u64) -> io::Result<*mut u8> {
    let page = unsafe { libc::sysconf(libc::_SC_PAGESIZE) };
    if page <= 0 {
        return Err(io::Error::other("the system did not report a page size"));
    }
    let page = page as u64;
    let length = bytes
        .checked_next_multiple_of(page)
        .ok_or_else(|| io::Error::other("the shared section size overflows"))?;
    let mut status: libc::stat = unsafe { zeroed() };
    check_zero(unsafe { libc::fstat(descriptor.as_raw_fd(), &mut status) })?;
    // XNU reports permissions without a file type for POSIX shared memory.
    if bytes == 0 || status.st_mode & libc::S_IFMT != 0 || u64::try_from(status.st_size).ok() != Some(length) {
        return Err(io::Error::other("the shared section has the wrong type or size"));
    }
    map(descriptor.as_raw_fd(), bytes)
}

impl Section {
    pub fn create(bytes: u64) -> Result<Self, String> {
        Self::allocate(bytes).map_err(|error| error.to_string())
    }

    fn allocate(bytes: u64) -> io::Result<Self> {
        let length = libc::off_t::try_from(bytes).map_err(io::Error::other)?;
        if length == 0 {
            return Err(io::Error::other("the shared section is empty"));
        }

        // A random name avoids sharing a namespace with a stale allocation after a crash.
        let mut random = 0u64;
        unsafe { libc::arc4random_buf((&mut random as *mut u64).cast(), size_of::<u64>()) };
        let name = CString::new(format!("/wren-webgl-{random:016x}")).map_err(io::Error::other)?;
        let permissions = libc::c_int::from(libc::S_IRUSR | libc::S_IWUSR);
        // Darwin's shm_open creates this descriptor close-on-exec.
        let descriptor =
            descriptor_result(unsafe { libc::shm_open(name.as_ptr(), libc::O_RDWR | libc::O_CREAT | libc::O_EXCL, permissions) })?;
        check_zero(unsafe { libc::shm_unlink(name.as_ptr()) })?;
        check_zero(unsafe { libc::ftruncate(descriptor.as_raw_fd(), length) })?;

        // XNU permits one ftruncate per object. A peer with resize rights can otherwise fault our mapping.
        let shrank = unsafe { libc::ftruncate(descriptor.as_raw_fd(), 0) };
        if shrank == 0 || io::Error::last_os_error().raw_os_error() != Some(libc::EINVAL) {
            return Err(io::Error::other("the shared section did not reject truncation"));
        }

        let base = map(descriptor.as_raw_fd(), bytes)?;
        Ok(Self { descriptor, base, bytes })
    }

    pub fn base(&self) -> *mut u8 {
        self.base
    }

    pub fn bytes(&self) -> u64 {
        self.bytes
    }
}

impl Drop for Section {
    fn drop(&mut self) {
        unsafe { unmap(self.base, self.bytes) };
    }
}

pub unsafe fn unmap(base: *mut u8, bytes: u64) {
    libc::munmap(base.cast(), bytes as usize);
}

pub type SectionToken = u64;

#[repr(C)]
struct ControlMessage {
    vector: libc::iovec,
    control: [RawFd; CONTROL_SPACE.div_ceil(DESCRIPTOR_BYTES)],
}

impl ControlMessage {
    fn new() -> Self {
        unsafe { zeroed() }
    }

    fn header(&mut self, marker: &mut u8, control_length: usize) -> libc::msghdr {
        self.vector = libc::iovec {
            iov_base: (marker as *mut u8).cast(),
            iov_len: size_of::<u8>(),
        };
        let mut message: libc::msghdr = unsafe { zeroed() };
        message.msg_iov = &mut self.vector;
        message.msg_iovlen = 1;
        message.msg_control = self.control.as_mut_ptr().cast();
        message.msg_controllen = control_length as libc::socklen_t;
        message
    }
}

fn send_section(socket: &UnixDatagram, section: &Section) -> bool {
    let mut marker = SECTION_MARKER;
    let mut control = ControlMessage::new();
    let message = control.header(&mut marker, unsafe { libc::CMSG_SPACE(DESCRIPTOR_BYTES as u32) } as usize);
    unsafe {
        let rights = libc::CMSG_FIRSTHDR(&message);
        (*rights).cmsg_len = libc::CMSG_LEN(DESCRIPTOR_BYTES as u32);
        (*rights).cmsg_level = libc::SOL_SOCKET;
        (*rights).cmsg_type = libc::SCM_RIGHTS;
        libc::CMSG_DATA(rights).cast::<RawFd>().write(section.descriptor.as_raw_fd());
        libc::sendmsg(socket.as_raw_fd(), &message, libc::MSG_DONTWAIT) == size_of::<u8>() as isize
    }
}

fn receive_section(socket: &UnixDatagram) -> Option<OwnedFd> {
    let mut marker = 0;
    let mut control = ControlMessage::new();
    let mut message = control.header(&mut marker, CONTROL_SPACE);
    let mut descriptors = Vec::new();
    unsafe {
        let received = libc::recvmsg(socket.as_raw_fd(), &mut message, libc::MSG_DONTWAIT);
        if received < 0 {
            return None;
        }
        let mut rights = libc::CMSG_FIRSTHDR(&message);
        while !rights.is_null() {
            let header_bytes = libc::CMSG_LEN(0) as usize;
            if ((*rights).cmsg_len as usize) < header_bytes {
                return None;
            }
            let start = libc::CMSG_DATA(rights);
            let available = (message.msg_control as usize + message.msg_controllen as usize).saturating_sub(start as usize);
            let length = ((*rights).cmsg_len as usize - header_bytes).min(available);
            if (*rights).cmsg_level == libc::SOL_SOCKET && (*rights).cmsg_type == libc::SCM_RIGHTS {
                for index in 0..length / DESCRIPTOR_BYTES {
                    descriptors.push(OwnedFd::from_raw_fd(start.cast::<RawFd>().add(index).read()));
                }
            }
            rights = libc::CMSG_NXTHDR(&message, rights);
        }
        if received != size_of::<u8>() as isize
            || marker != SECTION_MARKER
            || message.msg_flags & (libc::MSG_TRUNC | libc::MSG_CTRUNC) != 0
            || descriptors.len() != 1
        {
            return None;
        }
    }
    let descriptor = descriptors.pop()?;
    // Darwin recvmsg has no MSG_CMSG_CLOEXEC. The child sets this before mapping.
    close_on_exec(descriptor.as_raw_fd()).ok()?;
    Some(descriptor)
}

pub struct SectionReceiver(UnixDatagram);

impl SectionReceiver {
    pub fn map_token(&self, token: SectionToken, bytes: u64) -> Option<*mut u8> {
        if token != SECTION_TOKEN {
            return None;
        }
        map_received(receive_section(&self.0)?, bytes).ok()
    }
}

// ---- the doorbell ----

pub struct Bell(UnixStream);

fn no_sigpipe(descriptor: RawFd) -> io::Result<()> {
    let enabled: libc::c_int = 1;
    check_zero(unsafe {
        libc::setsockopt(
            descriptor,
            libc::SOL_SOCKET,
            libc::SO_NOSIGPIPE,
            (&enabled as *const libc::c_int).cast(),
            size_of::<libc::c_int>() as _,
        )
    })
}

fn bell_pair() -> io::Result<(Bell, Bell)> {
    let (parent, child) = UnixStream::pair()?;
    for socket in [&parent, &child] {
        no_sigpipe(socket.as_raw_fd())?;
    }
    Ok((Bell(parent), Bell(child)))
}

impl Bell {
    pub fn ring(&self) {
        // A single byte makes the peer readable. If the socket is full, an unread wakeup already exists.
        const BELL_MARKER: u8 = b'B';
        loop {
            let sent = unsafe {
                libc::send(
                    self.0.as_raw_fd(),
                    (&BELL_MARKER as *const u8).cast(),
                    size_of::<u8>(),
                    libc::MSG_DONTWAIT,
                )
            };
            if sent >= 0 || io::Error::last_os_error().kind() != io::ErrorKind::Interrupted {
                return;
            }
        }
    }

    pub fn wait(&self) -> Result<(), IpcError> {
        self.wait_until(None)
    }

    fn wait_until(&self, deadline: Option<Instant>) -> Result<(), IpcError> {
        const DRAIN_BYTES: usize = 128; // Limit the work for one wakeup.
        const WAIT_FOR_EVENT: libc::c_int = -1; // poll waits without a deadline for a negative timeout.
        let mut interest = libc::pollfd {
            fd: self.0.as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        };
        let mut bytes = [0u8; DRAIN_BYTES];
        loop {
            let timeout = match deadline {
                Some(limit) => {
                    let remaining = limit.saturating_duration_since(Instant::now());
                    if remaining.is_zero() {
                        return Err(IpcError::Stuck);
                    }
                    libc::c_int::try_from(remaining.as_millis().max(1)).unwrap_or(libc::c_int::MAX)
                }
                None => WAIT_FOR_EVENT,
            };
            let ready = unsafe { libc::poll(&mut interest, 1, timeout) };
            if ready == 0 || (ready < 0 && io::Error::last_os_error().kind() == io::ErrorKind::Interrupted) {
                continue;
            }
            if ready < 0 || interest.revents & libc::POLLNVAL != 0 {
                return Err(IpcError::Gone);
            }
            let count = unsafe { libc::recv(interest.fd, bytes.as_mut_ptr().cast(), bytes.len(), libc::MSG_DONTWAIT) };
            if count > 0 {
                return Ok(());
            }
            if count == 0 {
                return Err(IpcError::Gone);
            }
            match io::Error::last_os_error().kind() {
                io::ErrorKind::Interrupted | io::ErrorKind::WouldBlock => continue,
                _ => return Err(IpcError::Gone),
            }
        }
    }
}

// ---- launch and process ownership ----

struct SpawnActions(libc::posix_spawn_file_actions_t);

impl Drop for SpawnActions {
    fn drop(&mut self) {
        unsafe { libc::posix_spawn_file_actions_destroy(&mut self.0) };
    }
}

struct SpawnAttributes(libc::posix_spawnattr_t);

impl Drop for SpawnAttributes {
    fn drop(&mut self) {
        unsafe { libc::posix_spawnattr_destroy(&mut self.0) };
    }
}

fn launch(exe: &Path, extra: &[String], role: String, inherited: [RawFd; 3]) -> io::Result<libc::pid_t> {
    let path = CString::new(exe.as_os_str().as_bytes())?;
    let arguments = std::iter::once(Ok(path.clone()))
        .chain(extra.iter().map(|arg| CString::new(arg.as_bytes())))
        .chain(std::iter::once(CString::new(role)))
        .collect::<Result<Vec<_>, _>>()?;
    let environment = std::env::vars_os()
        .filter(|(name, _)| !name.as_bytes().starts_with(b"DYLD_"))
        .map(|(name, value)| {
            let mut variable = name.into_vec();
            variable.push(b'=');
            variable.extend(value.into_vec());
            CString::new(variable)
        })
        .collect::<Result<Vec<_>, _>>()?;
    let pointers = |strings: &[CString]| {
        strings
            .iter()
            .map(|string| string.as_ptr().cast_mut())
            .chain(std::iter::once(null_mut()))
            .collect::<Vec<_>>()
    };
    let arguments_raw = pointers(&arguments);
    let environment_raw = pointers(&environment);

    unsafe {
        let mut raw = null_mut();
        spawn_result(libc::posix_spawn_file_actions_init(&mut raw))?;
        let mut actions = SpawnActions(raw);
        let mut raw = null_mut();
        spawn_result(libc::posix_spawnattr_init(&mut raw))?;
        let mut attributes = SpawnAttributes(raw);
        let flags = libc::POSIX_SPAWN_CLOEXEC_DEFAULT | libc::POSIX_SPAWN_RESETIDS;
        spawn_result(libc::posix_spawnattr_setflags(&mut attributes.0, flags as _))?;

        let sources = inherited
            .into_iter()
            .map(|descriptor| descriptor_result(libc::fcntl(descriptor, libc::F_DUPFD_CLOEXEC, FIRST_SOURCE_DESCRIPTOR)))
            .collect::<io::Result<Vec<_>>>()?;
        for (source, destination) in sources.iter().zip([CONTROL_DESCRIPTOR, BELL_DESCRIPTOR, SECTION_DESCRIPTOR]) {
            spawn_result(libc::posix_spawn_file_actions_adddup2(
                &mut actions.0,
                source.as_raw_fd(),
                destination,
            ))?;
        }
        for (stream, flags) in [
            (libc::STDIN_FILENO, libc::O_RDONLY),
            (libc::STDOUT_FILENO, libc::O_WRONLY),
            (libc::STDERR_FILENO, libc::O_WRONLY),
        ] {
            spawn_result(libc::posix_spawn_file_actions_addopen(
                &mut actions.0,
                stream,
                c"/dev/null".as_ptr(),
                flags,
                0,
            ))?;
        }

        let mut pid = 0;
        spawn_result(libc::posix_spawn(
            &mut pid,
            path.as_ptr(),
            &actions.0,
            &attributes.0,
            arguments_raw.as_ptr(),
            environment_raw.as_ptr(),
        ))?;
        Ok(pid)
    }
}

pub struct Child {
    pid: libc::pid_t,
    status: Mutex<Option<u32>>,
    bell: Bell,
    sections: UnixDatagram,
    control: Section,
}

pub fn spawn(exe: &Path, extra: &[String], prefix: &str, hooks: bool, keep_rights: bool) -> Result<Child, String> {
    if keep_rights {
        return Err("the Darwin GPU process cannot keep its original rights".into());
    }
    let control = Section::create(CONTROL_BYTES as u64)?;
    unsafe { super::control_init(control.base()) };
    let (bell, child_bell) = bell_pair().map_err(|error| error.to_string())?;
    let (sections, child_sections) = UnixDatagram::pair().map_err(|error| error.to_string())?;
    sections.shutdown(std::net::Shutdown::Read).map_err(|error| error.to_string())?;
    child_sections
        .shutdown(std::net::Shutdown::Write)
        .map_err(|error| error.to_string())?;
    no_sigpipe(sections.as_raw_fd()).map_err(|error| error.to_string())?;
    let hook_flag = if hooks { ",hooks" } else { "" };
    let role = format!("{prefix}{}{hook_flag}", std::process::id());
    let inherited = [control.descriptor.as_raw_fd(), child_bell.0.as_raw_fd(), child_sections.as_raw_fd()];
    let pid = launch(exe, extra, role, inherited).map_err(|error| error.to_string())?;
    Ok(Child {
        pid,
        status: Mutex::new(None),
        bell,
        sections,
        control,
    })
}

impl Child {
    pub fn bell(&self) -> &Bell {
        &self.bell
    }
    pub fn control(&self) -> *mut u8 {
        self.control.base()
    }
    pub fn pid(&self) -> u32 {
        self.pid as u32
    }

    pub fn share(&self, section: &Section) -> Option<SectionToken> {
        send_section(&self.sections, section).then_some(SECTION_TOKEN)
    }

    pub fn kill(&self) {
        let status = self.status.lock().unwrap_or_else(|error| error.into_inner());
        if status.is_none() {
            unsafe { libc::kill(self.pid, libc::SIGKILL) };
        }
        // A copy of the peer descriptor cannot keep the reader asleep after shutdown.
        let _ = self.bell.0.shutdown(std::net::Shutdown::Both);
    }

    pub fn exit_code(&self) -> Option<u32> {
        let mut status = self.status.lock().unwrap_or_else(|error| error.into_inner());
        if status.is_none() {
            *status = reap(self.pid, libc::WNOHANG);
        }
        *status
    }

    pub fn wait_end(&self, milliseconds: u32) -> bool {
        // Check for exit promptly without spinning while the driver's threads finish.
        const WAITPID_INTERVAL: Duration = Duration::from_millis(5);
        let deadline = Instant::now() + Duration::from_millis(milliseconds.into());
        loop {
            if self.exit_code().is_some() {
                return true;
            }
            let remaining = deadline.saturating_duration_since(Instant::now());
            if remaining.is_zero() {
                return false;
            }
            std::thread::park_timeout(remaining.min(WAITPID_INTERVAL));
        }
    }
}

fn reap(pid: libc::pid_t, options: libc::c_int) -> Option<u32> {
    let mut status = 0;
    loop {
        let result = unsafe { libc::waitpid(pid, &mut status, options) };
        if result == pid {
            return Some(status as u32);
        }
        if result == 0 {
            return None;
        }
        match io::Error::last_os_error().raw_os_error() {
            Some(libc::EINTR) if options == 0 => continue,
            Some(libc::ECHILD) => return Some(u32::MAX),
            _ => return None,
        }
    }
}

impl Drop for Child {
    fn drop(&mut self) {
        self.kill();
        if self.exit_code().is_some() {
            return;
        }
        let pid = self.pid;
        // Collection can outlast the caller's shutdown deadline.
        if std::thread::Builder::new()
            .name("wren gpu reaper".into())
            .spawn(move || {
                reap(pid, 0);
            })
            .is_err()
        {
            reap(pid, 0);
        }
    }
}

// ---- the child ----

pub struct ChildEnd {
    pub bell: Bell,
    pub sections: SectionReceiver,
    pub control: *mut u8,
    pub hooks: bool,
}

fn parent_watch(parent: libc::pid_t) -> io::Result<OwnedFd> {
    if unsafe { libc::getppid() } != parent {
        return Err(io::Error::other("the GPU process lost its parent before startup"));
    }
    let queue = descriptor_result(unsafe { libc::kqueue() })?;
    close_on_exec(queue.as_raw_fd())?;
    let event = libc::kevent {
        ident: parent as libc::uintptr_t,
        filter: libc::EVFILT_PROC,
        flags: libc::EV_ADD | libc::EV_ONESHOT,
        fflags: libc::NOTE_EXIT,
        data: 0,
        udata: null_mut(),
    };
    check_zero(unsafe { libc::kevent(queue.as_raw_fd(), &event, 1, null_mut(), 0, null()) })?;
    if unsafe { libc::getppid() } != parent {
        return Err(io::Error::other("the GPU process lost its parent while registering its watch"));
    }
    Ok(queue)
}

fn watch_parent(queue: OwnedFd) -> ! {
    loop {
        let mut event = std::mem::MaybeUninit::uninit();
        let result = unsafe { libc::kevent(queue.as_raw_fd(), null(), 0, event.as_mut_ptr(), 1, null()) };
        if result >= 0 || io::Error::last_os_error().kind() != io::ErrorKind::Interrupted {
            exit_now(crate::child::EXIT_PARENT_GONE);
        }
    }
}

fn inherited_socket(descriptor: RawFd, expected: libc::c_int) -> io::Result<OwnedFd> {
    let descriptor = descriptor_result(unsafe { libc::fcntl(descriptor, libc::F_DUPFD_CLOEXEC, FIRST_SOURCE_DESCRIPTOR) })?;
    let mut kind = 0;
    let mut length = size_of::<libc::c_int>() as libc::socklen_t;
    check_zero(unsafe {
        libc::getsockopt(
            descriptor.as_raw_fd(),
            libc::SOL_SOCKET,
            libc::SO_TYPE,
            (&mut kind as *mut libc::c_int).cast(),
            &mut length,
        )
    })?;
    if kind != expected {
        return Err(io::Error::other("the inherited GPU socket has the wrong type"));
    }
    Ok(descriptor)
}

pub fn open_child(role: &str) -> Result<ChildEnd, String> {
    open_child_inner(role).map_err(|error| error.to_string())
}

fn open_child_inner(role: &str) -> io::Result<ChildEnd> {
    let (parent, hooks) = role.strip_suffix(",hooks").map_or((role, false), |pid| (pid, true));
    let parent = parent.parse::<libc::pid_t>().map_err(io::Error::other)?;
    const LAUNCHD_PID: libc::pid_t = 1; // An orphan can already have been adopted by launchd.
    const ROOT_USER: libc::uid_t = 0; // A GPU worker must run as an ordinary user.
    if parent <= LAUNCHD_PID {
        return Err(io::Error::other("the GPU process role requires a live parent"));
    }
    let uid = unsafe { libc::getuid() };
    if uid == ROOT_USER || unsafe { libc::issetugid() != 0 || uid != libc::geteuid() || libc::getgid() != libc::getegid() } {
        return Err(io::Error::other("the GPU process has elevated credentials"));
    }
    let watch = parent_watch(parent)?;
    let bell = Bell(UnixStream::from(inherited_socket(BELL_DESCRIPTOR, libc::SOCK_STREAM)?));
    let sections = SectionReceiver(UnixDatagram::from(inherited_socket(SECTION_DESCRIPTOR, libc::SOCK_DGRAM)?));
    let control = descriptor_result(unsafe { libc::fcntl(CONTROL_DESCRIPTOR, libc::F_DUPFD_CLOEXEC, FIRST_SOURCE_DESCRIPTOR) })?;
    for descriptor in [CONTROL_DESCRIPTOR, BELL_DESCRIPTOR, SECTION_DESCRIPTOR] {
        unsafe { libc::close(descriptor) };
    }
    let control = map_received(control, CONTROL_BYTES as u64)?;
    if let Err(error) = std::thread::Builder::new()
        .name("wren gpu parent watch".into())
        .spawn(move || watch_parent(watch))
    {
        unsafe { unmap(control, CONTROL_BYTES as u64) };
        return Err(error);
    }
    Ok(ChildEnd {
        bell,
        sections,
        control,
        hooks,
    })
}

pub fn lower_rights() -> io::Result<()> {
    let no_core = libc::rlimit { rlim_cur: 0, rlim_max: 0 };
    check_zero(unsafe { libc::setrlimit(libc::RLIMIT_CORE, &no_core) })
}

pub fn exit_now(code: u32) -> ! {
    unsafe { libc::_exit(code as libc::c_int) }
}

pub fn args() -> Vec<String> {
    std::env::args_os()
        .skip(1)
        .map(|argument| argument.to_string_lossy().into_owned())
        .collect()
}

#[cfg(test)]
pub fn test_bell_pair() -> (Bell, Bell) {
    bell_pair().unwrap()
}

#[cfg(test)]
pub fn test_wait_bell(bell: &Bell, deadline: Instant) -> Result<(), IpcError> {
    bell.wait_until(Some(deadline))
}

#[cfg(test)]
pub fn test_inheritable_descriptor(section: &Section) -> OwnedFd {
    // Keep away from the low slots the test harness uses for its own descriptors.
    const TEST_DESCRIPTOR_MINIMUM: RawFd = 64;
    descriptor_result(unsafe { libc::fcntl(section.descriptor.as_raw_fd(), libc::F_DUPFD, TEST_DESCRIPTOR_MINIMUM) }).unwrap()
}

#[cfg(test)]
pub fn test_pid_alive(pid: u32) -> bool {
    let mut info: libc::proc_bsdinfo = unsafe { zeroed() };
    // XNU's p_stat value distinguishes a zombie from a process that can still run.
    const ZOMBIE: u32 = 5;
    let bytes = size_of::<libc::proc_bsdinfo>() as libc::c_int;
    let result = unsafe {
        libc::proc_pidinfo(
            pid as _,
            libc::PROC_PIDTBSDINFO,
            0,
            (&mut info as *mut libc::proc_bsdinfo).cast(),
            bytes,
        )
    };
    result == bytes && info.pbi_status != ZOMBIE
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_a_section_with_the_wrong_size_and_consumes_its_right() {
        let (sender, socket) = UnixDatagram::pair().unwrap();
        let receiver = SectionReceiver(socket);
        let page_bytes = unsafe { libc::sysconf(libc::_SC_PAGESIZE) } as u64;
        let section = Section::create(page_bytes).unwrap();
        assert!(send_section(&sender, &section));
        assert!(receiver.map_token(SECTION_TOKEN, page_bytes + 1).is_none());
        assert!(receive_section(&receiver.0).is_none(), "a refused descriptor has left the queue");
    }

    #[test]
    fn a_received_section_keeps_its_size_after_the_original_descriptor_closes() {
        let (sender, receiver) = UnixDatagram::pair().unwrap();
        // A single word exercises the kernel's rounding to a page when we receive the section.
        const SECTION_BYTES: u64 = size_of::<u32>() as u64;
        let section = Section::create(SECTION_BYTES).unwrap();
        assert!(send_section(&sender, &section));
        drop(section);
        let descriptor = receive_section(&receiver).unwrap();
        let flags = unsafe { libc::fcntl(descriptor.as_raw_fd(), libc::F_GETFD) };
        assert!(flags >= 0 && flags & libc::FD_CLOEXEC != 0);
        assert_eq!(unsafe { libc::ftruncate(descriptor.as_raw_fd(), 0) }, -1);
        assert_eq!(io::Error::last_os_error().raw_os_error(), Some(libc::EINVAL));
        let base = map_received(descriptor, SECTION_BYTES).unwrap();
        unsafe {
            std::ptr::write_bytes(base, 0, SECTION_BYTES as usize);
            unmap(base, SECTION_BYTES);
        }
    }
}
