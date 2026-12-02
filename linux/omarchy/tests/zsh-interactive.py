"""Drive the replacement user config through an isolated real Zsh terminal."""
import fcntl
import os
from pathlib import Path
import pty
import select
import signal
import struct
import subprocess
import tempfile
import termios
import time

source = Path(__file__).resolve().parents[1] / "overlay" / "zsh"
with tempfile.TemporaryDirectory(prefix="omarchy-zsh-test.") as tmp:
    root = Path(tmp)
    home, config, db = (root / p for p in ("home", "config", "db"))
    target = root / "directory with space omarchyztestneedle"
    for path in (home, config / "zsh", db, target):
        path.mkdir(parents=True)
    for zsh in source.glob("*.zsh"):
        (config / "zsh" / zsh.name).write_bytes(zsh.read_bytes())
    (home / ".zshrc").write_text('source "$XDG_CONFIG_HOME/zsh/omarchy.zsh"\n')
    env = dict(os.environ, HOME=str(home), ZDOTDIR=str(home), XDG_CONFIG_HOME=str(config),
               TERM="xterm-256color", _ZO_DATA_DIR=str(db),
               POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD="true")
    subprocess.run(["zoxide", "add", str(target)], env=env, check=True)

    pid, fd = pty.fork()
    if not pid:
        os.chdir(root)
        os.execve("/usr/bin/zsh", ["zsh", "-i"], env)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 36, 145, 0, 0))

    def wait_for(marker):
        buf = b""
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            ready, _, _ = select.select([fd], [], [], max(0, deadline - time.monotonic()))
            if not ready:
                break
            try:
                buf += os.read(fd, 65536)
            except OSError:
                break
            if marker in buf:
                return
        raise RuntimeError(f"Isolated Zsh failed test marker {marker!r}")

    try:
        os.write(fd, b'print -r -- "MAP=${_comps[z]}"\n')
        wait_for(b"MAP=_omarchy_zoxide_history_complete")
        os.write(fd, b"z omarchyztestn\t")
        time.sleep(0.2)
        os.write(fd, b'\nprint -r -- "PREFCHECK=${PWD:t}"\n')
        wait_for(b"PREFCHECK=directory with space omarchyztestneedle")
        print("Zsh: keyword+Tab uses local zoxide history, including escaped paths.")
    finally:
        try:
            os.kill(pid, signal.SIGHUP)
        except ProcessLookupError:
            pass
        os.waitpid(pid, 0)
        os.close(fd)
