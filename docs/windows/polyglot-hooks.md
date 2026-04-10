# Windows Hook Compatibility

Superpowers Python uses the same cross-platform hook system as superpowers-rails.

## How It Works

The `run-hook.cmd` file is a polyglot script — valid as both a Windows batch file and a Unix shell script.

- **Windows**: `cmd.exe` runs the batch portion, which locates `bash.exe` (Git for Windows, MSYS2, or Cygwin) and delegates to it.
- **Unix/macOS**: The shell interprets the file directly, skipping the batch portion (`: <<` is a no-op in bash).

## Requirements

- **Unix/macOS**: bash (pre-installed)
- **Windows**: Git for Windows (provides bash), or any bash on PATH

## Troubleshooting

If hooks don't fire on Windows:

1. Ensure Git for Windows is installed (provides bash)
2. Check that `bash.exe` is on your PATH
3. Verify line endings are LF (`.gitattributes` handles this)
