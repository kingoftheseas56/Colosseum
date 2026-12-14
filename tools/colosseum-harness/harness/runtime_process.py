"""Windows process-tree ownership for disposable runtime sessions."""
from __future__ import annotations

import ctypes as C
from ctypes import wintypes as W
import os
import subprocess
import time


class _BasicLimits(C.Structure):
    _fields_ = [("PerProcessUserTimeLimit", C.c_int64), ("PerJobUserTimeLimit", C.c_int64),
                ("LimitFlags", W.DWORD), ("MinimumWorkingSetSize", C.c_size_t),
                ("MaximumWorkingSetSize", C.c_size_t), ("ActiveProcessLimit", W.DWORD),
                ("Affinity", C.c_size_t), ("PriorityClass", W.DWORD),
                ("SchedulingClass", W.DWORD)]


class _IoCounters(C.Structure):
    _fields_ = [(name, C.c_uint64) for name in
                ("ReadOperationCount", "WriteOperationCount", "OtherOperationCount",
                 "ReadTransferCount", "WriteTransferCount", "OtherTransferCount")]


class _ExtendedLimits(C.Structure):
    _fields_ = [("BasicLimitInformation", _BasicLimits), ("IoInfo", _IoCounters),
                ("ProcessMemoryLimit", C.c_size_t), ("JobMemoryLimit", C.c_size_t),
                ("PeakProcessMemoryUsed", C.c_size_t), ("PeakJobMemoryUsed", C.c_size_t)]


class _Accounting(C.Structure):
    _fields_ = [(name, C.c_int64) for name in
                ("TotalUserTime", "TotalKernelTime", "ThisPeriodTotalUserTime", "ThisPeriodTotalKernelTime")] + [
                (name, W.DWORD) for name in
                ("TotalPageFaultCount", "TotalProcesses", "ActiveProcesses", "TotalTerminatedProcesses")]


def _kernel():
    k = C.WinDLL("kernel32", use_last_error=True)
    for name, args, result in (
        ("CreateJobObjectW", [C.c_void_p, W.LPCWSTR], W.HANDLE),
        ("SetInformationJobObject", [W.HANDLE, C.c_int, C.c_void_p, W.DWORD], W.BOOL),
        ("AssignProcessToJobObject", [W.HANDLE, W.HANDLE], W.BOOL),
        ("QueryInformationJobObject", [W.HANDLE, C.c_int, C.c_void_p, W.DWORD, C.c_void_p], W.BOOL),
        ("TerminateJobObject", [W.HANDLE, W.UINT], W.BOOL),
        ("ResumeThread", [W.HANDLE], W.DWORD),
        ("CloseHandle", [W.HANDLE], W.BOOL),
    ):
        fn = getattr(k, name)
        fn.argtypes, fn.restype = args, result
    return k


def _require(ok):
    if not ok:
        raise C.WinError(C.get_last_error())


class OwnedProcess:
    """Create suspended, assign to kill-on-close job, then resume. Never attach."""
    def __init__(self, argv, *, cwd, env, log):
        import _winapi as w
        import msvcrt

        self.k = k = _kernel()
        self.job = k.CreateJobObjectW(None, None)
        _require(self.job)
        self.handle = None
        self.returncode = None
        assigned = False
        thread = None
        duplicates = []
        try:
            limits = _ExtendedLimits()
            limits.BasicLimitInformation.LimitFlags = 0x2000  # KILL_ON_JOB_CLOSE
            _require(k.SetInformationJobObject(self.job, 9, C.byref(limits), C.sizeof(limits)))
            with open(os.devnull, "rb") as null:
                me = w.GetCurrentProcess()
                for stream in (null, log):
                    duplicates.append(w.DuplicateHandle(me, msvcrt.get_osfhandle(stream.fileno()),
                                                       me, 0, True, w.DUPLICATE_SAME_ACCESS))
                si = subprocess.STARTUPINFO(dwFlags=w.STARTF_USESTDHANDLES,
                                            hStdInput=duplicates[0], hStdOutput=duplicates[1],
                                            hStdError=duplicates[1],
                                            lpAttributeList={"handle_list": duplicates})
                self.handle, thread, self.pid, _ = w.CreateProcess(
                    str(argv[0]), subprocess.list2cmdline([str(a) for a in argv]),
                    None, None, True, 0x4 | 0x08000000, env, str(cwd), si)
            _require(k.AssignProcessToJobObject(self.job, self.handle))
            assigned = True
            if k.ResumeThread(thread) == 0xffffffff:
                raise C.WinError(C.get_last_error())
        except BaseException:
            # Fail closed, including nested-job restrictions, before any child can run.
            try:
                if self.handle is not None:
                    if assigned:
                        k.TerminateJobObject(self.job, 1)
                    else:
                        w.TerminateProcess(self.handle, 1)
                    w.WaitForSingleObject(self.handle, 10000)
            finally:
                if self.handle is not None:
                    w.CloseHandle(self.handle)
                    self.handle = None
                k.CloseHandle(self.job)
                self.job = None
            raise
        finally:
            if thread is not None:
                w.CloseHandle(thread)
            for handle in duplicates:
                w.CloseHandle(handle)

    def poll(self):
        import _winapi as w
        if self.handle is not None and w.WaitForSingleObject(self.handle, 0) == 0:
            self.returncode = w.GetExitCodeProcess(self.handle)
        return self.returncode

    def active(self):
        accounting = _Accounting()
        _require(self.k.QueryInformationJobObject(self.job, 1, C.byref(accounting),
                                                  C.sizeof(accounting), None))
        return accounting.ActiveProcesses

    def stop(self, timeout=45):
        """Terminate only our job; prove all job members exited before cleanup."""
        import _winapi as w
        if self.job is None:
            return
        try:
            if self.active():
                _require(self.k.TerminateJobObject(self.job, 1))
            deadline = time.monotonic() + timeout
            # Job accounting can reach zero before Windows signals the root
            # process handle. Require both signals within the shutdown budget.
            wait_status = w.WaitForSingleObject(self.handle, int(timeout * 1000))
            if wait_status != 0:
                raise TimeoutError(f"Owned root process exit unproven (wait status {wait_status}, {timeout}s deadline)")
            self.returncode = w.GetExitCodeProcess(self.handle)
            while self.active():
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("Owned job still has live processes")
                time.sleep(min(0.05, remaining))
        finally:
            # Kill-on-close is a last-resort guard, not a substitute for exit proof.
            self.k.CloseHandle(self.job)
            self.job = None
            if self.handle is not None:
                w.CloseHandle(self.handle)
                self.handle = None
