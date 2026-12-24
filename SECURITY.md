# Security

Espaço can hold Full Disk Access, so a flaw here matters more than in most apps.

## Reporting a problem

Please report privately through **Security → Report a vulnerability** on this repository, not in a public issue. Include the version, macOS version and steps to reproduce. This is a one-person project, so there is no guaranteed response time.

Only the latest version receives fixes.

## Rules this project follows

- **Least surprise:** the app explains the permission before asking, and works without it.
- **Metadata only:** the scanner asks for file attributes, never for contents.
- **No network code**, no third-party packages, no privileged helper and no background process.
- **One destructive action:** move to Trash, one item at a time, confirmed, and limited to your home folder and Applications. System folders and top-level personal folders are refused.
- **Hardened runtime** in every build, so other programs cannot easily inject code and inherit the permission.
- **No command-line output** in distributed builds. Otherwise another program could launch Espaço and use its access to list protected folders. Diagnostics exist only in builds made with `--diagnostics`.
- **Checked on every change** by [`scripts/audit.sh`](scripts/audit.sh).

## Known limits

- Full Disk Access is all or nothing. macOS does not enforce the "metadata only" rule; the code does.
- Downloadable builds are not notarized by Apple yet. Compare the checksum or build from source.
- There has been no independent security audit.

---

**Em português:** relate falhas em particular, em **Security → Report a vulnerability** neste repositório, e não em uma issue pública. As regras acima estão resumidas em português no [README](README.pt-BR.md#transparência-o-que-ele-acessa-e-por-quê).
