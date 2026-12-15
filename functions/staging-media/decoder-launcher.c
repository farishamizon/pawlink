#define _GNU_SOURCE
#include <errno.h>
#include <seccomp.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <unistd.h>

int main(int argc, char **argv) {
  if (argc < 2 || prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) return 125;
  scmp_filter_ctx filter = seccomp_init(SCMP_ACT_ALLOW);
  if (!filter) return 125;
  // The decoder receives no socket descriptors from its parent.
  // Also block io_uring and process inspection as alternate access paths.
  int blocked[] = { SCMP_SYS(socket), SCMP_SYS(connect), SCMP_SYS(io_uring_setup),
    SCMP_SYS(ptrace), SCMP_SYS(process_vm_readv), SCMP_SYS(process_vm_writev),
    SCMP_SYS(pidfd_getfd), SCMP_SYS(bpf) };
  for (unsigned i = 0; i < sizeof(blocked) / sizeof(blocked[0]); i++) {
    if (seccomp_rule_add(filter, SCMP_ACT_ERRNO(EPERM), blocked[i], 0) != 0) {
      seccomp_release(filter);
      return 125;
    }
  }
  int loaded = seccomp_load(filter);
  seccomp_release(filter);
  if (loaded != 0) return 125;
  execv(argv[1], argv + 1);
  return 125;
}
