# Code review — Kernel team (kernel-team)

**Project**: GNU-AI-SOFTWARE
**Scope**: `/home/claire/GNU-AI/hurd` repository (GNU Hurd kernel) and VM scripts `/home/claire/GNU-AI/inference-translator/hurd-vm/*.py`, `*.sh`
**Date**: 2026-12-21
**Focus**: Concurrency, syscalls, C23, security

---

## Summary

The GNU Hurd repository is a mature kernel written in C (historical C89/C99 with GNU extensions). The codebase has about **1608 files** `.c`/`.h` (excluding embedded Linux code in `pfinet/linux-src`). The architecture relies heavily on:

- **Mach** for task, thread, port and virtual memory management;
- **MIG** for RPC stub generation;
- **pthread** (mutexes, spinlocks, rwlocks, condition variables) for intra-server concurrency;
- **libports** as a port abstraction layer with a generation-based *deferred deallocation* mechanism (two-color quiescent scheme).

The VM scripts (`hurd_vm.py`, `launch_inference.py`, `guest-inference.sh`, `guest-netfix.sh`, `inject-src.sh`) are Python 3 / Shell orchestration tools used to start a headless QEMU VM, patch a Debian GNU/Hurd disk image and run scripts in series inside it.

**Overall assessment**: C code quality is good overall (use of `__atomic_*`, `assert_backtrace`, `reallocarray`). The main identified risks concern: (1) unsafe string copy functions (`strcpy`/`sprintf`) still present in exposed components (NFS, storeio, libps); (2) handling of the global lock `global_lock` in the `proc` server, which releases the lock during blocking RPCs, opening a documented but delicate race window; (3) Mach syscalls (`vm_allocate`, `vm_map`) in the default pager that wrap syscalls without strengthened validation; (4) Python scripts that handle root passwords and disk images with list-form `subprocess` commands (no `shell=True`, which is good) but with sometimes insufficient error checking.

**Total number of findings**: 14 (4 high severity, 6 medium, 4 low).

---

## Findings

### 1. [HIGH] Potential buffer overflow — `strcpy` in the NFS name cache
- **File**: `nfs/name-cache.c:137`
- **Severity**: High
- **Explanation**: `enter_lookup_cache()` performs `strcpy(c->name, name)` into a fixed-size buffer `CACHE_NAME_LEN` (100 bytes, line 31). A check `name_len > CACHE_NAME_LEN - 1` exists at line 115 and seems to protect, **but** the check and the copy are not atomic: between the `strlen(name)` (line 113) and the `strcpy` (line 137), the `name` pointer could theoretically be modified by another thread if the source string is not immutable. Moreover, if `name_len == CACHE_NAME_LEN - 1`, the `strcpy` copies exactly `CACHE_NAME_LEN - 1` characters + the `\0`, which fills the buffer — borderline but correct. The real risk is a non-terminated or concurrently modified `name`.
- **Fix**: Replace `strcpy(c->name, name)` with `memcpy(c->name, name, name_len); c->name[name_len] = '\0';` to use the already-validated length, and ensure `name` points to an immutable string for the whole duration of the function (or copy under the spinlock).

### 2. [HIGH] Race condition on the global lock in `proc` — release during blocking RPC
- **File**: `proc/mgt.c:133` (`S_proc_reauthenticate`), `proc/mgt.c:225` (`S_proc_reauthenticate_reassign`), `proc/info.c` (multiple lines: 141, 205, 421, 459, 661, 822, 858, 908)
- **Severity**: High
- **Explanation**: The `proc` server uses a **single global lock** `global_lock` (defined in `proc/main.c:73`). Several RPC routines (notably `S_proc_reauthenticate` and `S_proc_reauthenticate_reassign`) explicitly release this lock (`pthread_mutex_unlock(&global_lock)`) before making a blocking call to the `auth` server (`auth_server_authenticate`), then reacquire it. During this window, another thread can modify the state of process `p` (e.g. `p->p_dead`, `p->p_id`). The code tries to handle this with post-RPC checks (`if (p->p_dead) ... err = EAGAIN`), but the window remains a source of subtle bugs: another thread can call `complete_exit(p)` and free `p` while the first thread still holds a pointer. The comment in `S_proc_exception_raise` (mgt.c, ~line 380) explicitly acknowledges this type of race as unresolved ("XXX We have no secure knowledge...").
- **Fix**: Replace the global lock with a per-process lock (`p->p_lock`) or a reference-counting + RCU scheme. At minimum, take a strong reference on `p` (`ports_port_ref`) before releasing `global_lock`, and check `p->p_dead` under the lock after reacquiring (partially done already, but the refcount must be strengthened).

### 3. [HIGH] Unbounded `sprintf` in `nfs/ops.c` — temporary name generation
- **File**: `nfs/ops.c:1265` et `nfs/ops.c:1433`
- **Severity**: High
- **Explanation**: `sprintf(name, ".nfstmpgnu.%d", n++)` and `sprintf(newname, ".nfs%txgnu.%d", (ptrdiff_t)np, n++)` write into buffers whose size is not checked. Although the formats are short, if `name`/`newname` point to a tightly allocated buffer (e.g. stack allocated with `alloca` or a `NAME_MAX`-sized buffer), a very large `ptrdiff_t` could overflow. Moreover, `n` is a local counter that can theoretically wrap.
- **Fix**: Use `snprintf(name, TAILLE_BUFFER, ".nfstmpgnu.%d", n++)` with an explicit size, or allocate dynamically with `asprintf`.

### 4. [HIGH] Root password in clear passed as a command-line argument — VM scripts
- **File**: `inference-translator/hurd-vm/hurd_vm.py:156-160` (`patch_root_password`), `hurd_vm.py:444` (option `--root-pass`)
- **Severity**: High
- **Explanation**: The root password is passed via the CLI option `--root-pass PASSWORD` and transmitted to `openssl passwd -6 <password>` or `mkpasswd -m sha-512 <password>` as a process argument. On a multi-user system, any local user can see this argument via `ps` or `/proc/<pid>/cmdline` during execution. Moreover, the password transits in clear in the Python process memory and in the `subprocess.run` arguments.
- **Fix**: Read the password from an environment variable (`HURD_VM_ROOT_PASS`) or from a protected file (mode 0600), and use the stdin of `openssl`/`mkpasswd` (`openssl passwd -6 -stdin`) instead of the argument. Never log the value.

### 5. [MEDIUM] `strcpy`/`strcat` on alloca buffer — translation delegation
- **File**: `libfshelp/delegate.c:42-44`
- **Severity**: Medium
- **Explanation**: `char *buf = alloca(strlen(argv[0]) + sizeof(_SERVERS)); strcpy(buf, _SERVERS); strcat(buf, argv[0]);` — the computation `strlen(argv[0]) + sizeof(_SERVERS)` includes the nul byte of `_SERVERS` (via `sizeof`), so the size is correct (`sizeof(_SERVERS)` = length + 1). However, `alloca` with a large size (very long program name) can cause a stack overflow. Moreover, `strcpy`/`strcat` are dangerous functions if the size is miscalculated.
- **Fix**: Use `asprintf(&buf, "%s%s", _SERVERS, argv[0])` and `free(buf)` after use, or `snprintf` with an explicit size.

### 6. [MEDIUM] `strcpy` in `storeio/storeio.c:955` — directory name copy
- **File**: `storeio/storeio.c:955`
- **Severity**: Medium
- **Explanation**: `strcpy(*data + DIRENT_NAME_OFFS, name)` copies a file name into a dynamically allocated buffer. If `name` exceeds the size allocated for the directory entry (based on an estimate), overflow. The surrounding code must guarantee `name` fits, but no visible assertion.
- **Fix**: Use `strncpy` with the remaining size, or `memcpy` with `strlen(name)+1` after explicitly checking that it fits in the allocated buffer.

### 7. [MEDIUM] `sprintf` in `libstore/kids.c:305` — store name concatenation
- **File**: `libstore/kids.c:305`
- **Severity**: Medium
- **Explanation**: `sprintf(p, "%c%s:%s", *s, kids[k]->class->name, kids[k]->name)` writes into a buffer pointed to by `p`. The buffer size depends on the caller's allocation; if the sum of lengths exceeds it, overflow. No `snprintf`.
- **Fix**: Pass the remaining buffer size and use `snprintf(p, taille, ...)`.

### 8. [MEDIUM] `sprintf` in `libftpconn/unix.c:233,244` — FTP request construction
- **File**: `libftpconn/unix.c:233` et `libftpconn/unix.c:244`
- **Severity**: Medium
- **Explanation**: `sprintf(req, "%s %s%s", flags, dirn, ...)` and `sprintf(req, "%s %s%s", flags, ...)` — `req` is a fixed-size buffer whose total size can overflow if `dirn` or `name` are long (controlled by the remote user in some cases).
- **Fix**: Use `snprintf(req, taille_req, ...)`.

### 9. [MEDIUM] Multiple `sprintf` in `libps/spec.c` — `ps` output formatting
- **File**: `libps/spec.c:435, 466, 468, 482, 484, 486, 511, 616, 781`
- **Severity**: Medium
- **Explanation**: Nine `sprintf` calls in a single file, writing into fixed-size `buf` buffers. Although the formats are simple (integers, floats), a too-small `buf` (set by the caller) would cause an overflow. `sprintf(buf, "%.*f", ABS(width) - 3, perc)` (line 484): if `width` is negative, `ABS(width) - 3` can be negative, which for `%.*f` means "unspecified precision" — undefined behavior depending on implementations.
- **Fix**: Replace all `sprintf` with `snprintf(buf, TAILLE, ...)` and validate `width >= 3` before computing the precision.

### 10. [MEDIUM] Potential Mach port descriptor leak — `defpager/defpager.c:81`
- **File**: `defpager/defpager.c:81` (`pager_read_page`)
- **Severity**: Medium
- **Explanation**: `vm_allocate(mach_task_self(), buf, vm_page_size, 1)` allocates a page in the pager's address space. If `store_read` then fails (lines 88-92), the allocated page is deallocated with `munmap` — but `munmap` is not the inverse of `vm_allocate` on Mach! On Hurd, `vm_allocate` is a Mach call, and `munmap` is a POSIX call that may not correctly free a region allocated via `vm_allocate`. This can cause a virtual memory leak in the pager.
- **Fix**: Use `vm_deallocate(mach_task_self(), *buf, vm_page_size)` instead of `munmap` to free a region allocated by `vm_allocate`.

### 11. [MEDIUM] `strcpy` calls in `sutils/clookup.c:122` and `libstore/argp.c:156`
- **File**: `sutils/clookup.c:122`, `libstore/argp.c:156`
- **Severity**: Medium
- **Explanation**: `strcpy(retry_name + rtn_len, tail)` and `strcpy(end + parsed->names_len, ")")` — copies without size checks. In `clookup.c`, `retry_name` is allocated with a computed size; if `tail` is longer than expected, overflow. In `argp.c:156`, copying `")"` (2 bytes) into `end + parsed->names_len` assumes at least 2 bytes remain in the buffer — unchecked.
- **Fix**: Use `memcpy` with an explicit length or `snprintf` with the remaining size.

### 12. [LOW] Absence of C23 constructs — no `nullptr`, `constexpr`, `[[nodiscard]]`, `typeof_unqual`
- **File**: Whole repository (e.g. `defpager/defpager.c`, `libports/manage-multithread.c`, `proc/mgt.c`)
- **Severity**: Low
- **Explanation**: The code exclusively uses `NULL`, `0` for booleans (`boolean_t` from Mach), and C89/C99 macros. No use of `nullptr`, `constexpr`, `static_assert` (C23), `[[nodiscard]]`, `[[maybe_unused]]`, `typeof_unqual`, or `auto` (C23 type inference). The target compiler remains C99/C11 with GNU extensions. C23 would bring `nullptr` (avoids `0`/`NULL`/pointer confusion), `static_assert` (replaces some `assert` macros), and `[[nodiscard]]` for functions whose return must be checked (e.g. `vm_allocate`, `pthread_mutex_lock`).
- **Fix**: Progressive migration to C23: replace `NULL` with `nullptr`, add `[[nodiscard]]` on critical syscall wrappers, use `static_assert` for structure size invariants. Compile with `-std=c23` (GCC 14+/Clang 18+) once the codebase is cleaned up.

### 13. [LOW] `alloca` with unbounded size — stack overflow risk
- **File**: `libstore/remap.c:117`, `sutils/fstab.c:205`, `sutils/clookup.c:64,137,146`, `libfshelp/set-options.c:39`
- **Severity**: Low
- **Explanation**: Several `alloca()` calls with sizes derived from user strings (`strlen(program) + 1`, `num_uids * sizeof(uid_t)`). If `num_uids` is very large (user-input attack), `alloca` can allocate a large stack region and cause an overflow (stack overflow). `libfshelp/delegate.c:42` is better because the size is `strlen(argv[0]) + sizeof(_SERVERS)`.
- **Fix**: Replace `alloca` with `malloc`/`calloc` with explicit freeing, or bound the size (`if (taille > STACK_LIMIT) return ENOMEM;`).

### 14. [LOW] `debugfs` error handling in VM scripts — `debugfs` returns 0 even on failure
- **File**: `inference-translator/hurd-vm/hurd_vm.py:297-310` (manually verified), `inject-src.sh:58-60`
- **Severity**: Low
- **Explanation**: The comment in `hurd_vm.py` (line ~300) indicates that `debugfs` always returns 0 even when a command fails, hence the manual check with `debugfs -R "cat ..."`. This is correctly handled in `hurd_vm.py` but in `inject-src.sh:58-60`, le `debugfs -w -R "write ..."` is not followed by a read-back check, unlike `hurd_vm.py`. If the write fails silently, the injected file will be missing or corrupted without detection.
- **Fix**: In `inject-src.sh`, after the `debugfs -w -R "write ..."`, add a check `debugfs -R "cat /root/$(basename "$file")" "$part"` and compare the size or a hash.

---

## General recommendations

1. **String safety**: Launch a systematic replacement campaign of `strcpy`/`strcat`/`sprintf` with `strncpy`/`strlcat`/`snprintf` (or `memcpy` with explicit length) across the whole repository except `linux-src`. Use tools like `semgrep` with the `c.lang.security.auditstrcpy.*` rules.

2. **Concurrency in `proc`**: The global lock `global_lock` is a bottleneck and a source of races. Consider a per-process lock or an RCU scheme to shrink the release window during RPCs.

3. **C23**: Progressively adopt C23 (`-std=c23`): `nullptr`, `static_assert`, `[[nodiscard]]`, `typeof_unqual`. Target: GCC 14+ / Clang 18+.

4. **Mach syscalls**: Audit all `__wrap___syscall_*` wrappers in `defpager/wiring.c` to ensure no user-address validation is bypassed. The `wire_segment` called after `vm_allocate`/`vm_map` must verify that the returned address is in user space.

5. **VM scripts**: Never pass secrets (passwords) as CLI arguments. Use environment variables or 0600 files. Add systematic post-write checks after each `debugfs -w`.

6. **Virtual memory**: In `defpager.c`, replace `munmap` with `vm_deallocate` to free pages allocated by `vm_allocate` (Mach/POSIX consistency).

---

*Report generated by the kernel team (kernel-team) — GNU-AI-SOFTWARE. No code file was modified.*
